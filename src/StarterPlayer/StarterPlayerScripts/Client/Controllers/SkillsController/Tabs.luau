--!strict
--[[
	Tabs: the Skills page's tree picker, one tab per skill tree: a bar under
	the points on PC, a rail down the left on phones. Each tab says what is
	spent in its tree, and marks one where a point can go now. A private part
	of SkillsController.

	  Tabs.new(parent, spec, choose) -> tabs
	  tabs.render(shownTree, spentByTree, readyByTree)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)
local Ui = require(script:FindFirstAncestor("Client").Ui)
local Layouts = require(script.Parent.Layout)
local Looks = require(script.Parent.Looks)

local Glass = Ui.Glass
local Core = Glass.Core
local C = Glass.C
local F = Glass.F

local READY_DOT = 8 -- phones: the mark on a tab where a point can go

export type Tabs = { render: (shown: string, spent: { [string]: number }, ready: { [string]: boolean }) -> () }

type Tab = { plate: Core.Plate, spent: Core.Text, ready: GuiObject }

local Tabs = {}

-- PC: icon, name and what is spent, with a "+ READY" badge on the right.
local function wideTab(plate: Core.Plate, treeId: string, w: number, h: number): Tab
	local button = plate.root
	local look = Looks.TREES[treeId]
	local icon = Core.icon(button, look.icon, 30, look.colour, 3)
	icon.AnchorPoint = Vector2.new(0, 0.5)
	icon.Position = UDim2.new(0, 20, 0.5, 0)
	local name = Core.text(button, "Name", { font = F.display, size = 19, colour = look.colour, tracking = 0.08, caps = true, alignX = Enum.TextXAlignment.Left, z = 3 })
	Core.place(name.label, 64, h / 2 - 22, w - 180, 24)
	name.set(SkillTrees.trees[treeId :: SkillTrees.TreeId].name)
	local spent = Core.text(button, "Spent", { font = F.semibold, size = 13, colour = C.toneLight, alignX = Enum.TextXAlignment.Left, z = 3 })
	Core.place(spent.label, 64, h / 2 + 3, w - 180, 18)
	local badge = Core.frame(button, "Ready", 3)
	badge.AnchorPoint = Vector2.new(1, 0.5)
	badge.Position = UDim2.new(1, -16, 0.5, 0)
	badge.Size = UDim2.fromOffset(84, 26)
	badge.BackgroundColor3 = C.gold
	badge.BackgroundTransparency = 0.85
	Core.corner(badge, UDim.new(0, 8))
	Core.stroke(badge, C.gold, 1, 0.2)
	local words = Core.text(badge, "Label", { font = F.bold, size = 12, colour = C.gold, tracking = 0.06, z = 4 })
	words.label.Size = UDim2.fromScale(1, 1)
	words.set("+ READY")
	return { plate = plate, spent = spent, ready = badge }
end

-- Phones: name and what is spent, with a gold dot in the corner.
local function railTab(plate: Core.Plate, treeId: string, w: number): Tab
	local button = plate.root
	local look = Looks.TREES[treeId]
	local name = Core.text(button, "Name", { font = F.display, size = 13, colour = look.colour, tracking = 0.08, caps = true, z = 3 })
	Core.place(name.label, 0, 5, w, 18)
	name.set(SkillTrees.trees[treeId :: SkillTrees.TreeId].name)
	local spent = Core.text(button, "Spent", { font = F.semibold, size = 10, colour = C.toneLight, z = 3 })
	Core.place(spent.label, 0, 24, w, 14)
	local dot = Core.frame(button, "Ready", 4)
	dot.AnchorPoint = Vector2.new(1, 0)
	dot.Position = UDim2.new(1, -5, 0, 5)
	dot.Size = UDim2.fromOffset(READY_DOT, READY_DOT)
	dot.BackgroundColor3 = C.gold
	dot.BackgroundTransparency = 0
	Core.corner(dot)
	return { plate = plate, spent = spent, ready = dot }
end

function Tabs.new(parent: Instance, spec: Layouts.Tabs, choose: (treeId: string) -> ()): Tabs
	local box = spec.box
	local count = #SkillTrees.TAB_TREES
	local tabs: { [string]: Tab } = {}
	for i, treeId in SkillTrees.TAB_TREES do
		local plate = Core.plate(parent, treeId .. "Tab", { radius = if spec.vertical then 10 else 14, glass = 0.35, glow = false, button = true, z = 2 })
		local button = plate.root :: TextButton
		if spec.vertical then
			Core.place(button, box.x, box.y + (i - 1) * (spec.tab + spec.gap), box.w, spec.tab)
			tabs[treeId] = railTab(plate, treeId, box.w)
		else
			local w = (box.w - (count - 1) * spec.gap) / count
			Core.place(button, box.x + (i - 1) * (w + spec.gap), box.y, w, box.h)
			tabs[treeId] = wideTab(plate, treeId, w, box.h)
		end
		Core.pressable(button, 1.02, 0.97)
		button.Activated:Connect(function()
			choose(treeId)
		end)
	end

	local function render(shown: string, spentByTree: { [string]: number }, readyByTree: { [string]: boolean })
		for treeId, tab in tabs do
			tab.plate.setLook(if treeId == shown then "selected" else "idle")
			local empty = #SkillTrees.trees[treeId :: SkillTrees.TreeId].order == 0
			tab.spent.set(if empty then "later" else `{spentByTree[treeId] or 0} spent`)
			tab.ready.Visible = readyByTree[treeId] == true
		end
	end

	return { render = render }
end

return Tabs
