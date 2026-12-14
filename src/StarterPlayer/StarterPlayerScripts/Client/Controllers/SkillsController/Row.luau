--!strict
--[[
	Row: one stat of a tree on the Skills tab. Its words say what it gives now
	and at its next rank; + spends a point on it at once, and - takes the
	newest back for a minute. Its ranks fill a bar shaped like the HUD's
	health tube, a notch between ranks, and the skill that unlocks at one of
	them splits the bar at that rank: pressing it wears or takes it off once
	unlocked, and says what it still needs while locked.
	A private part of SkillsController.

	  Row.new(parent, id, skill, rows, width, y, colour, actions) -> row
	  row.render(state, now, worn)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)
local Ui = require(script:FindFirstAncestor("Client").Ui)
local Layouts = require(script.Parent.Layout)
local Looks = require(script.Parent.Looks)
local TabData = require(script.Parent.TabData)

local Glass = Ui.Glass
local Bars = require(script:FindFirstAncestor("Client").Ui.Glass.Bars)
local Core = Glass.Core
local C = Glass.C
local F = Glass.F

local CARD_GLASS = 0.5
local DIM_BUTTON_TEXT = 0.55 -- a button that can't be pressed yet
local TAG_WIDTH = 5 -- a chip's tag, in its text sizes
local FILL_LIGHT = 0.35 -- the rank bar's fill: its colour toward white at the top
local FILL_DARK = 0.25 -- and toward black at the bottom, as the health tube's

export type Actions = {
	add: (id: string, button: Core.Button) -> (),
	undo: (id: string) -> (),
	wear: (id: string) -> (),
	explain: (id: string) -> (),
	reset: (treeId: string) -> (),
}

export type Row = { render: (state: TabData.State, now: number, worn: { [string]: boolean }) -> () }

local Row = {}

local function hex(colour: Color3): string
	return "#" .. colour:ToHex()
end

local function tinted(text: string, colour: Color3): string
	return `<font color="{hex(colour)}">{text}</font>`
end

-- A square glass button with one big glyph (+ or -).
local function glyphButton(parent: Instance, glyph: string, kind: string, size: number): Core.Button
	local b = Glass.button(parent, glyph, kind, Vector2.new(size, size), 0)
	b.label.FontFace = F.bold
	b.label.TextSize = math.round(size * 0.6)
	b.root.AnchorPoint = Vector2.new(0, 0.5)
	b.root.ZIndex = 4
	return b
end

-- The health tube's shading in a tree's colour: light on top, deep below.
local function fillOf(colour: Color3): ColorSequence
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0, colour:Lerp(Color3.new(1, 1, 1), FILL_LIGHT)),
		ColorSequenceKeypoint.new(0.48, colour),
		ColorSequenceKeypoint.new(1, colour:Lerp(Color3.new(0, 0, 0), FILL_DARK)),
	})
end

type Run = { tube: Bars.Tube, first: number, count: number }

-- One rank bar for ranks first .. first + count - 1, a notch between each.
local function rankBar(track: Frame, name: string, first: number, count: number, order: number, r: Layouts.Rows, fill: ColorSequence): Run
	local notches = {}
	for k = 1, count - 1 do
		table.insert(notches, k / count)
	end
	local tube = Bars.tube(track, name, { height = r.bar, fill = fill, notches = notches, plain = true, z = 3 })
	tube.root.Size = UDim2.fromOffset(count * r.rankWidth, r.bar)
	tube.root.LayoutOrder = order
	return { tube = tube, first = first, count = count }
end

local function setEnabled(b: Core.Button, on: boolean)
	b.button.Interactable = on
	b.plate.setLook(if on then "selected" else "idle")
	b.label.TextColor3 = if on then C.gold else C.tone
	b.label.TextTransparency = if on then 0 else DIM_BUTTON_TEXT
end

-- What the stat below still needs before this one can take a point, in words (nil: nothing).
local function needsText(state: TabData.State, node: SkillTrees.Node): string?
	local parts = {}
	for need, rank in node.needs or {} do
		if (state.ranks[need] or 0) < rank then
			table.insert(parts, `{SkillTrees.nodes[need].name} rank {rank}`)
		end
	end
	return if #parts > 0 then "Needs " .. table.concat(parts, " and ") else nil
end

type Chip = { render: (state: TabData.State, rank: number, isWorn: boolean) -> () }

-- The skill on the track: its icon, its name (and words on PC) and a tag saying where it stands.
local function buildChip(track: Frame, skill: string, at: number, r: Layouts.Rows, colour: Color3, actions: Actions): Chip
	local node = SkillTrees.nodes[skill]
	local w, h = r.chip.X, r.chip.Y
	local plate = Core.plate(track, "Skill", { radius = math.min(12, h / 2), glass = 0.4, glow = false, button = true, z = 3 })
	local button = plate.root :: TextButton
	button.Size = UDim2.fromOffset(w, h)
	button.LayoutOrder = 2
	Core.pressable(button, 1.03, 0.97)

	local inset = math.max(3, math.round((h - r.chipIcon) / 2))
	local iconBox = Core.frame(button, "IconBox", 4)
	iconBox.AnchorPoint = Vector2.new(0, 0.5)
	iconBox.Position = UDim2.new(0, inset, 0.5, 0)
	iconBox.Size = UDim2.fromOffset(r.chipIcon, r.chipIcon)
	iconBox.BackgroundColor3 = colour
	Core.corner(iconBox, UDim.new(0.26, 0))
	local iconRim = Core.stroke(iconBox, colour, 1, 0)
	local look = Looks.ICONS[skill]
	local icon = Core.icon(iconBox, look.name, r.chipIcon * 0.6, colour, 5)
	icon.Rotation = look.rotation

	local tagWidth = r.tag * TAG_WIDTH
	local tag = Core.frame(button, "Tag", 4)
	tag.AnchorPoint = Vector2.new(1, 0.5)
	tag.Position = UDim2.new(1, -inset, 0.5, 0)
	tag.Size = UDim2.fromOffset(tagWidth, r.tag + 8)
	Core.corner(tag, UDim.new(0, 5))
	local tagRim = Core.stroke(tag, C.tone, 1, 0.3)
	local tagText = Core.text(tag, "Label", { font = F.bold, size = r.tag, colour = C.tone, z = 4 })
	tagText.label.Size = UDim2.fromScale(1, 1)

	local textX = inset + r.chipIcon + inset + 2
	local textWidth = w - textX - tagWidth - inset - 6
	local nameHeight = r.chipName + 4
	local wordsHeight = if r.chipText > 0 then 2 * (r.chipText + 3) else 0
	local top = (h - nameHeight - wordsHeight) / 2
	local name = Core.text(button, "Name", { font = F.semibold, size = r.chipName, colour = C.text, alignX = Enum.TextXAlignment.Left, z = 4 })
	Core.place(name.label, textX, top, textWidth, nameHeight)
	name.label.TextTruncate = Enum.TextTruncate.AtEnd
	name.set(node.name)
	if r.chipText > 0 then
		local words = Core.text(button, "Words", { font = F.body, size = r.chipText, colour = C.toneLight, alignX = Enum.TextXAlignment.Left, alignY = Enum.TextYAlignment.Top, z = 4 })
		Core.place(words.label, textX, top + nameHeight, textWidth, wordsHeight)
		words.label.TextWrapped = true
		words.label.TextTruncate = Enum.TextTruncate.AtEnd
		words.set(node.text)
	end

	local unlocked = false
	button.Activated:Connect(function()
		if unlocked then
			actions.wear(skill)
		else
			actions.explain(skill)
		end
	end)

	local function render(state: TabData.State, rank: number, isWorn: boolean)
		unlocked = state.unlocked[skill] == true
		plate.setLook(if isWorn then "selected" else "idle")
		iconBox.BackgroundTransparency = if unlocked then 0.08 else 1
		iconRim.Color = if unlocked then colour else C.tone
		iconRim.Transparency = if unlocked then 0 else 0.45
		icon.ImageColor3 = if unlocked then C.glass else C.toneLight
		name.label.TextColor3 = if unlocked then C.text else C.toneLight
		local tagColour = if isWorn then C.gold elseif unlocked then colour else C.toneLight
		tagRim.Color = tagColour
		tagText.label.TextColor3 = tagColour
		tagText.set(if isWorn then "WORN" elseif unlocked then "WEAR" elseif rank < at then `RANK {at}` else `LV {node.level}`)
	end

	return { render = render }
end

function Row.new(parent: Instance, id: string, skill: string?, r: Layouts.Rows, width: number, y: number, colour: Color3, actions: Actions): Row
	local node = SkillTrees.nodes[id]
	assert(node.kind == "stat", `SkillsController.Row: {id} is not a stat`)
	local at = if skill then assert(SkillTrees.nodes[skill].needs)[id] else nil
	assert(skill == nil or at ~= nil, `SkillsController.Row: {tostring(skill)} doesn't unlock on {id}`)
	local edge = if r.stacked then 6 else 12

	local card = Core.frame(parent, id, 2)
	card.Position = UDim2.fromOffset(0, y)
	card.Size = UDim2.fromOffset(width, r.height)
	card.BackgroundColor3 = C.glass
	card.BackgroundTransparency = CARD_GLASS
	Core.corner(card, UDim.new(0, if r.stacked then 10 else 14))
	local cardRim = Core.stroke(card, C.tone, 1, 0.75)

	-- phones put the words and buttons on top and the track under them; PC has one line
	local topHeight = if r.stacked then r.button + 4 else r.height
	local disc = Core.frame(card, "Icon", 3)
	disc.AnchorPoint = Vector2.new(0.5, 0.5)
	disc.Position = UDim2.fromOffset(edge + r.icon / 2, topHeight / 2)
	disc.Size = UDim2.fromOffset(r.icon, r.icon)
	disc.BackgroundColor3 = colour
	Core.corner(disc)
	local discRim = Core.stroke(disc, colour, 2, 0)
	local look = Looks.ICONS[id]
	local icon = Core.icon(disc, look.name, r.icon * 0.52, colour, 4)
	icon.Rotation = look.rotation

	-- buttons, right to left: + (or MAX), then - beside it while its minute lasts
	local plusX = width - edge - r.button
	local undoX = plusX - (if r.stacked then 6 else 10) - r.button
	local plus = glyphButton(card, "+", "primary", r.button)
	plus.root.Position = UDim2.fromOffset(plusX, topHeight / 2)
	plus.button.Activated:Connect(function()
		actions.add(id, plus)
	end)
	local undo = glyphButton(card, "-", "secondary", r.button)
	undo.root.Position = UDim2.fromOffset(undoX, topHeight / 2)
	undo.button.Activated:Connect(function()
		actions.undo(id)
	end)
	local maxed = Core.text(card, "Max", { font = F.bold, size = r.line, colour = C.toneLight, z = 4 })
	maxed.label.AnchorPoint = Vector2.new(0, 0.5)
	maxed.label.Position = UDim2.fromOffset(plusX, topHeight / 2)
	maxed.label.Size = UDim2.fromOffset(r.button, r.button)
	maxed.set("MAX")

	-- words: the name, then one or two lines (rich text, so a part can be gold or red)
	local textX = edge + r.icon + (if r.stacked then 8 else 18)
	local name = Core.text(card, "Name", { font = F.semibold, size = r.name, colour = C.text, alignX = Enum.TextXAlignment.Left, z = 3 })
	name.set(node.name)
	local lines: { TextLabel } = {}
	for i = 1, 2 do
		local l = Core.text(card, "Line" .. i, { font = F.body, size = r.line, colour = C.toneLight, alignX = Enum.TextXAlignment.Left, z = 3 }).label
		l.RichText = true
		l.TextTruncate = Enum.TextTruncate.AtEnd
		lines[i] = l
	end

	-- the track: the rank bar, split by the skill at the rank that unlocks it
	local track = Core.frame(card, "Track", 3)
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, r.barGap)
	list.Parent = track
	local fill = fillOf(colour)
	local split = at or node.maxRank
	local runs: { Run } = { rankBar(track, "Ranks", 1, split, 1, r, fill) }
	if split < node.maxRank then
		table.insert(runs, rankBar(track, "RanksAfter", split + 1, node.maxRank - split, 3, r, fill))
	end
	local chip = if skill and at then buildChip(track, skill, at, r, colour, actions) else nil
	local trackWidth = node.maxRank * r.rankWidth + (if chip then r.chip.X + (#runs) * r.barGap else 0)
	local trackHeight = if chip then r.chip.Y else r.bar
	track.AnchorPoint = Vector2.new(0, 0.5)
	track.Size = UDim2.fromOffset(trackWidth, trackHeight)
	if r.stacked then
		track.Position = UDim2.fromOffset(textX, topHeight + (r.height - topHeight) / 2)
	else
		track.Position = UDim2.fromOffset(textX + r.text + 24, r.height / 2)
	end

	local function render(state: TabData.State, now: number, worn: { [string]: boolean })
		local rank = state.ranks[id] or 0
		local owned = rank > 0
		local top = rank >= node.maxRank
		local canAdd = state.loaded and not top and state.problems[id] == nil
		local undoing = (state.undoUntil[id] or 0) > now
		local needs = if state.loaded and not owned then needsText(state, node) else nil
		local locked = needs ~= nil

		cardRim.Color = if canAdd then colour else C.tone
		cardRim.Transparency = if canAdd then 0.35 else 0.75
		disc.BackgroundTransparency = if owned then 0.08 else 1
		discRim.Color = if locked then C.tone else colour
		discRim.Transparency = if locked then 0.5 elseif owned then 0 else 0.25
		icon.ImageColor3 = if owned then C.glass elseif locked then C.tone else colour
		name.label.TextColor3 = if locked then C.toneLight else C.text
		for _, run in runs do
			run.tube.set(math.clamp(rank - run.first + 1, 0, run.count) / run.count, now)
			run.tube.step(now)
		end
		if chip and skill then
			chip.render(state, rank, worn[skill] == true)
		end

		-- the words: what it gives now; the next rank, gold while a point can go there now
		local label = Looks.label(node)
		local nextColour = if canAdd then C.gold else C.toneLight
		local words: { string } = {}
		if top then
			words = { `{Looks.amount(node, rank)} {label}` }
		elseif needs then
			words = if r.stacked then { tinted(needs, C.warn) }
				else { tinted(`Next rank: {Looks.amount(node, 1)} {label}`, nextColour), tinted(needs, C.warn) }
		elseif not owned then
			words = { tinted(`Next rank: {Looks.amount(node, 1)} {label}`, nextColour) }
		elseif r.stacked then
			words = { `{Looks.amount(node, rank)} {label}   {tinted(`Next: {Looks.amount(node, rank + 1)}`, nextColour)}` }
		else
			words = { `{Looks.amount(node, rank)} {label}`, tinted(`Next rank: {Looks.amount(node, rank + 1)}`, nextColour) }
		end

		plus.root.Visible = not top
		setEnabled(plus, canAdd)
		maxed.label.Visible = top
		undo.root.Visible = undoing

		-- placed centred in the top part, kept clear of the buttons
		local textRight = if r.stacked then (if undoing then undoX else plusX) - 8 else textX + r.text
		local textWidth = textRight - textX
		local nameHeight, lineHeight = r.name + 4, r.line + 4
		local y0 = (topHeight - nameHeight - #words * lineHeight) / 2
		Core.place(name.label, textX, y0, textWidth, nameHeight)
		for i, l in lines do
			l.Visible = words[i] ~= nil
			l.Text = words[i] or ""
			Core.place(l, textX, y0 + nameHeight + (i - 1) * lineHeight, textWidth, lineHeight)
		end
	end

	return { render = render }
end

return Row
