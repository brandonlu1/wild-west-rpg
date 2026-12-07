--!strict
--[[
	MiningSkills: what the Mining tree's ranks do to a swing (the approved skill
	tree page, 2026-12-06; numbers in Tables.SkillTrees). Pure, shared by the
	server's Mining (which decides the ore) and the device's MiningController
	(which draws the timing bar and the pips).

	  MiningSkills.GOOD_HITS                  good swings to break a vein, before Hard Rock
	  MiningSkills.goodHits(ore, fewer)       good swings this player needs on this ore
	                                          (Hard Rock: fewer = its bonus, 1 a rank);
	                                          never under 1
	  MiningSkills.window(base, bonus)        the gold window's share of the bar
	                                          (Sure Swing: bonus = 0.15 a rank)
	  MiningSkills.extraOre(chance, draw)     true when Rich Seams adds one ore
	                                          (chance = 0.2 a rank; draw in [0, 1))

	Hard Rock's first rank covers copper and silver, its second every vein.
	The server sets the swinger's bonuses as Player attributes (WINDOW_ATTRIBUTE,
	FEWER_ATTRIBUTE) so the device draws the same bar and pips.
]]

local MiningSkills = {}

MiningSkills.GOOD_HITS = 3
MiningSkills.WINDOW_ATTRIBUTE = "MiningWindowBonus"
MiningSkills.FEWER_ATTRIBUTE = "MiningFewerSwings"

local MIN_GOOD_HITS = 1
local MAX_WINDOW = 0.5 -- the window never covers more than half the bar, whatever a retune sums to
local HARD_ROCK_FIRST = { CopperOre = true, SilverOre = true } -- the ores its first rank covers
local HARD_ROCK_FIRST_RANK = 1 -- the bonus at which those ores are covered
local HARD_ROCK_EVERY_VEIN = 2 -- the bonus at which every vein is covered
local HARD_ROCK_SAVES = 1 -- good swings a covered vein needs fewer

function MiningSkills.goodHits(ore: string, fewer: number): number
	local covered = fewer >= HARD_ROCK_EVERY_VEIN or (fewer >= HARD_ROCK_FIRST_RANK and HARD_ROCK_FIRST[ore] == true)
	local hits = if covered then MiningSkills.GOOD_HITS - HARD_ROCK_SAVES else MiningSkills.GOOD_HITS
	return math.max(MIN_GOOD_HITS, hits)
end

function MiningSkills.window(base: number, bonus: number): number
	return math.clamp(base * (1 + bonus), 0, MAX_WINDOW)
end

function MiningSkills.extraOre(chance: number, draw: number): boolean
	return draw < chance
end

return MiningSkills
