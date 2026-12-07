--!strict
--[[
	Nodes: one skill on a station's tree, as on the Trade Screens Mock: lit
	when learned, a sun ring when it can be learned now, dark with a lock
	while its level or skill isn't met; the picked one has a focus ring.
	Its label names it with its rank or what it needs. Also the words for
	why a skill can't be learned. A private part of StationScreens.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)
local Draw = require(script.Parent.Draw)
local Glyphs = require(script.Parent.Glyphs)

local C, F = Draw.C, Draw.F

local Nodes = {}

Nodes.SIZE = 44
Nodes.LABEL_GAP = 6 -- between a node's edge and its label

export type State = "owned" | "can" | "open" | "locked"
export type Row = { skill: string, rank: number, problem: string? }

local BOLD = Font.new(F.body.Family, Enum.FontWeight.Bold)
local GATES = { ["level too low"] = true, ["needs a skill"] = true, ["branch points"] = true }

function Nodes.state(row: Row): State
	if row.rank > 0 then
		return "owned"
	elseif row.problem == nil then
		return "can"
	elseif GATES[row.problem] then
		return "locked"
	end
	return "open" -- only points are missing
end

local function needsNames(node: SkillTrees.Node): string
	local names = {}
	for id in node.needs or {} do
		table.insert(names, SkillTrees.nodes[id].name)
	end
	table.sort(names)
	return table.concat(names, " and ")
end

-- Why one more rank can't be learned, in the player's words (nil: it can).
function Nodes.reason(row: Row, tradeName: string): string?
	local node = SkillTrees.nodes[row.skill]
	local problem = row.problem
	if problem == nil then
		return nil
	elseif problem == "level too low" then
		return `Needs {tradeName} {node.level}`
	elseif problem == "needs a skill" then
		return `Needs {needsNames(node)} first`
	elseif problem == "not enough points" then
		return `No {string.lower(tradeName)} points to spend`
	elseif problem == "top rank" then
		return "Top rank"
	end
	return problem
end

-- The small line under a node's name: its rank, or what holds it back.
function Nodes.caption(row: Row, tradeName: string): string
	local node = SkillTrees.nodes[row.skill]
	if Nodes.state(row) == "locked" then
		return Nodes.reason(row, tradeName) :: string
	end
	return `{row.rank}/{node.maxRank}`
end

export type DrawOptions = {
	row: Row,
	at: Vector2, -- the node's centre in the tree area
	square: boolean,
	selected: boolean,
	glyph: (parent: GuiObject, size: number, colour: Color3, z: number) -> Frame,
	onTap: () -> (),
}

local function disc(parent: Instance, name: string, at: Vector2, size: number, square: boolean, colour: Color3, z: number): Frame
	local f = Draw.box(parent, name, at.X, at.Y, size, size, colour, z)
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	Draw.corner(f, if square then 3 else nil)
	return f
end

function Nodes.draw(parent: Instance, opts: DrawOptions, z: number): GuiObject
	local state = Nodes.state(opts.row)
	local size = Nodes.SIZE
	if opts.selected then
		disc(parent, "Focus", opts.at, size + 14, opts.square, C.ink, z)
		local ring = disc(parent, "FocusRing", opts.at, size + 6, opts.square, C.ink, z + 1)
		Draw.stroke(ring, C.sun, 3)
	elseif state == "can" then
		disc(parent, "Ready", opts.at, size + 6, opts.square, C.sun, z + 1)
	end
	local fill = if state == "owned" then C.sun elseif state == "locked" then Draw.LOCKED else C.paper
	local button = Instance.new("TextButton")
	button.Name = opts.row.skill
	button.Text = ""
	button.AutoButtonColor = false
	button.AnchorPoint = Vector2.new(0.5, 0.5)
	button.Position = UDim2.fromOffset(opts.at.X, opts.at.Y)
	button.Size = UDim2.fromOffset(size, size)
	button.BackgroundColor3 = fill
	button.BorderSizePixel = 0
	button.ZIndex = z + 2
	button.Parent = parent
	Draw.corner(button, if opts.square then 3 else nil)
	Draw.stroke(button, C.ink, 2)
	if state == "locked" then
		Glyphs.lock(button, 22, Draw.LOCKED_TEXT, z + 3)
	else
		opts.glyph(button, 22, C.ink, z + 3)
	end
	button.Activated:Connect(opts.onTap)
	return button
end

export type LabelStyle = "dark" | "paper"
export type LabelSide = "right" | "left" | "below"

-- The name over its caption, beside or below the node, kept inside `bounds`.
function Nodes.label(parent: Instance, row: Row, tradeName: string, at: Vector2, side: LabelSide, style: LabelStyle, bounds: Vector2, z: number)
	local node = SkillTrees.nodes[row.skill]
	local caption = Nodes.caption(row, tradeName)
	local ink = if style == "dark" then C.textOnInk else C.ink
	local label = Draw.tag(parent, "Label", `{node.name}\n<font size="11" weight="semibold">{caption}</font>`, BOLD, 12, ink, z)
	label.LineHeight = 1.05
	label.BackgroundColor3 = if style == "dark" then C.ink else C.paper
	label.BackgroundTransparency = if style == "dark" then 0.15 else 0.08
	Draw.corner(label, 2)
	if style == "paper" then
		Draw.stroke(label, C.ink, 1)
	end
	-- a rough width so a label near an edge stays inside the tree area
	local width = math.max(#node.name * 7, #caption * 6) + 10
	local reach = Nodes.SIZE / 2 + Nodes.LABEL_GAP
	local x, y = at.X, at.Y
	if side == "right" then
		label.AnchorPoint = Vector2.new(0, 0.5)
		x = math.min(x + reach, bounds.X - width - 2)
	elseif side == "left" then
		label.AnchorPoint = Vector2.new(1, 0.5)
		label.TextXAlignment = Enum.TextXAlignment.Right
		x = math.max(x - reach, width + 2)
	else
		label.AnchorPoint = Vector2.new(0.5, 0)
		x = math.clamp(x, width / 2 + 2, bounds.X - width / 2 - 2)
		y = math.min(y + reach - 4, bounds.Y - 34)
	end
	label.Position = UDim2.fromOffset(x, y)
end

return Nodes
