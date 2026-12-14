--!strict
--[[
	Side: the Map page's right-hand column, the list of found places and the
	picked place's card (on phones the card takes the list's place). A private
	part of MapController.

	  Side.new(parent, layout, actions) -> side
	  side.render(view)   the whole column from one View; cheap enough to call
	                      as distances change
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NpcTypes = require(ReplicatedStorage.Shared.Tables.NpcTypes)
local Places = require(ReplicatedStorage.Shared.Tables.Places)
local Ui = require(script:FindFirstAncestor("Client").Ui)
local Kinds = require(script.Parent.Kinds)
local Layouts = require(script.Parent.Layout)

local Glass = Ui.Glass
local Core = Glass.Core
local C = Glass.C
local F = Glass.F

local GAP = 14 -- between the list and the card
local CARD_GAP = 8
local HINT_HEIGHT = 220
local HEAD_HEIGHT = 28
local ROW_PAD = 3 -- room for a row's hover, which a scroller clips
local CLOSE_WIDTH = 44
local WAITING = "Waiting for your map from the server…"
local NOTHING_FOUND = "No places found yet.\n\nWalk into one to put it on your map."
local HOW_TO = "Pick a place on the map or in the list.\n\nPlaces stay hidden until you find them.\n\n"
	.. "Your waypoint shows on the compass at the top of the screen."

export type View = {
	places: { Places.Place }?, -- the found places; nil until the server has sent them
	pinned: Places.Place?,
	selected: Places.Place?,
	-- a place's distance ("380 m"), its heading, and whether the player stands in it
	far: (place: Places.Place) -> (string, string, boolean),
}

export type Actions = {
	choose: (place: Places.Place) -> (),
	close: () -> (),
	set: (place: Places.Place) -> (),
	clear: () -> (),
}

export type Side = { render: (view: View) -> () }

type Row = {
	root: GuiObject,
	setLook: (chosen: boolean) -> (),
	far: Core.Text,
	flag: ImageLabel,
}

local Side = {}

local function text(parent: Instance, name: string, font: Font, size: number, colour: Color3, alignX: Enum.TextXAlignment?): Core.Text
	return Core.text(parent, name, { font = font, size = size, colour = colour, alignX = alignX or Enum.TextXAlignment.Left, z = 3 })
end

local function spot(item: GuiObject, x: number, y: number, w: number, h: number)
	item.Position = UDim2.fromOffset(x, y)
	item.Size = UDim2.fromOffset(w, h)
end

function Side.new(parent: Instance, layout: Layouts.Layout, actions: Actions): Side
	local spec = layout.side
	local phone = layout.phone
	local shown: View? = nil

	local root = Core.frame(parent, "Side", 2)
	spot(root, spec.x, 0, spec.w, spec.h)

	---------------------------------------------------------------- list

	local listing = Core.frame(root, "Listing", 2)
	listing.Size = UDim2.fromScale(1, 1)
	local heading = text(listing, "Heading", F.display, spec.head, C.title)
	spot(heading.label, 4, 0, spec.w / 2, HEAD_HEIGHT)
	heading.set("PLACES")
	local count = text(listing, "Count", F.semibold, spec.kind, C.toneLight, Enum.TextXAlignment.Right)
	spot(count.label, spec.w / 2, 0, spec.w / 2 - 4, HEAD_HEIGHT)

	local scroller = Instance.new("ScrollingFrame")
	scroller.Name = "Places"
	scroller.BackgroundTransparency = 1
	scroller.BorderSizePixel = 0
	scroller.ScrollingDirection = Enum.ScrollingDirection.Y
	scroller.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroller.CanvasSize = UDim2.new()
	scroller.ScrollBarThickness = if phone then 0 else 4
	scroller.ScrollBarImageColor3 = C.silver
	scroller.ScrollBarImageTransparency = 0.4
	scroller.ZIndex = 2
	scroller.Parent = listing
	local order = Instance.new("UIListLayout")
	order.SortOrder = Enum.SortOrder.LayoutOrder
	order.Padding = UDim.new(0, spec.rowGap)
	order.Parent = scroller
	local scrollPad = Instance.new("UIPadding")
	scrollPad.PaddingTop = UDim.new(0, ROW_PAD)
	scrollPad.PaddingBottom = UDim.new(0, ROW_PAD)
	scrollPad.PaddingLeft = UDim.new(0, ROW_PAD)
	scrollPad.Parent = scroller

	local rows: { [string]: Row } = {}
	local rowWidth = spec.w - 2 * ROW_PAD - (if phone then 0 else 6)
	for i, place in Places.list do
		local look = Kinds[place.kind]
		local plate = Core.plate(scroller, place.id, { radius = if phone then 9 else 12, glass = 0.3, glow = false, button = true })
		local button = plate.root :: TextButton
		button.Size = UDim2.fromOffset(rowWidth, spec.row)
		button.LayoutOrder = i
		button.Visible = false

		local left = if phone then 6 else 10
		local chip = Core.frame(button, "Chip", 2)
		spot(chip, left, (spec.row - spec.chip) / 2, spec.chip, spec.chip)
		Core.corner(chip)
		Core.stroke(chip, look.colour, 1.5, 0)
		Core.icon(chip, look.icon, spec.chip * 0.55, look.colour, 3)

		local words = left + spec.chip + (if phone then 8 else 12)
		local farWidth = if phone then 58 else 90
		local name = text(button, "Name", F.semibold, spec.name, C.text)
		spot(name.label, words, spec.row / 2 - spec.name - 2, rowWidth - words - farWidth, spec.name + 4)
		name.label.TextTruncate = Enum.TextTruncate.AtEnd
		name.set(place.name)
		local kind = text(button, "Kind", F.body, spec.kind, C.toneLight)
		spot(kind.label, words, spec.row / 2 + 1, rowWidth - words - farWidth, spec.kind + 3)
		kind.set(look.words)

		-- the flag and the distance, side by side at the row's right end
		local tail = Core.frame(button, "Tail", 3)
		spot(tail, rowWidth - farWidth - 10, 0, farWidth, spec.row)
		local run = Instance.new("UIListLayout")
		run.FillDirection = Enum.FillDirection.Horizontal
		run.HorizontalAlignment = Enum.HorizontalAlignment.Right
		run.VerticalAlignment = Enum.VerticalAlignment.Center
		run.SortOrder = Enum.SortOrder.LayoutOrder
		run.Padding = UDim.new(0, 6)
		run.Parent = tail
		local flag = Core.icon(tail, "flag", if phone then 13 else 15, C.gold, 3)
		flag.LayoutOrder = 1
		flag.Visible = false
		local far = text(tail, "Far", F.semibold, spec.far, C.toneLight, Enum.TextXAlignment.Right)
		far.label.LayoutOrder = 2
		far.label.AutomaticSize = Enum.AutomaticSize.X
		far.label.Size = UDim2.fromOffset(0, spec.far + 4)

		local chosen = false
		-- renders repeat as distances change, and must leave a row's hover alone
		local function setLook(on: boolean)
			if on ~= chosen then
				chosen = on
				plate.setLook(if on then "selected" else "idle")
			end
		end
		Core.pressable(button, 1.01, 0.98, function(over)
			if not chosen then
				plate.setLook(if over then "hover" else "idle")
			end
		end)
		button.Activated:Connect(function()
			actions.choose(place)
		end)
		rows[place.id] = { root = button, setLook = setLook, far = far, flag = flag }
	end

	---------------------------------------------------------------- card

	local c = spec.card
	local inner = spec.w - 2 * c.pad

	local cardPlate = Core.plate(root, "Card", { radius = if phone then 12 else 16, glass = 0.45, glow = false, z = 3 })
	local card = cardPlate.root
	card.Visible = false

	local title = text(card, "Title", F.display, c.title, C.title)
	spot(title.label, c.pad, c.pad, inner - CLOSE_WIDTH - 6, c.head)
	title.label.TextWrapped = true

	local close = Glass.button(card, "×", "secondary", Vector2.new(CLOSE_WIDTH, c.head), 0)
	close.root.Position = UDim2.fromOffset(spec.w - c.pad - CLOSE_WIDTH, c.pad)
	close.root.ZIndex = 3
	close.label.TextSize = 22
	close.button.Activated:Connect(actions.close)

	local meta = text(card, "Meta", F.semibold, c.meta, C.goldRim)

	local creatureRows: { { frame: Frame, name: Core.Text, level: Core.Text } } = {}
	local mostCreatures = 0
	for _, place in Places.list do
		mostCreatures = math.max(mostCreatures, #place.creatures)
	end
	for i = 1, mostCreatures do
		local frame = Core.frame(card, "Creature" .. i, 3)
		local line = Core.frame(frame, "Line", 1)
		line.BackgroundColor3 = C.silver
		line.BackgroundTransparency = 0.86
		line.Size = UDim2.new(1, 0, 0, 1)
		local name = text(frame, "Name", F.body, c.text, C.text)
		name.label.Size = UDim2.fromScale(0.72, 1)
		local level = text(frame, "Level", F.bold, c.text, C.text, Enum.TextXAlignment.Right)
		level.label.Size = UDim2.fromScale(0.28, 1)
		level.label.Position = UDim2.fromScale(0.72, 0)
		creatureRows[i] = { frame = frame, name = name, level = level }
	end

	local note = text(card, "Note", F.body, c.meta, C.toneLight)
	note.label.TextWrapped = true
	note.label.TextYAlignment = Enum.TextYAlignment.Top

	local function actionButton(words: string, kind: string, run: (place: Places.Place) -> ()): GuiObject
		local button = Glass.button(card, words, kind, Vector2.new(inner, c.button), 0)
		button.root.ZIndex = 3
		local flag = Core.icon(button.root, "flag", 16, if kind == "primary" then C.gold else C.toneLight, 3)
		flag.Position = UDim2.new(0, 22, 0.5, 0)
		button.button.Activated:Connect(function()
			local view = shown
			if view and view.selected then
				run(view.selected)
			end
		end)
		return button.root
	end
	local setButton = actionButton("SET WAYPOINT", "primary", actions.set)
	local clearButton = actionButton("CLEAR WAYPOINT", "secondary", function()
		actions.clear()
	end)

	---------------------------------------------------------------- hint

	local hint = Core.plate(root, "Hint", { radius = 16, glass = 0.35, glow = false, z = 3 })
	spot(hint.root, 0, spec.h - HINT_HEIGHT, spec.w, HINT_HEIGHT)
	local hintText = text(hint.root, "Text", F.body, 15, C.toneLight, Enum.TextXAlignment.Center)
	spot(hintText.label, 20, 12, spec.w - 40, HINT_HEIGHT - 24)
	hintText.label.TextWrapped = true

	-- phones have no hint box, so an empty list says why itself
	local blank = text(listing, "Blank", F.body, spec.name, C.toneLight, Enum.TextXAlignment.Center)
	spot(blank.label, 8, HEAD_HEIGHT, spec.w - 16, spec.h - HEAD_HEIGHT)
	blank.label.TextWrapped = true

	local function listHeight(below: number)
		local height = spec.h - HEAD_HEIGHT - (if below > 0 then below + GAP else 0)
		spot(scroller, 0, HEAD_HEIGHT, spec.w, height)
	end

	-- Lays the card out for one place and answers how tall it came out.
	local function fillCard(view: View, place: Places.Place): number
		local far, towards, here = view.far(place)
		title.set(place.name)
		meta.set(`{Kinds[place.kind].words} · {if here then "You are here" else `{far} {towards}`}`)
		local y = c.pad + c.head + CARD_GAP / 2
		spot(meta.label, c.pad, y, inner, c.meta + 4)
		y += c.meta + 4 + CARD_GAP

		for i, creature in creatureRows do
			local id = place.creatures[i]
			creature.frame.Visible = id ~= nil
			if id then
				local npc = NpcTypes[id]
				creature.name.set(npc.name)
				creature.level.set(`Level {npc.level}`)
				spot(creature.frame, c.pad, y, inner, c.line)
				y += c.line
			end
		end

		local pinned = view.pinned
		local words = if pinned == place
			then "Your waypoint. Follow the compass."
			elseif pinned and not here then `Replaces your waypoint at {pinned.name}.`
			else ""
		note.label.Visible = words ~= ""
		if words ~= "" then
			note.set(words)
			local height = 2 * (c.meta + 2)
			spot(note.label, c.pad, y + CARD_GAP / 2, inner, height)
			y += height + CARD_GAP
		end

		setButton.Visible = not here and pinned ~= place
		clearButton.Visible = pinned == place
		local button = if setButton.Visible then setButton elseif clearButton.Visible then clearButton else nil
		if phone then
			if button then
				button.Position = UDim2.fromOffset(c.pad, spec.h - c.pad - c.button)
			end
			return spec.h
		end
		if button then
			button.Position = UDim2.fromOffset(c.pad, y + CARD_GAP)
			y += c.button + CARD_GAP
		end
		return y + c.pad
	end

	local function render(view: View)
		shown = view
		local places = view.places
		local found: { [string]: boolean } = {}
		for _, place in places or {} do
			found[place.id] = true
		end
		for id, line in rows do
			line.root.Visible = found[id] == true
			if found[id] then
				local far, _, here = view.far(Places.byId[id])
				line.far.set(if here then "here" else far)
				line.setLook(view.selected ~= nil and view.selected.id == id)
				line.flag.Visible = view.pinned ~= nil and view.pinned.id == id
			end
		end
		count.set(if places then `{#places} of {#Places.list} found` else "")

		local selected = view.selected
		local below = 0
		card.Visible = selected ~= nil
		if selected then
			below = fillCard(view, selected)
			spot(card, 0, spec.h - below, spec.w, below)
		end
		local nothing = if places == nil
			then WAITING
			elseif #places == 0 then NOTHING_FOUND
			else nil
		blank.label.Visible = phone and nothing ~= nil
		blank.set(nothing or "")
		hint.root.Visible = not phone and selected == nil
		if hint.root.Visible then
			below = HINT_HEIGHT
			hintText.set(nothing or HOW_TO)
		end
		local replaced = spec.cardReplacesList and selected ~= nil
		listing.Visible = not replaced
		if not replaced then
			listHeight(below)
		end
	end

	return { render = render }
end

return Side
