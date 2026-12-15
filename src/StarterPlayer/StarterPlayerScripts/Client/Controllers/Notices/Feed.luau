--!strict
--[[
	Feed: what you picked up, a HUD plate each at the bottom left (top left
	on a phone), newest lowest: the item's render in its tile, its name, its
	rarity (and kind on PC) and how many. The same thing again adds to its
	row. A pick-up the bag had no room for shows as a red "Bag full" row
	with the item's render dulled. Money lands here too where the HUD has
	no room for its chips (Queue's moneyInFeed). A private part of Notices.

	  Feed.new(gui, layout) -> View
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Motion = require(ReplicatedStorage.Shared.Notices.Motion)
local Queue = require(ReplicatedStorage.Shared.Notices.Queue)
local T = require(ReplicatedStorage.Shared.Notices.Times)
local Words = require(ReplicatedStorage.Shared.Notices.Words)
local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local Tile = require(UiFolder.Glass.Tile)
local Parts = require(script.Parent.Parts)
local Piece = require(script.Parent.Piece)
local View = require(script.Parent.View)

local Feed = {}

local C = Core.C

local EDGE = 4 -- the plate's inner edge line
local BUMP = 0.08 -- how much a row grows when more of the same lands on it
local LINE_GAP = 0.3 -- between the name and the line under it, per name size
local WAITING_LEAST = 0.8 -- a full bag's line shrinks this far to show whole, then cuts off

-- Money rows: the tile's icon and the count's colour.
local MONEY: { [string]: { icon: string, colour: Color3 } } = {
	dollars = { icon = "coin", colour = C.gold },
	eagles = { icon = "eagle", colour = C.steel },
}

type Slot = {
	piece: Piece.Piece,
	plate: Core.Plate,
	tile: Tile.Tile,
	name: Core.Text,
	sub: Parts.Fitter,
	subLabel: TextLabel,
	count: Core.Text,
	shownId: number?,
	shownN: number?,
}

function Feed.new(gui: Instance, layout: HudLayout.Layout): View.View
	local f = layout.notices.feed
	local group = HudLayout.group(gui, layout.anchors.feed, layout)
	group.Name = "Feed"
	local wordsX = f.padLeft + f.tile + f.gapIn
	local bodyW = f.w - wordsX - f.padRight
	local lineGap = math.round(f.name * LINE_GAP)

	local slots: { Slot } = {}
	for i = 1, f.most do
		local piece = Piece.new(group, `Row{i}`, Vector2.new(0, 0.5), 2)
		local plate = Core.plate(piece.root, "Plate", { radius = f.radius, edge = EDGE, z = 2 })
		plate.root.Size = UDim2.fromScale(1, 1)
		local host = plate.root

		local tile = Tile.new(host, f.tile, f.tileRadius)
		tile.root.Position = UDim2.fromOffset(f.padLeft + f.tile / 2, f.row / 2)
		tile.root.ZIndex = 3

		-- The words and the count share the row as the canvas's flex row does: the count is as
		-- wide as its number and the words take the rest (all of it when the count is hidden).
		local body = Core.frame(host, "Body", 3)
		body.Position = UDim2.fromOffset(wordsX, 0)
		body.Size = UDim2.new(0, bodyW, 1, 0)
		local across = Instance.new("UIListLayout")
		across.FillDirection = Enum.FillDirection.Horizontal
		across.VerticalAlignment = Enum.VerticalAlignment.Center
		across.SortOrder = Enum.SortOrder.LayoutOrder
		across.Padding = UDim.new(0, f.gapIn)
		across.Parent = body

		local words = Core.frame(body, "Words", 3)
		words.Size = UDim2.fromScale(0, 1)
		words.LayoutOrder = 1
		local grow = Instance.new("UIFlexItem")
		grow.FlexMode = Enum.UIFlexMode.Fill
		grow.Parent = words
		local list = Instance.new("UIListLayout")
		list.FillDirection = Enum.FillDirection.Vertical
		list.VerticalAlignment = Enum.VerticalAlignment.Center
		list.SortOrder = Enum.SortOrder.LayoutOrder
		list.Padding = UDim.new(0, lineGap)
		list.Parent = words
		local name = Parts.text(words, "Name", "say", f.name, 3)
		name.label.TextXAlignment = Enum.TextXAlignment.Left
		name.label.TextTruncate = Enum.TextTruncate.AtEnd
		name.label.LayoutOrder = 1
		local sub = Parts.text(words, "Sub", "sub", f.sub, 3)
		sub.label.TextXAlignment = Enum.TextXAlignment.Left
		sub.label.TextTruncate = Enum.TextTruncate.AtEnd
		sub.label.RichText = true
		sub.label.LayoutOrder = 2

		local count = Parts.word(body, "Count", "count", f.count, 2, 3)

		slots[i] = {
			piece = piece,
			plate = plate,
			tile = tile,
			name = name,
			sub = Parts.fitter(sub.label, "sub", f.sub, WAITING_LEAST),
			subLabel = sub.label,
			count = count,
			shownId = nil,
			shownN = nil,
		}
	end

	-- A row's look, tile and words (the fade keeps each part's own strength, so through restyle).
	local function fill(slot: Slot, row: Queue.Row)
		local money = MONEY[row.kind]
		local full = row.kind == "full"
		local shown = if row.item then Parts.item(row.item) else nil
		slot.piece.restyle(function()
			slot.plate.setLook(if full then "warn" else "idle")
			if shown then
				slot.tile.set({
					kind = "item",
					art = shown.art,
					icon = shown.icon,
					inset = f.inset,
					rarity = shown.colour,
					solid = true,
					dull = full,
					still = true,
				})
			elseif money then
				slot.tile.set({ kind = "item", icon = money.icon, tint = money.colour, solid = true, still = true })
			end
			slot.name.label.TextColor3 = if full then C.warn else C.title
			slot.count.label.TextColor3 = if money then money.colour else C.white
		end)
		slot.count.label.Visible = not full
		slot.name.set(if full then Words.BAG_FULL else row.name)
		local sub = ""
		if shown and not full then
			local rarity = `<font color="#{shown.colour:ToHex()}">{Core.escape(shown.rarity)}</font>`
			sub = if f.kind then `{rarity}{Words.SEP}{Core.escape(shown.kind)}` else rarity
		end
		slot.sub(sub)
		slot.subLabel.Visible = sub ~= "" or full
		slot.shownId = row.id
	end

	-- The count, or for a full bag (no count) how many wait for room: both follow `n`.
	local function count(slot: Slot, row: Queue.Row)
		if row.kind == "full" then
			slot.sub(Core.escape(Words.waitingForRoom(row.n, row.name)), bodyW)
		elseif row.kind == "dollars" then
			slot.count.set(`+${Words.money(row.n)}`)
		else
			slot.count.set(`+{Words.money(row.n)}`)
		end
		slot.shownN = row.n
	end

	local function draw(state: View.Now)
		local now = state.now
		local life = Queue.feedLife(state.level)
		local taken: { [number]: boolean } = {}
		-- The feed is the HUD's: it steps aside with it.
		local rows = if state.hudShown and state.level ~= "off" then state.queue:shownRows(now, state.level) else {}
		for _, shown in rows do
			local row = shown.item
			local slot = slots[row.slot]
			if slot == nil or taken[row.slot] then
				continue
			end
			taken[row.slot] = true
			if slot.shownId ~= row.id then
				fill(slot, row)
				slot.shownN = nil
			end
			if slot.shownN ~= row.n then
				count(slot, row)
			end
			local rank = shown.rank
			local inT = Motion.ease((now - row.born) / T.feedIn)
			local alpha = inT * (1 - Motion.clamp01((now - row.at - life) / T.feedOut))
			local scale = if row.bumpAt then Motion.pop(now - row.bumpAt, T.pop, BUMP) else 1
			slot.piece.place(f.x, f.bottom - (rank + 1) * f.row - rank * f.gap, f.w, f.row)
			slot.piece.draw(alpha, scale, (1 - inT) * -f.slide, 0)
		end
		for i, slot in slots do
			if not taken[i] then
				slot.piece.draw(0)
				slot.shownId = nil
			end
		end
	end

	return { draw = draw }
end

return Feed
