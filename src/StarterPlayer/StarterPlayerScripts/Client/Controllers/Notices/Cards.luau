--!strict
--[[
	Cards: invites and world events on the HUD's plate, cards that wait
	instead of windows that stop play.

	  ask     who asks (their headshot in a tile), what for, [Y] Accept and
	          [N] Decline over a gold line running down the time left. One
	          at a time; left alone it tucks away under a badge counting
	          them: into the HUD's Inventory button (phones), or with no menu
	          buttons (PC) into a bag of their own, there while any wait. B,
	          Tab, the View button or a tap on the button or bag gives them
	          back
	  event   a world event across the top: its item in a tile, what and
	          where, and [M] Mark on map; a fight closes it

	On a phone an invite sits where the pick-ups go, and a world event shows
	in the same card with one button. A private part of Notices.

	  Cards.new(gui, layout, answer, bag) -> View
	      answer(kind, yes) is called for a tap: "ask" yes or no, or "event"
	      (mark it on the map); bag (used where the layout has one):
	      reopen() gives the tucked invites back, caps the keys that do it

	An ask's data: { label, icon, from, what, userId? }. An event's:
	{ kicker, title, sub, item?, icon? } (item: a Tables/Items key).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Motion = require(ReplicatedStorage.Shared.Notices.Motion)
local Queue = require(ReplicatedStorage.Shared.Notices.Queue)
local T = require(ReplicatedStorage.Shared.Notices.Times)
local Words = require(ReplicatedStorage.Shared.Notices.Words)
local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local Keys = require(UiFolder.Keys)
local MenuButton = require(UiFolder.Glass.MenuButton)
local Tile = require(UiFolder.Glass.Tile)
local Parts = require(script.Parent.Parts)
local Piece = require(script.Parent.Piece)
local View = require(script.Parent.View)

local Cards = {}

local C = Core.C
local F = Core.F

export type Answer = (kind: Queue.CardKind, yes: boolean) -> ()
export type Bag = { reopen: () -> (), caps: Keys.Caps }

local EDGE = 4 -- the plate's inner edge line
local HEADSHOT = "rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"
local HEADSHOT_INSET = 1 -- the headshot fills its tile
local ASK_ICON = "trade"
local EVENT_ICON = "shard"
local CLOSE_SHRINK = 0.04
local TUCK_SHRINK = 0.82
local TUCK_FADE = 0.85
local EVENT_DROP = 8
local BADGE_POP = 0.4
local BADGE_OUT = 7 -- px the badge reaches past the button's top and right edges
local BADGE_RING = 2
local HINT_ROOM = 9 -- per hint text size: what an event keeps on its right for "[M] Mark on map"
local INVENTORY = "inventory" -- the menu button tucked asks go into
local BAG_ICON = "inventory"
local BAG_Z = 5 -- under the badge (6)
local BAG_POP = 0.12 -- the bag's pop as it comes, gentler than the badge's

type Choice = { text: string, kind: string, key: string?, tap: () -> () }

type Card = {
	piece: Piece.Piece,
	tile: Tile.Tile,
	label: Core.Text,
	name: Core.Text,
	sub: Core.Text?,
	timer: Parts.Timer?,
}

-- A column of lines centred in its box, top to bottom in order.
local function column(parent: Instance, gap: number, z: number): Frame
	local words = Core.frame(parent, "Words", z)
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Vertical
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, gap)
	list.Parent = words
	return words
end

local function line(parent: Instance, name: string, style: Parts.Style, size: number, order: number, z: number): Core.Text
	local t = Parts.text(parent, name, style, size, z)
	t.label.TextXAlignment = Enum.TextXAlignment.Left
	t.label.TextTruncate = Enum.TextTruncate.AtEnd
	t.label.LayoutOrder = order
	return t
end

-- An invite's card (and a phone's world event): a tile and its words over the answers, with the
-- time left as a gold line along the bottom when `timed`.
local function card(group: Frame, name: string, a: HudLayout.Ask, choices: { Choice }, timed: boolean): Card
	assert(#choices >= 1 and #choices <= 2, "Notices.Cards: a card has one or two answers")
	local piece = Piece.new(group, name, Vector2.new(0.5, 0.5), 5)
	piece.place(a.x, a.y, a.w, a.h)
	local plate = Core.plate(piece.root, "Plate", { radius = a.radius, edge = EDGE, z = 5 })
	plate.root.Size = UDim2.fromScale(1, 1)
	local host = plate.root

	local tile = Tile.new(host, a.head, a.headRadius)
	tile.root.Position = UDim2.fromOffset(a.padSide + a.head / 2, a.padTop + a.head / 2)
	tile.root.ZIndex = 6

	local wordsX = a.padSide + a.head + a.headGap
	local words = column(host, a.lineGap, 6)
	words.Position = UDim2.fromOffset(wordsX, a.padTop)
	words.Size = UDim2.fromOffset(a.w - wordsX - a.padSide, a.head)
	local label = line(words, "Label", "label", a.label, 1, 6)
	local who = line(words, "Name", "say", a.name, 2, 6)
	local sub = if a.sub > 0 then line(words, "Sub", "sub", a.sub, 3, 6) else nil

	local inner = a.w - 2 * a.padSide
	local row = Core.frame(host, "Answers", 6)
	row.Position = UDim2.fromOffset(a.padSide, a.buttonsY)
	row.Size = UDim2.fromOffset(inner, a.buttonH)
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, a.buttonGap)
	list.Parent = row
	local room = inner - (#choices - 1) * a.buttonGap
	local yesW = if #choices == 1 then room else math.round(room * a.yesShare)
	for i, choice in choices do
		local width = if i == 1 then yesW else room - yesW
		local made = Core.button(row, string.upper(choice.text), choice.kind, Vector2.new(width, a.buttonH), i, {
			key = if a.keys then choice.key else nil,
			textSize = a.buttonText,
		})
		made.button.Activated:Connect(choice.tap)
	end

	local timer: Parts.Timer? = nil
	if timed then
		local t = Parts.timer(host, 6)
		t.root.AnchorPoint = Vector2.new(0, 1)
		t.root.Position = UDim2.new(0, a.timerInset, 1, -a.timerBottom)
		t.root.Size = UDim2.new(1, -2 * a.timerInset, 0, t.root.Size.Y.Offset)
		timer = t
	end
	return { piece = piece, tile = tile, label = label, name = who, sub = sub, timer = timer }
end

-- An item's render in the tile when the card names one, else its icon.
local function showThing(tile: Tile.Tile, item: string?, icon: string, tint: Color3, inset: number?)
	if item then
		local shown = Parts.item(item)
		tile.set({
			kind = "item",
			art = shown.art,
			icon = shown.icon,
			inset = inset,
			rarity = shown.colour,
			pips = shown.pips,
			solid = true,
			still = true,
		})
	else
		tile.set({ kind = "item", icon = icon, tint = tint, solid = true, still = true })
	end
end

-- Where tucked asks go, and the anchor that box is pinned to: the Inventory button the HUD draws
-- (Hud/Corner, phones), or with no menu buttons (PC) a bag of their own (`true`).
local function tuckSlot(layout: HudLayout.Layout): (HudLayout.Box, HudLayout.Anchor, boolean)
	local bag = layout.notices.tucked.bag
	if bag then
		assert(bag.w == bag.h, "Notices.Cards: the bag is a square button (notices.tucked.bag)")
		local anchor = layout.anchors.bag
		assert(anchor, "Notices.Cards: the layout's bag has no anchor (anchors.bag)")
		return bag, anchor, true
	end
	local menu = layout.menu
	assert(menu, "Notices.Cards: the layout has neither menu buttons nor a bag to tuck invites into")
	local inventoryAt = table.find(menu.ids, INVENTORY)
	assert(inventoryAt, "Notices.Cards: the HUD menu has no Inventory button to tuck invites into")
	local anchor = layout.anchors.money
	assert(anchor, "Notices.Cards: the HUD's menu buttons have no anchor (anchors.money)")
	local x = menu.x + (inventoryAt - 1) * menu.step
	return { x = x, y = menu.y, w = menu.size, h = menu.size }, anchor, false
end

function Cards.new(gui: Instance, layout: HudLayout.Layout, answer: Answer, bag: Bag): View.View
	local n = layout.notices
	local a = n.ask

	local slot, slotAnchor, ownBag = tuckSlot(layout)
	local corner = HudLayout.group(gui, slotAnchor, layout)
	corner.Name = "Satchel"
	local target = Core.frame(corner, "TuckTarget", 1)
	Core.place(target, slot.x, slot.y, slot.w, slot.h)

	-- The bag pops in and out but never fades: its hover look sets its own parts' transparency.
	local bagPiece: Piece.Piece? = nil
	if ownBag then
		local button = MenuButton.new(nil, {
			name = "Button",
			icon = BAG_ICON,
			size = slot.w,
			iconSize = layout.text.menuIcon,
			keySize = layout.text.menuKey,
		})
		local piece = Piece.new(corner, "Bag", Vector2.new(0.5, 0.5), BAG_Z, button.root)
		piece.place(slot.x, slot.y, slot.w, slot.h)
		button.root.Parent = piece.root
		button.root.Activated:Connect(bag.reopen)
		button.setCaps(bag.caps)
		Keys.onMode(button.setMode)
		bagPiece = piece
	end

	local badgeSize = n.tucked.size
	local badge = Piece.new(corner, "Badge", Vector2.new(0.5, 0.5), 6)
	badge.place(slot.x + slot.w + BADGE_OUT - badgeSize, slot.y - BADGE_OUT, badgeSize, badgeSize)
	local badgeDisc = Core.fill(badge.root, "Disc", 6)
	badgeDisc.BackgroundTransparency = 0
	badgeDisc.BackgroundColor3 = C.gold
	Core.corner(badgeDisc)
	Core.stroke(badgeDisc, C.night, BADGE_RING, 0)
	local badgeCount = Core.text(badge.root, "Count", { font = F.bold, size = n.tucked.font, colour = C.onCream, z = 7 })
	badgeCount.label.Size = UDim2.fromScale(1, 1)
	local badgeShown: number? = nil

	-- The ask -----------------------------------------------------------------------------
	local askGroup = HudLayout.group(gui, layout.anchors.ask, layout)
	askGroup.Name = "Ask"
	local ask = card(askGroup, "Ask", a, {
		{ text = Words.ACCEPT, kind = "primary", key = "Y", tap = function()
			answer("ask", true)
		end },
		{ text = Words.DECLINE, kind = "secondary", key = "N", tap = function()
			answer("ask", false)
		end },
	}, true)

	-- The event ---------------------------------------------------------------------------
	local banner = n.event
	local inCard = banner == nil -- a phone's: the invite's card with one answer
	local eventPiece: Piece.Piece
	local eventTile: Tile.Tile
	local eventLabel: Core.Text
	local eventTitle: Core.Text
	local eventSub: Core.Text?
	if banner then
		local e = banner
		local group = HudLayout.group(gui, layout.anchors.event, layout)
		group.Name = "Event"
		eventPiece = Piece.new(group, "Event", Vector2.new(0.5, 0.5), 5)
		local b = e.box
		eventPiece.place(b.x, b.y, b.w, b.h)
		local plate = Core.plate(eventPiece.root, "Plate", { radius = a.radius, edge = EDGE, z = 5 })
		plate.root.Size = UDim2.fromScale(1, 1)
		local host = plate.root
		eventTile = Tile.new(host, e.tile, a.headRadius)
		eventTile.root.Position = UDim2.fromOffset(e.pad + e.tile / 2, b.h / 2)
		eventTile.root.ZIndex = 6

		local hintRoom = math.round(e.hint * HINT_ROOM)
		local wordsX = e.pad + e.tile + e.gap
		local words = column(host, e.lineGap, 6)
		words.Position = UDim2.fromOffset(wordsX, 0)
		words.Size = UDim2.fromOffset(b.w - wordsX - e.padRight - hintRoom - e.gap, b.h)
		eventLabel = line(words, "Label", "label", e.label, 1, 6)
		eventTitle = line(words, "Title", "name", e.title, 2, 6)
		eventSub = line(words, "Sub", "sub", e.sub, 3, 6)

		local mark = Instance.new("TextButton")
		mark.Name = "Mark"
		mark.Text = ""
		mark.AutoButtonColor = false
		mark.BackgroundTransparency = 1
		mark.AutomaticSize = Enum.AutomaticSize.X
		mark.AnchorPoint = Vector2.new(1, 0.5)
		mark.Position = UDim2.new(1, -e.padRight, 0.5, 0)
		mark.ZIndex = 6
		mark.Parent = host
		local hint = Parts.hint(mark, e.hint, Words.MARK_ON_MAP, "M", true, 6)
		mark.Size = UDim2.fromOffset(0, hint.Size.Y.Offset)
		mark.Activated:Connect(function()
			answer("event", true)
		end)
	else
		local c = card(askGroup, "Event", a, {
			{ text = Words.MARK_ON_MAP, kind = "primary", key = "M", tap = function()
				answer("event", true)
			end },
		}, false)
		eventPiece, eventTile, eventLabel, eventTitle, eventSub = c.piece, c.tile, c.label, c.name, c.sub
	end

	-- Drawing -----------------------------------------------------------------------------
	local askShown: number? = nil
	local eventShown: number? = nil

	local function fillAsk(data: any)
		local userId = tonumber(data.userId)
		ask.piece.restyle(function()
			if userId and userId > 0 then
				ask.tile.set({
					kind = "item",
					art = string.format(HEADSHOT, userId),
					inset = HEADSHOT_INSET,
					artRadius = math.max(0, a.headRadius - HEADSHOT_INSET),
					rarity = Parts.rarity(),
					still = true,
				})
			else
				ask.tile.set({ kind = "item", icon = data.icon or ASK_ICON, tint = C.gold, still = true })
			end
		end)
		ask.label.set(data.label)
		ask.name.set(data.from)
		local sub = ask.sub
		if sub then
			sub.set(data.what or "")
		end
	end

	local function fillEvent(data: any)
		local item = if type(data.item) == "string" then data.item else nil
		eventPiece.restyle(function()
			showThing(eventTile, item, data.icon or EVENT_ICON, C.steel, if banner then banner.inset else nil)
		end)
		eventLabel.set(data.kicker)
		eventTitle.set(data.title)
		local sub = eventSub
		if sub then
			sub.set(data.sub)
		end
	end

	-- Where the tuck slot's centre is, from the ask's resting centre (design pixels).
	local function tuckOffset(): Vector2
		local centre = target.AbsolutePosition + target.AbsoluteSize / 2
		local home = Vector2.new(a.x + a.w / 2, a.y + a.h / 2)
		return Parts.toLocal(askGroup, centre) - home
	end

	local function drawAsk(state: View.Now)
		local now = state.now
		local c = state.queue:visibleCard(now, "ask")
		if c == nil then
			ask.piece.draw(0)
			askShown = nil
			return
		end
		if askShown ~= c.id then
			fillAsk(c.data)
			askShown = c.id
		end
		local age = now - (c.start :: number)
		local inT = Motion.ease(age / T.askIn)
		local alpha, scale, dx, dy = inT, 1, (1 - inT) * a.slide, 0
		if c.closedAt then
			local k = Motion.clamp01((now - c.closedAt) / T.askOut)
			alpha *= 1 - k
			scale = 1 - CLOSE_SHRINK * k
		elseif c.tuckAt and now >= c.tuckAt then
			local k = Motion.ease((now - c.tuckAt) / T.tuck)
			local to = tuckOffset()
			dx += to.X * k
			dy += to.Y * k
			scale = 1 - TUCK_SHRINK * k
			alpha = 1 - TUCK_FADE * k
		else
			(ask.timer :: Parts.Timer).set(1 - age / T.askWait)
		end
		ask.piece.draw(alpha, scale, dx, dy)
	end

	local function drawEvent(state: View.Now)
		local now = state.now
		local c = state.queue:visibleCard(now, "event")
		if c == nil then
			eventPiece.draw(0)
			eventShown = nil
			return
		end
		if eventShown ~= c.id then
			fillEvent(c.data)
			eventShown = c.id
		end
		local age = now - (c.start :: number)
		local alpha = Motion.life(age, T.eventIn, T.eventHold, T.eventOut)
		if c.closedAt then
			alpha *= 1 - Motion.clamp01((now - c.closedAt) / T.eventOut)
		end
		local inT = Motion.ease(age / T.eventIn)
		if inCard then
			eventPiece.draw(alpha, 1, (1 - inT) * a.slide, 0)
		else
			eventPiece.draw(alpha, 1, 0, (1 - inT) * -EVENT_DROP)
		end
	end

	-- When the first invite still waiting began tucking away: the bag is there from then.
	local function bagSince(state: View.Now, tucked: { Queue.Card }): number?
		local since: number? = nil
		for _, c in tucked do
			since = math.min(since or math.huge, c.tuckAt :: number)
		end
		local c = state.queue:visibleCard(state.now, "ask")
		local tucking = if c and c.closedAt == nil then c.tuckAt else nil
		if tucking and state.now >= tucking then
			since = math.min(since or math.huge, tucking)
		end
		return since
	end

	local function drawTucked(state: View.Now)
		local tucked = state.queue:tucked(state.now)
		local piece = bagPiece
		if piece then
			local since = bagSince(state, tucked)
			if since and state.hudShown then
				piece.draw(1, Motion.pop(state.now - since, T.pop, BAG_POP))
			else
				piece.draw(0)
			end
		end
		if #tucked == 0 or not state.hudShown then
			badge.draw(0)
			badgeShown = nil
			return
		end
		local last = -math.huge
		for _, c in tucked do
			last = math.max(last, (c.tuckAt :: number) + T.tuck)
		end
		if badgeShown ~= #tucked then
			badgeCount.set(tostring(#tucked))
			badgeShown = #tucked
		end
		badge.draw(1, Motion.pop(state.now - last, T.pop, BADGE_POP))
	end

	return {
		draw = function(state: View.Now)
			drawAsk(state)
			drawEvent(state)
			drawTucked(state)
		end,
	}
end

return Cards
