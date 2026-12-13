--!strict
--[[
	MiningSkills: what the Mining tree's Hard Rock, Sure Swing and Rich Seams do
	to a swing (the approved skill tree page, 2026-12-06; their numbers are in
	Tables.SkillTrees). Shared by the server's Mining (which decides the ore)
	and the device's MiningController (which draws the timing bar and the pips).

	  MiningSkills.GOOD_HITS                 good swings to break a vein, before Hard Rock
	  MiningSkills.goodHits(ore, hardRock)   good swings this player needs on this ore
	                                         (Hard Rock's first rank covers copper and
	                                         silver, its second every vein)
	  MiningSkills.window(swingWindow)       the gold window's share of the bar (Sure Swing)
	  MiningSkills.extraOre(chance, draw)    true when Rich Seams adds one ore (draw in [0, 1))
	  MiningSkills.HARD_ROCK_STAT, SURE_SWING_STAT, RICH_SEAMS_STAT   their Skills stats

	The swinger's bonuses travel to their device as Player attributes:
	  MiningSkills.write(player, statBonus)  server only; statBonus(stat) is Skills.statBonus
	  MiningSkills.bonus(player, attribute)  0 when unset
	  MiningSkills.ATTRIBUTES                WINDOW_ATTRIBUTE and FEWER_ATTRIBUTE
]]

local RunService = game:GetService("RunService")

local MiningSkills = {}

MiningSkills.GOOD_HITS = 3
MiningSkills.BASE_WINDOW = 0.2 -- the gold window's share of the bar without Sure Swing
MiningSkills.HARD_ROCK_STAT = "fewerSwings"
MiningSkills.SURE_SWING_STAT = "swingWindow"
MiningSkills.RICH_SEAMS_STAT = "extraOreChance"
MiningSkills.WINDOW_ATTRIBUTE = "MiningWindowBonus"
MiningSkills.FEWER_ATTRIBUTE = "MiningFewerSwings"
MiningSkills.ATTRIBUTES = table.freeze({ MiningSkills.WINDOW_ATTRIBUTE, MiningSkills.FEWER_ATTRIBUTE })

local STAT_OF = table.freeze({ -- which Skills stat each attribute carries
	[MiningSkills.WINDOW_ATTRIBUTE] = MiningSkills.SURE_SWING_STAT,
	[MiningSkills.FEWER_ATTRIBUTE] = MiningSkills.HARD_ROCK_STAT,
})
local MAX_WINDOW = 0.5 -- the window never covers more than half the bar, whatever a retune sums to
local HARD_ROCK_NEEDS = { CopperOre = 1, SilverOre = 1 } -- the Hard Rock bonus that covers each ore
local HARD_ROCK_EVERY_VEIN = 2 -- the bonus that covers any other ore
local HARD_ROCK_SAVES = 1 -- good swings a covered vein needs fewer

function MiningSkills.goodHits(ore: string, hardRock: number): number
	local covered = hardRock >= (HARD_ROCK_NEEDS[ore] or HARD_ROCK_EVERY_VEIN)
	return if covered then MiningSkills.GOOD_HITS - HARD_ROCK_SAVES else MiningSkills.GOOD_HITS
end

function MiningSkills.window(swingWindow: number): number
	return math.clamp(MiningSkills.BASE_WINDOW * (1 + swingWindow), 0, MAX_WINDOW)
end

function MiningSkills.extraOre(chance: number, draw: number): boolean
	return draw < chance
end

function MiningSkills.bonus(player: Player, attribute: string): number
	local value = player:GetAttribute(attribute)
	return if typeof(value) == "number" then value else 0
end

function MiningSkills.write(player: Player, statBonus: (stat: string) -> number)
	-- a device's own write never replicates, so its bar would part from the server
	assert(RunService:IsServer(), "MiningSkills.write: server only")
	for attribute, stat in STAT_OF do
		local value = statBonus(stat)
		local stored = if value ~= 0 then value else nil -- 0 changes nothing
		if player:GetAttribute(attribute) ~= stored then
			player:SetAttribute(attribute, stored)
		end
	end
end

return MiningSkills
