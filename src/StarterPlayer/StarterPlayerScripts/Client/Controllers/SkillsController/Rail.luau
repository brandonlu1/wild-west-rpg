--!strict
--[[
	Rail: the phone's column picker, one tab per skill tree, down the page's
	left side (a phone shows one column at a time). A private part of
	SkillsController.

	  Rail.new(parent, rail, choose) -> rail
	  rail.render(shownTree, spentByTree)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)
local Ui = require(script:FindFirstAncestor("Client").Ui)
local Looks = require(script.Parent.Looks)

local Glass = Ui.Glass
local Core = Glass.Core
local C = Glass.C
local F = Glass.F

export type Rail = { render: (shown: string, spent: { [string]: number }) -> () }

local Rail = {}

function Rail.new(parent: Instance, rail: { box: { x: number, y: number, w: number, h: number }, tab: number, gap: number }, choose: (treeId: string) -> ()): Rail
	local tabs: { [string]: { plate: Core.Plate, spent: Core.Text } } = {}
	for i, treeId in SkillTrees.TAB_TREES do
		local look = Looks.TREES[treeId]
		local plate = Core.plate(parent, treeId .. "Tab", { radius = 10, glass = 0.35, glow = false, button = true, z = 2 })
		local button = plate.root :: TextButton
		Core.place(button, rail.box.x, rail.box.y + (i - 1) * (rail.tab + rail.gap), rail.box.w, rail.tab)
		local name = Core.text(button, "Name", { font = F.display, size = 13, colour = look.colour, tracking = 0.08, caps = true, z = 3 })
		Core.place(name.label, 0, 5, rail.box.w, 18)
		name.set(SkillTrees.trees[treeId].name)
		local spent = Core.text(button, "Spent", { font = F.semibold, size = 10, colour = C.toneLight, z = 3 })
		Core.place(spent.label, 0, 24, rail.box.w, 14)
		Core.pressable(button, 1.03, 0.97)
		button.Activated:Connect(function()
			choose(treeId)
		end)
		tabs[treeId] = { plate = plate, spent = spent }
	end

	local function render(shown: string, spentByTree: { [string]: number })
		for treeId, tab in tabs do
			tab.plate.setLook(if treeId == shown then "selected" else "idle")
			local empty = #SkillTrees.trees[treeId :: SkillTrees.TreeId].order == 0
			local spent = spentByTree[treeId] or 0
			tab.spent.set(if empty then "later" else `{spent} {if spent == 1 then "pt" else "pts"}`)
		end
	end

	return { render = render }
end

return Rail
