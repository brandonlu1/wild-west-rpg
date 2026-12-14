--!strict
--[[
	Looks: how the Skills page shows each column and node: the column's colour,
	icon and one line about it, and each node's icon from the glass atlas. A
	private part of SkillsController. Every node of the tab's trees must have an
	icon here: a missing one errors as the page loads, never draws a blank.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)
local Ui = require(script:FindFirstAncestor("Client").Ui)

local C = Ui.Glass.C

export type TreeLook = { colour: Color3, icon: string, about: string, later: string? }
export type Icon = { name: string, rotation: number }

local Looks = {}

Looks.TREES = {
	quick = { colour = C.focus, icon = "sprint", about = "Move and get away" },
	tough = { colour = C.heart, icon = "shield", about = "Stay on your feet" },
	sharp = { colour = C.gold, icon = "aim", about = "Shoot straighter" },
	-- a column with no nodes yet says what it waits for
	blade = { colour = C.tone, icon = "knife", about = "Fight up close", later = "Comes with melee combat." },
} :: { [string]: TreeLook }

local function icon(name: string, rotation: number?): Icon
	return { name = name, rotation = rotation or 0 }
end

Looks.ICONS = {
	Speed = icon("sprint"),
	Jump = icon("arrow"),
	Footwork = icon("dash"),
	DoubleJump = icon("sprint", -90), -- two chevrons pointing up
	DoubleRoll = icon("roll"),
	Toughness = icon("heart"),
	Stamina = icon("bolt"),
	Recovery = icon("rested"),
	Focus = icon("aim"),
	SteadyAim = icon("locate"),
} :: { [string]: Icon }

for _, treeId in SkillTrees.TAB_TREES do
	assert(Looks.TREES[treeId], `SkillsController.Looks: no look for the column '{treeId}'`)
	for _, id in SkillTrees.trees[treeId].order do
		local look = Looks.ICONS[id]
		assert(look, `SkillsController.Looks: no icon for the skill '{id}'`)
		assert(Ui.Glass.Core.hasIcon(look.name), `SkillsController.Looks: '{id}' uses '{look.name}', not in GlassArt.icons`)
	end
end

return Looks
