--!strict
--[[
	Column: one skill tree as a list read top-down. Each stat is a row with
	what it gives now and at its next rank, and a + that spends a point on
	it there and then. A skill sits indented under the stat that opens it,
	with Learn, then Wear or Take off. A line down the left joins the stats,
	lit as far as they are learned. A private part of SkillsController.

	  Column.new(parent, treeId, layout, box, actions) -> column
	  column.root                 the column's frame (phones show one at a time)
	  column.render(state, now)   every row from the tab's State; now is os.clock()
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)
local Ui = require(script:FindFirstAncestor("Client").Ui)
local Layouts = require(script.Parent.Layout)
local Looks = require(script.Parent.Looks)
local Respec = require(script.Parent.Respec)
local TabData = require(script.Parent.TabData)

local Glass = Ui.Glass
local Core = Glass.Core
local C = Glass.C
local F = Glass.F

local EDGE = 6 -- a row's inner margin
local TRUNK = 3 -- the line joining the stats
local SKILL_ICON = 0.88 -- a skill's icon, of a stat's
local CARD_GLASS = 0.5
local LIT_LINK = 0.1 -- transparency of a learned link
local DIM_LINK = 0.7
local DIM_BUTTON_TEXT = 0.55 -- a button that can't be pressed yet

export type Actions = {
	learn: (id: string, button: Core.Button) -> (),
	undo: (id: string) -> (),
	wear: (id: string) -> (),
	reset: (treeId: string) -> (),
}

export type Column = {
	root: GuiObject,
	render: (state: TabData.State, now: number) -> (),
}

type Row = { render: (state: TabData.State, now: number, worn: { [string]: boolean }) -> () }

local Column = {}

local function rowHeight(r: Layouts.Rows, id: string): number
	return if SkillTrees.nodes[id].kind == "stat" then r.row else r.row + r.line + 4
end

local function hex(colour: Color3): string
	return "#" .. colour:ToHex()
end

-- What still stands between the player and the next rank of `node`, in words (nil: nothing).
-- Returns whether it's a gate (a rank or level still to reach) rather than the price.
local function missing(state: TabData.State, node: SkillTrees.Node): (string?, boolean)
	local problem = state.problems[node.id]
	if problem == nil or problem == "top rank" then
		return nil, false
	end
	local parts = {}
	for need, rank in node.needs or {} do
		if (state.ranks[need] or 0) < rank then
			table.insert(parts, `{SkillTrees.nodes[need].name} rank {rank}`)
		end
	end
	if state.level < node.level then
		table.insert(parts, `level {node.level}`)
	end
	if #parts > 0 then
		return "Needs " .. table.concat(parts, " and "), true
	elseif problem == "not enough points" then
		-- a stat's single point is the strip's to explain; a skill's price is worth saying
		return (if node.cost > 1 then `Needs {node.cost} skill points` else nil), false
	end
	return problem, false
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

local function wideButton(parent: Instance, text: string, kind: string, size: Vector2, textSize: number): Core.Button
	local b = Glass.button(parent, text, kind, size, 0)
	b.label.TextSize = math.min(b.label.TextSize, textSize)
	b.root.AnchorPoint = Vector2.new(0, 0.5)
	b.root.ZIndex = 4
	return b
end

local function setEnabled(b: Core.Button, on: boolean)
	b.button.Interactable = on
	b.plate.setLook(if on then "selected" else "idle")
	b.label.TextColor3 = if on then C.gold else C.tone
	b.label.TextTransparency = if on then 0 else DIM_BUTTON_TEXT
end

-- One row: the card, its icon, up to three lines of text and its buttons.
local function buildRow(canvas: Instance, id: string, r: Layouts.Rows, width: number, y: number, colour: Color3, actions: Actions): Row
	local node = SkillTrees.nodes[id]
	local isStat = node.kind == "stat"
	local x = if isStat then 0 else r.indent
	local w = width - x
	local iconSize = if isStat then r.icon else math.round(r.icon * SKILL_ICON)
	local height = rowHeight(r, id)

	local card = Core.frame(canvas, id, 2)
	card.Position = UDim2.fromOffset(x, y)
	card.Size = UDim2.fromOffset(w, height)
	card.BackgroundColor3 = C.glass
	card.BackgroundTransparency = CARD_GLASS
	Core.corner(card, UDim.new(0, 12))
	local edge = Core.stroke(card, C.tone, 1, 0.75)

	local disc = Core.frame(card, "Icon", 3)
	disc.AnchorPoint = Vector2.new(0.5, 0.5)
	disc.Position = UDim2.new(0, EDGE + r.icon / 2, 0.5, 0)
	disc.Size = UDim2.fromOffset(iconSize, iconSize)
	disc.BackgroundColor3 = colour
	Core.corner(disc, if isStat then nil else UDim.new(0.26, 0))
	local rim = Core.stroke(disc, colour, 2, 0)
	local look = Looks.ICONS[id]
	local icon = Core.icon(disc, look.name, iconSize * 0.52, colour, 4)
	icon.Rotation = look.rotation

	-- buttons, right to left: the main one, then Undo beside it while its minute lasts
	local mainWidth = if isStat then r.button else r.learn
	local mainX = w - EDGE - mainWidth
	local plus: Core.Button? = nil
	local learn: Core.Button? = nil
	local wearOn: Core.Button? = nil
	local wearOff: Core.Button? = nil
	local maxed = Core.text(card, "Max", { font = F.bold, size = r.line, colour = C.toneLight, z = 4 })
	maxed.label.AnchorPoint = Vector2.new(0, 0.5)
	maxed.label.Position = UDim2.new(0, mainX, 0.5, 0)
	maxed.label.Size = UDim2.fromOffset(mainWidth, r.button)
	maxed.set("MAX")
	if isStat then
		local b = glyphButton(card, "+", "primary", r.button)
		b.root.Position = UDim2.new(0, mainX, 0.5, 0)
		b.button.Activated:Connect(function()
			actions.learn(id, b)
		end)
		plus = b
	else
		local size = Vector2.new(r.learn, r.button)
		local b = wideButton(card, `LEARN · {node.cost}`, "primary", size, r.name)
		b.root.Position = UDim2.new(0, mainX, 0.5, 0)
		b.button.Activated:Connect(function()
			actions.learn(id, b)
		end)
		learn = b
		local on = wideButton(card, "WEAR", "primary", size, r.name)
		on.root.Position = b.root.Position
		on.button.Activated:Connect(function()
			actions.wear(id)
		end)
		wearOn = on
		local off = wideButton(card, "TAKE OFF", "secondary", size, r.name)
		off.root.Position = b.root.Position
		off.button.Activated:Connect(function()
			actions.wear(id)
		end)
		wearOff = off
	end
	local undo = glyphButton(card, "-", "secondary", r.button)
	local undoX = mainX - EDGE - r.button
	undo.root.Position = UDim2.new(0, undoX, 0.5, 0)
	undo.button.Activated:Connect(function()
		actions.undo(id)
	end)

	-- text: the name with its pips (and tags), what it does, what it still needs
	local textX = EDGE + r.icon + 12
	local head = Core.frame(card, "Head", 3)
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, math.max(6, r.pip))
	list.Parent = head
	local name = Core.text(head, "Name", { font = F.semibold, size = r.name, colour = C.text, alignX = Enum.TextXAlignment.Left, z = 3 })
	name.label.AutomaticSize = Enum.AutomaticSize.X
	name.label.Size = UDim2.fromOffset(0, r.name + 4)
	name.label.LayoutOrder = 1
	name.set(node.name)

	local pips: { Frame } = {}
	if node.maxRank > 1 then
		local row = Core.frame(head, "Pips", 3)
		row.LayoutOrder = 2
		local gap = math.ceil(r.pip * 0.5)
		row.Size = UDim2.fromOffset(node.maxRank * (r.pip + gap) - gap, r.pip)
		local pipList = Instance.new("UIListLayout")
		pipList.FillDirection = Enum.FillDirection.Horizontal
		pipList.SortOrder = Enum.SortOrder.LayoutOrder
		pipList.Padding = UDim.new(0, gap)
		pipList.Parent = row
		for i = 1, node.maxRank do
			local pip = Core.frame(row, "Pip" .. i, 3)
			pip.Size = UDim2.fromOffset(r.pip, r.pip)
			pip.LayoutOrder = i
			pip.BackgroundColor3 = colour
			Core.corner(pip)
			Core.stroke(pip, colour, 1, 0.2)
			table.insert(pips, pip)
		end
	end

	local function tag(words: string, tagColour: Color3, order: number): Frame
		local t = Core.frame(head, words, 3)
		t.LayoutOrder = order
		t.AutomaticSize = Enum.AutomaticSize.X
		t.Size = UDim2.fromOffset(0, r.line + 4)
		Core.corner(t, UDim.new(0, 5))
		Core.stroke(t, tagColour, 1, 0.3)
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 5)
		pad.PaddingRight = UDim.new(0, 5)
		pad.Parent = t
		local label = Core.text(t, "Label", { font = F.bold, size = r.line - 2, colour = tagColour, z = 3 })
		label.label.AutomaticSize = Enum.AutomaticSize.X
		label.label.Size = UDim2.fromScale(0, 1)
		label.set(words)
		return t
	end
	local wornTag = if isStat then nil else tag("WORN", C.gold, 3)

	local function line(lineName: string, font: Font, lineColour: Color3): Core.Text
		local l = Core.text(card, lineName, { font = font, size = r.line, colour = lineColour, alignX = Enum.TextXAlignment.Left, z = 3 })
		l.label.TextTruncate = Enum.TextTruncate.AtEnd
		return l
	end
	local does = line("Does", F.body, C.toneLight)
	does.label.TextWrapped = not isStat
	does.label.TextYAlignment = Enum.TextYAlignment.Top
	local needs = line("Needs", F.semibold, C.warn)

	-- The lines, centred together in the card. A skill's words may wrap, and Roblox
	-- measures them after a frame (or once the font loads), so they're placed again then.
	local nameHeight, lineHeight = r.name + 4, r.line + 4
	local statLines = 1
	local function placeLines()
		-- TextBounds is in screen pixels, after the shell's UIScale: bring it back to layout pixels
		local screenHeight = does.label.AbsoluteSize.Y
		local measured = if screenHeight > 0 then does.label.TextBounds.Y * (2 * lineHeight / screenHeight) else 0
		local doesLines = if isStat then statLines
			elseif measured > 0 then math.clamp(math.round(measured / r.line), 1, 2)
			else 2
		local block = nameHeight + (doesLines + (if needs.label.Visible then 1 else 0)) * lineHeight
		local y0 = (height - block) / 2
		head.Position = UDim2.fromOffset(textX, y0)
		does.label.Position = UDim2.fromOffset(textX, y0 + nameHeight)
		needs.label.Position = UDim2.fromOffset(textX, y0 + nameHeight + doesLines * lineHeight)
	end
	if not isStat then
		does.label:GetPropertyChangedSignal("TextBounds"):Connect(placeLines)
	end

	local function render(state: TabData.State, now: number, worn: { [string]: boolean })
		local rank = state.ranks[id] or 0
		local owned = rank > 0
		local top = rank >= node.maxRank
		local canAdd = state.loaded and not top and state.problems[id] == nil
		local undoing = (state.undoUntil[id] or 0) > now
		local isWorn = worn[id] == true
		local blocked, gated = nil, false
		if state.loaded and not top then
			blocked, gated = missing(state, node)
		end
		local locked = gated and not owned

		-- the card: a coloured edge where a point can go now
		edge.Color = if canAdd then colour else C.tone
		edge.Transparency = if canAdd then 0.35 else 0.75
		disc.BackgroundTransparency = if owned then 0.08 else 1
		rim.Color = if locked then C.tone else colour
		rim.Transparency = if locked then 0.5 elseif owned then 0 else 0.25
		icon.ImageColor3 = if owned then C.glass elseif locked then C.tone else colour
		name.label.TextColor3 = if locked then C.toneLight else C.text
		for i, pip in pips do
			pip.BackgroundTransparency = if i <= rank then 0 else 1
		end
		if wornTag then
			wornTag.Visible = isWorn
		end

		if isStat then
			local label = Looks.label(node)
			does.label.RichText = not top
			if top then
				does.set(`{Looks.amount(node, rank)} {label}`)
			else
				local nextColour = hex(if canAdd then C.gold else C.toneLight)
				local after = `Next rank: {Looks.amount(node, rank + 1)}`
				does.label.Text = if owned
					then `{Looks.amount(node, rank)} {label}\n<font color="{nextColour}">{after}</font>`
					else `<font color="{nextColour}">{after} {label}</font>`
			end
		else
			does.label.RichText = false
			does.set(if owned and not isWorn then "Not worn, so it does nothing yet. Wear it to use it." else node.text)
		end
		needs.set(blocked or "")

		-- buttons
		maxed.label.Visible = isStat and top
		if plus then
			plus.root.Visible = not top
			setEnabled(plus, canAdd)
		end
		if learn and wearOn and wearOff then
			learn.root.Visible = not owned
			setEnabled(learn, canAdd)
			wearOn.root.Visible = owned and not isWorn
			wearOff.root.Visible = owned and isWorn
		end
		undo.root.Visible = undoing

		-- the lines, kept clear of the buttons
		local textWidth = (if undoing then undoX else mainX) - 10 - textX
		head.Size = UDim2.fromOffset(textWidth, nameHeight)
		does.label.Size = UDim2.fromOffset(textWidth, lineHeight * 2)
		needs.label.Size = UDim2.fromOffset(textWidth, lineHeight)
		needs.label.Visible = blocked ~= nil
		-- a learned stat says what it gives now, then its next rank
		statLines = if owned and not top then 2 else 1
		placeLines()
	end

	return { render = render }
end

-- A column with nothing to learn yet: its icon, a lock and what it waits for.
local function drawLater(root: GuiObject, look: Looks.TreeLook, r: Layouts.Rows, top: number)
	local holder = Core.frame(root, "Later", 2)
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Position = UDim2.new(0.5, 0, 0.5, top / 2)
	holder.Size = UDim2.new(1, -24, 0, r.icon * 3)
	local big = Core.icon(holder, look.icon, r.icon * 1.2, look.colour, 2)
	big.Position = UDim2.fromScale(0.5, 0.3)
	big.ImageTransparency = 0.55
	local lock = Core.icon(holder, "lock", r.icon * 0.45, C.toneLight, 3)
	lock.Position = UDim2.new(0.5, r.icon * 0.45, 0.3, r.icon * 0.45)
	local words = Core.text(holder, "Words", { font = F.body, size = r.line, colour = C.toneLight, z = 2 })
	words.label.Position = UDim2.fromScale(0, 0.66)
	words.label.Size = UDim2.fromScale(1, 0.34)
	words.label.TextWrapped = true
	words.set(look.later or "Nothing to learn here yet.")
end

-- The stat a skill branches off: its one need (SkillTrees.branch makes exactly one).
local function stemOf(id: string): string
	local stem = next(SkillTrees.nodes[id].needs or {})
	assert(stem and SkillTrees.nodes[stem].kind == "stat", `SkillsController.Column: {id} doesn't branch off a stat`)
	return stem
end

-- The rows in reading order: each stat, then the skills that branch off it.
local function rowsOf(treeId: string): { string }
	local order = SkillTrees.trees[treeId :: SkillTrees.TreeId].order
	local under: { [string]: { string } } = {}
	for _, id in order do
		if SkillTrees.nodes[id].kind ~= "stat" then
			local stem = stemOf(id)
			under[stem] = under[stem] or {}
			table.insert(under[stem], id)
		end
	end
	local rows = {}
	for _, id in order do
		if SkillTrees.nodes[id].kind == "stat" then
			table.insert(rows, id)
			for _, skill in under[id] or {} do
				table.insert(rows, skill)
			end
		end
	end
	return rows
end

function Column.new(parent: Instance, treeId: string, layout: Layouts.Layout, box: Layouts.Box, actions: Actions): Column
	local r = layout.rows
	local look = Looks.TREES[treeId]
	local colour = look.colour
	local plate = Core.plate(parent, treeId, { radius = if layout.phone then 14 else 16, glass = 0.3, glow = false, z = 1 })
	local root = plate.root
	Core.place(root, box.x, box.y, box.w, box.h)

	local ids = rowsOf(treeId)
	local resetSize = if #ids > 0 then r.reset else nil
	local respec: Respec.Respec? = nil
	if r.head > 0 then
		local badge = Core.icon(root, look.icon, r.title + 8, colour, 3)
		badge.Position = UDim2.fromOffset(r.pad + (r.title + 8) / 2, r.head / 2)
		local textX = r.pad + r.title + 18
		local textWidth = box.w - textX - r.pad - (if resetSize then resetSize.X + 8 else 0)
		local title = Core.text(root, "Title", { font = F.display, size = r.title, colour = colour, tracking = 0.12, caps = true, alignX = Enum.TextXAlignment.Left, z = 3 })
		Core.place(title.label, textX, r.head / 2 - r.title - 3, textWidth, r.title + 6)
		title.set(SkillTrees.trees[treeId :: SkillTrees.TreeId].name)
		local about = Core.text(root, "About", { font = F.body, size = r.about, colour = C.toneLight, alignX = Enum.TextXAlignment.Left, z = 3 })
		Core.place(about.label, textX, r.head / 2 + 5, textWidth, r.about + 4)
		about.set(look.about)
		if resetSize then
			local at = { x = box.w - r.pad - resetSize.X, y = (r.head - resetSize.Y) / 2, w = resetSize.X, h = resetSize.Y }
			respec = Respec.new(root, at, "column", actions.reset)
		end
	end

	if #ids == 0 then
		drawLater(root, look, r, r.head)
		return { root = root, render = function() end }
	end

	local scroller = Instance.new("ScrollingFrame")
	scroller.Name = "Rows"
	scroller.BackgroundTransparency = 1
	scroller.BorderSizePixel = 0
	scroller.ZIndex = 2
	scroller.Position = UDim2.fromOffset(r.pad, r.head + r.pad)
	scroller.Size = UDim2.fromOffset(box.w - 2 * r.pad, box.h - r.head - 2 * r.pad)
	scroller.ScrollingDirection = Enum.ScrollingDirection.Y
	scroller.ScrollBarThickness = if layout.phone then 3 else 4
	scroller.ScrollBarImageColor3 = C.tone
	scroller.Parent = root
	-- phones may scroll, so their rows leave room for the bar
	local width = box.w - 2 * r.pad - (if layout.phone then 6 else 0)

	local rows: { Row } = {}
	local centreY: { [string]: number } = {}
	local y = 0
	for _, id in ids do
		local height = rowHeight(r, id)
		centreY[id] = y + height / 2
		table.insert(rows, buildRow(scroller, id, r, width, y, colour, actions))
		y += height + r.gap
	end
	scroller.CanvasSize = UDim2.fromOffset(0, y - r.gap)

	-- the line joining the stats (it shows in the gaps between cards), and each skill's elbow
	local trunkX = EDGE + r.icon / 2
	local links: { { frame: Frame, lights: string } } = {}
	local function link(name: string, lights: string, x: number, y: number, w: number, h: number)
		local f = Core.frame(scroller, name, 1)
		f.Position = UDim2.fromOffset(x, y)
		f.Size = UDim2.fromOffset(w, h)
		f.BackgroundTransparency = 0
		table.insert(links, { frame = f, lights = lights })
	end
	local lastStat: string? = nil
	for _, id in ids do
		if SkillTrees.nodes[id].kind == "stat" then
			if lastStat then
				link("Trunk", id, trunkX - TRUNK / 2, centreY[lastStat], TRUNK, centreY[id] - centreY[lastStat])
			end
			lastStat = id
		else
			local stem = stemOf(id)
			link("Drop", id, trunkX - TRUNK / 2, centreY[stem], TRUNK, centreY[id] - centreY[stem])
			link("Arm", id, trunkX - TRUNK / 2, centreY[id] - TRUNK / 2, r.indent - trunkX + TRUNK, TRUNK)
		end
	end

	local function render(state: TabData.State, now: number)
		local worn: { [string]: boolean } = {}
		for _, slot in state.slots do
			if slot.open and slot.skill then
				worn[slot.skill] = true
			end
		end
		for _, row in rows do
			row.render(state, now, worn)
		end
		for _, l in links do
			local lit = (state.ranks[l.lights] or 0) > 0
			l.frame.BackgroundColor3 = if lit then colour else C.tone
			l.frame.BackgroundTransparency = if lit then LIT_LINK else DIM_LINK
		end
		if respec then
			local spent = 0
			for _, id in ids do
				spent += (state.ranks[id] or 0) * SkillTrees.nodes[id].cost
			end
			respec.render(treeId, if state.loaded then spent else 0, state.respec)
		end
	end

	return { root = root, render = render }
end

return Column
