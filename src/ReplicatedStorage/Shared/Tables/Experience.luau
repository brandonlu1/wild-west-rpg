--!strict
--[[
	Experience: the numbers behind XP and levels (design p4, "Experience and
	levels"). The rules that use them are Shared/Progression/Levels.

	One unit prices every reward: a kill, worth KILL_BASE + KILL_PER_LEVEL x
	the enemy's level. Level 1 takes FIRST_LEVEL_KILLS kills of your own
	level, each level after takes KILLS_PER_LEVEL more, so the whole curve is
	tuned here. At KILLS_PER_MINUTE that puts level 10 at about 2.2 hours,
	20 at 7.8 and the cap at 16.8.
]]

export type Tier = "grind" | "elite" | "miniboss" | "boss"

local Experience = {}

Experience.CAP = 30
Experience.KILLS_PER_MINUTE = 6 -- the design's pace of play, which the curve assumes
Experience.KILL_BASE = 10
Experience.KILL_PER_LEVEL = 3
Experience.FIRST_LEVEL_KILLS = 40
Experience.KILLS_PER_LEVEL = 12

-- The level gap: kills of enemies far below you pay less, then nothing.
Experience.FULL_GAP = 4 -- full XP up to this many levels below you
Experience.REDUCED_GAP = 7 -- REDUCED_SHARE from FULL_GAP + 1 up to this many below; nothing past it
Experience.REDUCED_SHARE = 0.25
-- Enemies further above you pay as if this many levels above, so one shot
-- at a high boss can't carry a new player up several levels.
Experience.OVER_GAP = 5

-- Each Renown level past the cap takes an hour of play.
Experience.RENOWN_KILLS = Experience.KILLS_PER_MINUTE * 60

-- Kills' worth of a creature by its NpcTypes `reward` tier, at its own level.
local creatures: { [Tier]: number } = {
	grind = 1,
	elite = 4, -- rarer named spawns with a drop table
	miniboss = 15, -- den leaders and camp bosses
	boss = 40, -- bosses and legend hunts; everyone in the fight gets it all
}

-- Kills' worth of everything else, at the player's own level (Server Experience.award).
-- The daily job's three-a-day and the dungeon's once-a-day are kept by those systems.
local sources: { [string]: number } = {
	storyQuest = 25,
	sideQuest = 15,
	bounty = 10,
	dailyJob = 20,
	setPiece = 30,
	dungeon = 60,
	worldEvent = 20,
	discovery = 5, -- the first visit to each place
	mining = 1, -- per ore vein broken or full pan
}

Experience.creatures = creatures
Experience.sources = sources

return Experience
