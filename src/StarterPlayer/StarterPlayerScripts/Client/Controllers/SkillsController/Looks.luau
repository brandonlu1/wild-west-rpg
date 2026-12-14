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
	Roll = icon("roll"),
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

-- How a stat's effect reads on its row: "+6% run speed", "-16% spread"; flat ones have no %.
type Effect = { label: string, flat: boolean? }
Looks.EFFECTS = {
	runSpeed = { label = "run speed" },
	jumpHeight = { label = "jump height" },
	moveCooldown = { label = "dash and roll cooldown" },
	maxHealth = { label = "max health", flat = true },
	energyMax = { label = "energy" },
	energyRecovery = { label = "energy refill wait" },
	aimSway = { label = "spread" },
} :: { [string]: Effect }

-- A stat's effect at `rank` as a signed number: "+6%", "-16%", "+20".
function Looks.amount(node: SkillTrees.Node, rank: number): string
	local effect = assert(node.effect, `SkillsController.Looks: {node.id} has no effect`)
	local look = Looks.EFFECTS[effect.stat]
	local total = effect.perRank * rank
	local number = if look.flat then math.round(math.abs(total)) else math.round(math.abs(total) * 100)
	-- energyRecovery's perRank is how much sooner, so it shortens the wait
	local shortens = effect.stat == "energyRecovery"
	local sign = if total == 0 then "+" elseif (total < 0) ~= shortens then "-" else "+"
	return `{sign}{number}{if look.flat then "" else "%"}`
end

function Looks.label(node: SkillTrees.Node): string
	local effect = assert(node.effect, `SkillsController.Looks: {node.id} has no effect`)
	return Looks.EFFECTS[effect.stat].label
end

for _, treeId in SkillTrees.TAB_TREES do
	assert(Looks.TREES[treeId], `SkillsController.Looks: no look for the column '{treeId}'`)
	for _, id in SkillTrees.trees[treeId].order do
		local look = Looks.ICONS[id]
		assert(look, `SkillsController.Looks: no icon for the skill '{id}'`)
		assert(Ui.Glass.Core.hasIcon(look.name), `SkillsController.Looks: '{id}' uses '{look.name}', not in GlassArt.icons`)
		local node = SkillTrees.nodes[id]
		if node.kind == "stat" then
			assert(node.effect and Looks.EFFECTS[node.effect.stat], `SkillsController.Looks: no wording for {id}'s effect`)
		end
	end
end

return Looks
