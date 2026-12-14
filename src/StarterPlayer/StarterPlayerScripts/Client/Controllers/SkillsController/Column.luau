--!strict
--[[
	Column: one skill tree drawn as a column: its stats as a trunk you climb,
	its skills branching off, each node lit by how far it is learned. A
	private part of SkillsController.

	  Column.new(parent, treeId, layout, box, pick) -> column
	  column.root          the column's frame (phones show one at a time)
	  column.render(state, picked)   every node's look from the tab's State

	Upright columns (PC) climb from the bottom; phones lay them on their side
	and climb to the right. A column with no nodes says what it waits for.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SkillRules = require(ReplicatedStorage.Shared.Progression.SkillRules)
local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)
local Ui = require(script:FindFirstAncestor("Client").Ui)
local Layouts = require(script.Parent.Layout)
local Looks = require(script.Parent.Looks)
local Shape = require(script.Parent.Shape)
local TabData = require(script.Parent.TabData)

local Glass = Ui.Glass
local Core = Glass.Core
local C = Glass.C
local F = Glass.F

local LINK = 3 -- a link's thickness
local LINK_GLOW = 9
local SKILL_RADIUS = 0.26 -- a skill's corner, of its side: skills are rounded squares, stats circles
local RING_GAP = 7 -- the picked ring's distance outside the node
local BADGE = 0.36 -- the "+" and lock badges, of the node's side
local TAG_GAP = 3 -- the name tag's distance under the node
local TAG_PAD = 6
local TAG_RADIUS = 6
local TAG_GLASS = 0.12 -- the tag's glass is near solid so links behind it don't show
local TRUNK_DASHES = 5 -- the trunk running on past the top stat: room to grow
local DIM = 0.6 -- a locked node's rim

export type Column = {
	root: Frame,
	render: (state: TabData.State, picked: string?) -> (),
}

type Look = "owned" | "open" | "short" | "locked"

type NodeView = {
	render: (look: Look, rank: number, canAdd: boolean, picked: boolean, worn: boolean) -> (),
}

local Column = {}

local function line(parent: Instance, name: string, a: Vector2, b: Vector2, thickness: number, z: number): Frame
	local f = Core.frame(parent, name, z)
	f.BackgroundTransparency = 0
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	local d = b - a
	f.Position = UDim2.fromOffset((a.X + b.X) / 2, (a.Y + b.Y) / 2)
	f.Size = UDim2.fromOffset(d.Magnitude, thickness)
	f.Rotation = math.deg(math.atan2(d.Y, d.X))
	Core.corner(f)
	return f
end

local function lookOf(state: TabData.State, id: string): (Look, number, boolean)
	local rank = state.ranks[id] or 0
	local problem = state.problems[id]
	local canAdd = state.loaded and problem == nil
	if rank > 0 then
		return "owned", rank, canAdd
	elseif not state.loaded or (problem and SkillRules.GATE_PROBLEMS[problem]) then
		return "locked", rank, false
	elseif problem then
		return "short", rank, false
	end
	return "open", rank, true
end

local function buildNode(parent: Instance, id: string, centre: Vector2, layout: Layouts.Trees, colour: Color3, pick: (string) -> ()): NodeView
	local node = SkillTrees.nodes[id]
	local isStat = node.kind == "stat"
	local side = if isStat then layout.stat else layout.skill
	local radius = if isStat then UDim.new(0.5, 0) else UDim.new(SKILL_RADIUS, 0)
	local hit = math.max(side, layout.hit)

	local button = Instance.new("TextButton")
	button.Name = id
	button.Text = ""
	button.AutoButtonColor = false
	button.BackgroundTransparency = 1
	button.AnchorPoint = Vector2.new(0.5, 0.5)
	button.Position = UDim2.fromOffset(centre.X, centre.Y)
	button.Size = UDim2.fromOffset(hit, hit)
	button.ZIndex = 3
	button.Parent = parent
	button.Activated:Connect(function()
		pick(id)
	end)
	Core.pressable(button, 1.06, 0.95)

	local glow = Core.atlasImage(button, "Glow", Core.Art.roundGlow, 3)
	glow.AnchorPoint = Vector2.new(0.5, 0.5)
	glow.Position = UDim2.fromScale(0.5, 0.5)
	local reach = side * Core.Art.roundGlow.w / Core.Art.roundGlowDisc -- the art's disc matches the node
	glow.Size = UDim2.fromOffset(reach, reach)
	glow.ImageColor3 = colour

	local ring = Core.frame(button, "Picked", 3)
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.Size = UDim2.fromOffset(side + 2 * RING_GAP, side + 2 * RING_GAP)
	Core.corner(ring, if isStat then radius else UDim.new(0, side * SKILL_RADIUS + RING_GAP))
	Core.stroke(ring, C.white, 1.5, 0.1)

	local disc = Core.frame(button, "Disc", 4)
	disc.AnchorPoint = Vector2.new(0.5, 0.5)
	disc.Position = UDim2.fromScale(0.5, 0.5)
	disc.Size = UDim2.fromOffset(side, side)
	disc.BackgroundTransparency = 0.2
	disc.BackgroundColor3 = C.glass
	Core.corner(disc, radius)
	local rim = Core.stroke(disc, colour, if isStat then 2 else 2.5, 0)
	local fill = Core.fill(disc, "Fill", 4)
	fill.BackgroundColor3 = colour
	Core.corner(fill, radius)

	local iconLook = Looks.ICONS[id]
	local icon = Core.icon(disc, iconLook.name, side * 0.5, C.text, 5)
	icon.Rotation = iconLook.rotation

	local function badge(name: string, iconName: string, at: Vector2): (Frame, ImageLabel)
		local size = math.max(12, side * BADGE)
		local b = Core.frame(button, name, 6)
		b.AnchorPoint = Vector2.new(0.5, 0.5)
		b.Position = UDim2.new(0.5, at.X * side / 2, 0.5, at.Y * side / 2)
		b.Size = UDim2.fromOffset(size, size)
		b.BackgroundTransparency = 0
		Core.corner(b)
		local i = Core.icon(b, iconName, size * 0.62, C.glass, 7)
		return b, i
	end
	local plus = badge("Plus", "plus", Vector2.new(0.74, -0.74))
	plus.BackgroundColor3 = colour
	local lock, lockIcon = badge("Lock", "lock", Vector2.new(0.74, 0.74))
	lock.BackgroundColor3 = C.glass
	Core.stroke(lock, C.tone, 1, 0.3)
	lockIcon.ImageColor3 = C.toneLight
	-- worn: a small cream dot on the far side from the "+"
	local worn = Core.frame(button, "Worn", 6)
	worn.AnchorPoint = Vector2.new(0.5, 0.5)
	worn.Position = UDim2.new(0.5, -0.74 * side / 2, 0.5, -0.74 * side / 2)
	worn.Size = UDim2.fromOffset(math.max(8, side * 0.16), math.max(8, side * 0.16))
	worn.BackgroundTransparency = 0
	worn.BackgroundColor3 = C.cream
	Core.corner(worn)
	Core.stroke(worn, C.glass, 2, 0)

	-- the name and rank pips on a dark tag under the node, so the trunk runs behind them
	local tag = Core.frame(parent, id .. "Tag", 3)
	tag.AnchorPoint = Vector2.new(0.5, 0)
	tag.Position = UDim2.fromOffset(centre.X, centre.Y + side / 2 + TAG_GAP)
	tag.AutomaticSize = Enum.AutomaticSize.XY
	tag.BackgroundColor3 = C.glass
	tag.BackgroundTransparency = TAG_GLASS
	Core.corner(tag, UDim.new(0, TAG_RADIUS))
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, TAG_PAD)
	pad.PaddingRight = UDim.new(0, TAG_PAD)
	pad.PaddingTop = UDim.new(0, 1)
	pad.PaddingBottom = UDim.new(0, if node.maxRank > 1 then 4 else 2)
	pad.Parent = tag
	local stack = Instance.new("UIListLayout")
	stack.HorizontalAlignment = Enum.HorizontalAlignment.Center
	stack.SortOrder = Enum.SortOrder.LayoutOrder
	stack.Padding = UDim.new(0, 1)
	stack.Parent = tag

	local label = Core.text(tag, "Name", { font = F.semibold, size = layout.label, colour = C.text, z = 3 })
	label.label.AutomaticSize = Enum.AutomaticSize.X
	label.label.Size = UDim2.fromOffset(0, layout.label + 3)
	label.label.LayoutOrder = 1
	label.set(node.name)

	local pips: { Frame } = {}
	if node.maxRank > 1 then
		local row = Core.frame(tag, "Pips", 3)
		row.LayoutOrder = 2
		local gap = math.ceil(layout.pip * 0.6)
		row.Size = UDim2.fromOffset(node.maxRank * (layout.pip + gap) - gap, layout.pip)
		local list = Instance.new("UIListLayout")
		list.FillDirection = Enum.FillDirection.Horizontal
		list.HorizontalAlignment = Enum.HorizontalAlignment.Center
		list.SortOrder = Enum.SortOrder.LayoutOrder
		list.Padding = UDim.new(0, gap)
		list.Parent = row
		for i = 1, node.maxRank do
			local pip = Core.frame(row, "Pip" .. i, 3)
			pip.Size = UDim2.fromOffset(layout.pip, layout.pip)
			pip.LayoutOrder = i
			Core.corner(pip)
			Core.stroke(pip, colour, 1, 0.2)
			pip.BackgroundColor3 = colour
			table.insert(pips, pip)
		end
	end

	local function render(look: Look, rank: number, canAdd: boolean, picked: boolean, isWorn: boolean)
		local lit = look == "owned"
		glow.Visible = lit or look == "open"
		glow.ImageTransparency = if lit then 0.45 else 0.8
		rim.Color = if look == "locked" then C.tone else colour
		rim.Transparency = if look == "locked" then DIM elseif look == "short" then 0.5 else 0
		fill.BackgroundTransparency = if lit then 0.08 elseif look == "open" then 0.84 else 1
		icon.ImageColor3 = if lit then C.glass elseif look == "open" then colour elseif look == "short" then C.toneLight else C.tone
		icon.ImageTransparency = if look == "locked" then 0.35 else 0
		label.label.TextColor3 = if look == "owned" or look == "open" then C.text elseif look == "short" then C.toneLight else C.tone
		plus.Visible = canAdd
		lock.Visible = look == "locked"
		worn.Visible = isWorn
		ring.Visible = picked
		for i, pip in pips do
			pip.BackgroundTransparency = if i <= rank then 0 else 1
		end
	end

	return { render = render }
end

-- A column with nothing to learn yet: its icon, a lock and what it waits for.
local function drawLater(root: Frame, look: Looks.TreeLook, layout: Layouts.Trees, h: number)
	local holder = Core.frame(root, "Later", 2)
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Position = UDim2.new(0.5, 0, 0, layout.head + (h - layout.head) / 2)
	holder.Size = UDim2.new(1, -24, 0, layout.stat * 2.6)
	local big = Core.icon(holder, look.icon, layout.stat * 1.15, look.colour, 2)
	big.Position = UDim2.fromScale(0.5, 0.32)
	big.ImageTransparency = 0.55
	local lock = Core.icon(holder, "lock", layout.stat * 0.42, C.toneLight, 3)
	lock.Position = UDim2.new(0.5, layout.stat * 0.42, 0.32, layout.stat * 0.42)
	local words = Core.text(holder, "Words", { font = F.body, size = layout.label + 1, colour = C.toneLight, z = 2 })
	words.label.Position = UDim2.fromScale(0, 0.7)
	words.label.Size = UDim2.fromScale(1, 0.3)
	words.label.TextWrapped = true
	words.set(look.later or "Nothing to learn here yet.")
end

function Column.new(parent: Instance, treeId: string, layout: Layouts.Trees, box: Layouts.Box, pick: (string) -> ()): Column
	local look = Looks.TREES[treeId]
	local colour = look.colour
	local plate = Core.plate(parent, treeId, { radius = if layout.upright then 16 else 14, glass = 0.3, glow = false, z = 1 })
	local root = plate.root :: Frame
	Core.place(root, box.x, box.y, box.w, box.h)
	local w, h = box.w, box.h

	if layout.head > 0 then
		local title = Core.text(root, "Title", { font = F.display, size = layout.title, colour = colour, tracking = 0.12, caps = true, z = 3 })
		Core.place(title.label, 0, 16, w, layout.title + 8)
		title.set(SkillTrees.trees[treeId :: SkillTrees.TreeId].name)
		local about = Core.text(root, "About", { font = F.body, size = layout.about, colour = C.toneLight, z = 3 })
		Core.place(about.label, 0, 16 + layout.title + 10, w, layout.about + 4)
		about.set(look.about)
	end

	local shape = Shape.of(treeId)
	if shape.steps == 0 then
		drawLater(root, look, layout, h)
		return {
			root = root,
			render = function() end,
		}
	end

	-- step 1 sits `first` from the climb's start (the bottom, or the left on phones)
	local function at(step: number, lane: number): Vector2
		local along = layout.first + (step - 1) * layout.step + (if lane ~= 0 then layout.lift else 0)
		local across = lane * layout.lane
		if layout.upright then
			return Vector2.new(w / 2 + across, h - along)
		end
		return Vector2.new(along, h / 2 + across)
	end
	local function sideOf(id: string): number
		return if SkillTrees.nodes[id].kind == "stat" then layout.stat else layout.skill
	end
	local centres: { [string]: Vector2 } = {}
	for id, spot in shape.spots do
		centres[id] = at(spot.step, spot.lane)
	end

	-- the trunk's root below the first stat, and dashes past the top one: room to grow
	local trunkLines: { Frame } = {}
	local climb = if layout.upright then Vector2.new(0, -1) else Vector2.new(1, 0)
	local first = at(1, 0)
	local start = if layout.upright then Vector2.new(first.X, h) else Vector2.new(0, first.Y)
	local rootLine = line(root, "Root", start, first - climb * (layout.stat / 2 + 4), LINK, 2)
	table.insert(trunkLines, rootLine)
	local top = at(shape.steps, 0) + climb * (layout.stat / 2 + 6)
	local room = if layout.upright then top.Y - layout.head - 12 else w - top.X - 10
	local dash = room / (TRUNK_DASHES * 2 - 1)
	for i = 0, TRUNK_DASHES - 1 do
		local a = top + climb * (i * 2 * dash)
		local d = line(root, "Dash" .. i, a, a + climb * dash, 2, 2)
		d.BackgroundColor3 = C.tone
		d.BackgroundTransparency = 0.55 + 0.4 * i / TRUNK_DASHES
	end

	-- links run edge to edge, so the glass discs don't show them through
	local links: { { from: string, to: string, core: Frame, glow: Frame } } = {}
	for _, pair in shape.links do
		local a, b = centres[pair[1]], centres[pair[2]]
		local dir = (b - a).Unit
		local from, to = a + dir * (sideOf(pair[1]) / 2 + 3), b - dir * (sideOf(pair[2]) / 2 + 3)
		local glow = line(root, "LinkGlow", from, to, LINK_GLOW, 2)
		glow.BackgroundColor3 = colour
		local core = line(root, "Link", from, to, LINK, 2)
		table.insert(links, { from = pair[1], to = pair[2], core = core, glow = glow })
	end

	local views: { [string]: NodeView } = {}
	for id, centre in centres do
		views[id] = buildNode(root, id, centre, layout, colour, pick)
	end

	local function render(state: TabData.State, picked: string?)
		local worn: { [string]: boolean } = {}
		for _, slot in state.slots do
			if slot.open and slot.skill then
				worn[slot.skill] = true
			end
		end
		for id, view in views do
			local nodeLook, rank, canAdd = lookOf(state, id)
			view.render(nodeLook, rank, canAdd, picked == id, worn[id] == true)
		end
		local any = false
		for _, link in links do
			local lit = (state.ranks[link.from] or 0) > 0 and (state.ranks[link.to] or 0) > 0
			link.core.BackgroundColor3 = if lit then colour else C.tone
			link.core.BackgroundTransparency = if lit then 0.05 else 0.6
			link.glow.BackgroundTransparency = if lit then 0.82 else 1
		end
		for _, id in SkillTrees.trees[treeId :: SkillTrees.TreeId].order do
			any = any or (state.ranks[id] or 0) > 0
		end
		for _, trunk in trunkLines do
			trunk.BackgroundColor3 = if any then colour else C.tone
			trunk.BackgroundTransparency = if any then 0.15 else 0.6
		end
	end

	return { root = root, render = render }
end

return Column
