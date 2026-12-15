--!strict
--[[
	DialogueController.Bought: the YOU BOUGHT (or YOU MADE) card over a shop counter (the
	approved counter talk, option B, user 2026-12-14). The screen dims and a
	gold-rimmed card shows the item's render big over its shadow, its name
	in gold, its rarity and kind with what it's for, and two buttons: HOLD IT
	(a tool) or WEAR IT (gear, a bag), which equips it, and KEEP SHOPPING.
	An item with no slot shows only KEEP SHOPPING.

	  Bought.new(group, phone, onPick) -> Bought   group: the screen's centre
	                                    group; onPick("equip" | "close")
	  b.show(item, at, how)             a Tables.Items key, from os.clock() `at`;
	                                    how: "bought" or "made" (a craft)
	  b.hide()
	  b.isOpen() -> boolean
	  b.setBusy(busy)                   the equip is on its way: no second press
	  b.step(now, alpha)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Items = require(ReplicatedStorage.Shared.Tables.Items)
local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local ItemArt = require(UiFolder.ItemArt)
local Buttons = require(UiFolder.Glass.Buttons)
local Fade = require(script.Parent.Fade)
local Layout = require(script.Parent.Layout)

local C = Core.C
local F = Core.F

export type Pick = "equip" | "close"
export type How = "bought" | "made"

export type Bought = {
	show: (item: string, at: number, how: How) -> (),
	hide: () -> (),
	isOpen: () -> boolean,
	setBusy: (busy: boolean) -> (),
	step: (now: number, alpha: number) -> (),
}

type Look = {
	card: Vector2,
	pad: number,
	kicker: number,
	name: number,
	meta: number,
	button: number,
	buttonHeight: number,
	gap: number,
}

local LOOKS: { pc: Look, phone: Look } = {
	pc = {
		card = Vector2.new(640, 560),
		pad = 40,
		kicker = Layout.words(14),
		name = Layout.heading(35),
		meta = Layout.words(15),
		button = Layout.heading(17),
		buttonHeight = 58,
		gap = 12,
	},
	phone = {
		card = Vector2.new(380, 340),
		pad = 18,
		kicker = Layout.words(10),
		name = Layout.heading(20),
		meta = Layout.words(11),
		button = Layout.heading(11),
		buttonHeight = 44,
		gap = 8,
	},
}

local CARD_RADIUS = 26
local CARD_EDGE = 5
local BUTTON_RADIUS = 14
local DIM = 0.45 -- the screen behind the card
local KICKER_TRACKING = Layout.wordsTracking(0.28)
local NAME_TRACKING = Layout.headingTracking(0.03, "smallCaps")
local BUTTON_TRACKING = Layout.headingTracking(0.12, "capitals")
local ART_SHARE = 0.7 -- of the card's width
local SHADOW = 0.45
local IN_TIME = 0.24
local OUT_TIME = 0.16
local NAME_GOLD = Core.stops({ { 0, "fff7de" }, { 0.38, "f7e2a6" }, { 0.7, "e2b65e" }, { 1, "b98a3c" } })
local LOOK = Core.lookFrom("idle", { rim = C.goldRim, rimA = 0.72, glow = C.gold, glowA = 0.24 })
local LABELS = { hold = "HOLD IT", wear = "WEAR IT", keep = "KEEP SHOPPING" }
local KICKERS = { bought = "YOU BOUGHT", made = "YOU MADE" }

local Bought = {}

-- "Common tool · Pans a creek for gold", "Rare bag · 12 more bag slots".
function Bought.describe(key: string): string
	local item = Items[key]
	local kind = if item.slot == "Bag" then "bag" else string.lower(item.kind)
	local what = if item.space then `{item.space} more bag slots` else item.about
	local head = `{item.rarity} {kind}`
	return if what then `{head}  ·  {what}` else head
end

local function words(parent: Instance, name: string, options: Core.TextOptions, height: number, order: number): Core.Text
	local t = Core.text(parent, name, options)
	t.label.Size = UDim2.new(1, 0, 0, height)
	t.label.LayoutOrder = order
	return t
end

function Bought.new(group: Frame, phone: boolean, onPick: (pick: Pick) -> ()): Bought
	local look = if phone then LOOKS.phone else LOOKS.pc
	local holder = Core.frame(group, "Bought", 10)
	holder.Size = UDim2.fromScale(1, 1)

	-- The dim catches every click behind the card (a frame alone lets them through).
	local dim = Instance.new("TextButton")
	dim.Name = "Dim"
	dim.Text = ""
	dim.AutoButtonColor = false
	dim.Selectable = false
	dim.AnchorPoint = Vector2.new(0.5, 0.5)
	dim.Position = UDim2.fromScale(0.5, 0.5)
	dim.Size = UDim2.fromScale(8, 8) -- past every edge of any screen
	dim.BackgroundColor3 = C.night
	dim.BackgroundTransparency = 1 - DIM
	dim.BorderSizePixel = 0
	dim.ZIndex = 1
	dim.Parent = holder

	local plate = Core.plate(holder, "Card", { radius = CARD_RADIUS, edge = CARD_EDGE, z = 2 })
	plate.setLook(LOOK)
	local card = plate.root
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.Size = UDim2.fromOffset(look.card.X, look.card.Y)
	local scale = Instance.new("UIScale")
	scale.Parent = card

	local body = Core.frame(card, "Body", 2)
	body.Size = UDim2.fromScale(1, 1)
	local pad = Instance.new("UIPadding")
	for _, side in { "PaddingLeft", "PaddingRight", "PaddingTop", "PaddingBottom" } do
		(pad :: any)[side] = UDim.new(0, look.pad)
	end
	pad.Parent = body
	local stack = Instance.new("UIListLayout")
	stack.SortOrder = Enum.SortOrder.LayoutOrder
	stack.HorizontalAlignment = Enum.HorizontalAlignment.Center
	stack.Padding = UDim.new(0, look.gap)
	stack.Parent = body

	local kickerHeight = Layout.lineBox(look.kicker, Layout.EM.words)
	local nameHeight = Layout.lineBox(look.name, Layout.EM.heading, 1.1)
	local metaHeight = Layout.lineBox(look.meta, Layout.EM.words, 1.2)
	local inner = look.card - Vector2.new(2 * look.pad, 2 * look.pad)
	local artHeight = inner.Y - kickerHeight - nameHeight - metaHeight - look.buttonHeight - 4 * look.gap

	local kicker = words(body, "Kicker", {
		font = F.bold,
		size = look.kicker,
		colour = C.gold,
		tracking = KICKER_TRACKING,
		z = 3,
	}, kickerHeight, 1)
	kicker.set(KICKERS.bought)

	local artBox = Core.frame(body, "Art", 3)
	artBox.Size = UDim2.new(ART_SHARE, 0, 0, artHeight)
	artBox.LayoutOrder = 2
	local picture = Core.image(artBox, "Picture", 4)
	picture.Size = UDim2.fromScale(1, 1)
	picture.ScaleType = Enum.ScaleType.Fit
	local shadow = Core.image(artBox, "Shadow", 3)
	shadow.Size = UDim2.fromScale(1, 1)
	shadow.Position = UDim2.fromOffset(0, if phone then 5 else 10)
	shadow.ScaleType = Enum.ScaleType.Fit
	shadow.ImageColor3 = C.night
	shadow.ImageTransparency = SHADOW

	local name = words(body, "Name", {
		font = F.heading,
		size = look.name,
		colour = C.white,
		tracking = NAME_TRACKING,
		caps = true,
		z = 3,
	}, nameHeight, 3)
	name.label.TextTruncate = Enum.TextTruncate.AtEnd
	Core.gradient(name.label, NAME_GOLD, nil, 90)
	local meta = words(body, "Meta", { font = F.body, size = look.meta, colour = C.toneLight, z = 3 }, metaHeight, 4)
	meta.label.TextTruncate = Enum.TextTruncate.AtEnd

	local row = Core.frame(body, "Buttons", 3)
	row.Size = UDim2.new(1, 0, 0, look.buttonHeight)
	row.LayoutOrder = 5
	local rowList = Instance.new("UIListLayout")
	rowList.FillDirection = Enum.FillDirection.Horizontal
	rowList.HorizontalAlignment = Enum.HorizontalAlignment.Center
	rowList.SortOrder = Enum.SortOrder.LayoutOrder
	rowList.Padding = UDim.new(0, look.gap)
	rowList.Parent = row

	local busy = false
	local function button(label: string, kind: Buttons.Kind, order: number, pick: Pick): TextButton
		local b = Instance.new("TextButton")
		b.Name = label
		b.Text = ""
		b.AutoButtonColor = false
		b.BackgroundTransparency = 1
		b.ZIndex = 3
		b.LayoutOrder = order
		b.Parent = row
		local t = Core.text(b, "Words", { font = F.heading, size = look.button, colour = C.silverHi, tracking = BUTTON_TRACKING, z = 4 })
		t.label.Size = UDim2.fromScale(1, 1)
		t.set(label)
		local face = Buttons.face(b, t.label, BUTTON_RADIUS)
		face.set(kind)
		Core.pressable(b, 1.04, 0.96, function(on)
			face.paint(on)
		end)
		b.Activated:Connect(function()
			if not busy then
				onPick(pick)
			end
		end)
		return b
	end
	local equip = button(LABELS.hold, "gold", 1, "equip")
	local equipWords = (equip:FindFirstChild("Words") :: TextLabel)
	local keep = button(LABELS.keep, "glass", 2, "close")

	local fade = Fade.new(holder)
	local shownAt: number? = nil
	local hiddenAt: number? = nil

	return {
		show = function(key: string, at: number, how: How)
			local item = Items[key]
			assert(item ~= nil, `Bought.show: no item '{key}'`)
			fade.restyle(function()
				kicker.set(KICKERS[how])
				local art = ItemArt.of(key) or ""
				picture.Image = art
				shadow.Image = art
				name.set(item.name)
				meta.set(Bought.describe(key))
				local half = (inner.X - look.gap) / 2
				equip.Visible = item.slot ~= nil
				equip.Size = UDim2.fromOffset(half, look.buttonHeight)
				keep.Size = UDim2.fromOffset(half, look.buttonHeight)
				local words = if item.slot == "Tool" then LABELS.hold else LABELS.wear
				equipWords.Text = Core.styled(words, F.heading, look.button, BUTTON_TRACKING, false)
			end)
			busy = false
			shownAt = at
			hiddenAt = nil
		end,
		hide = function()
			if shownAt and hiddenAt == nil then
				hiddenAt = os.clock()
			end
		end,
		isOpen = function()
			return shownAt ~= nil and hiddenAt == nil
		end,
		setBusy = function(on: boolean)
			busy = on
		end,
		step = function(now: number, alpha: number)
			if shownAt == nil then
				fade.set(0)
				return
			end
			local shown = Core.easeOut((now - shownAt) / IN_TIME)
			if hiddenAt then
				shown *= 1 - math.clamp((now - hiddenAt) / OUT_TIME, 0, 1)
				if shown <= 0 then
					shownAt, hiddenAt = nil, nil
				end
			end
			scale.Scale = 0.94 + 0.06 * shown
			fade.set(shown * alpha)
		end,
	}
end

return Bought
