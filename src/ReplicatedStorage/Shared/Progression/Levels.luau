--!strict
--[[
	Levels: the XP rules of design p4 as plain functions, shared by the
	server (Server Experience) and the tests. The numbers are Tables/Experience.

	A player's progress is { level, xp, renown }: xp counts up into the
	current level, or, at the cap, into the next Renown level.

	  Levels.fresh()                                 a new player's progress
	  Levels.killWorth(level)                        XP for one kill of that level
	  Levels.toNext(level)                           XP from this level to the next (a Renown level at the cap)
	  Levels.gapShare(playerLevel, enemyLevel)       1, REDUCED_SHARE or 0
	  Levels.forCreature(playerLevel, enemyLevel, tier)  XP one player gets for a creature kill
	                                                 (priced at most OVER_GAP levels above the player)
	  Levels.forSource(playerLevel, source)          XP for a quest, event, discovery or mining
	  Levels.add(progress, amount)                   new progress, levels gained, Renown levels gained
	  Levels.repair(raw)                             valid progress from whatever a save holds
	  Levels.hud(progress)                           the data for the HUD bit "Level"
]]

local Experience = require(script.Parent.Parent.Tables.Experience)

export type Progress = { level: number, xp: number, renown: number }

local CAP = Experience.CAP
local MAX_WHOLE = 2 ^ 53 -- the largest whole number a save's doubles hold exactly

local Levels = {}

function Levels.fresh(): Progress
	return { level = 1, xp = 0, renown = 0 }
end

function Levels.killWorth(level: number): number
	return Experience.KILL_BASE + Experience.KILL_PER_LEVEL * level
end

-- Kills of your own level that this level takes (a Renown level at the cap).
local function killsAt(level: number): number
	if level >= CAP then
		return Experience.RENOWN_KILLS
	end
	return Experience.FIRST_LEVEL_KILLS + Experience.KILLS_PER_LEVEL * (level - 1)
end

function Levels.toNext(level: number): number
	return killsAt(level) * Levels.killWorth(math.min(level, CAP))
end

function Levels.gapShare(playerLevel: number, enemyLevel: number): number
	local below = playerLevel - enemyLevel
	if below <= Experience.FULL_GAP then
		return 1
	elseif below <= Experience.REDUCED_GAP then
		return Experience.REDUCED_SHARE
	end
	return 0
end

function Levels.forCreature(playerLevel: number, enemyLevel: number, tier: Experience.Tier): number
	local kills = Experience.creatures[tier]
	assert(kills ~= nil, `Levels.forCreature: no tier '{tier}' in Tables/Experience`)
	local priced = math.min(enemyLevel, playerLevel + Experience.OVER_GAP)
	return math.round(kills * Levels.killWorth(priced) * Levels.gapShare(playerLevel, enemyLevel))
end

function Levels.forSource(playerLevel: number, source: string): number
	local kills = Experience.sources[source]
	assert(kills ~= nil, `Levels.forSource: no source '{source}' in Tables/Experience`)
	return kills * Levels.killWorth(playerLevel)
end

function Levels.add(progress: Progress, amount: number): (Progress, number, number)
	assert(amount >= 0 and amount % 1 == 0, `Levels.add: {amount} isn't a whole number of XP`)
	local level, xp, renown = progress.level, progress.xp + amount, progress.renown
	while level < CAP and xp >= Levels.toNext(level) do
		xp -= Levels.toNext(level)
		level += 1
	end
	if level >= CAP then
		-- Division, not a loop: a big grant at the cap is one step.
		local cost = Levels.toNext(CAP)
		renown += xp // cost
		xp %= cost
	end
	return { level = level, xp = xp, renown = renown }, level - progress.level, renown - progress.renown
end

-- A whole number in [low, high]; anything else (wrong type, NaN) is low.
local function whole(value: any, low: number, high: number): number
	if type(value) ~= "number" or value ~= value then
		return low
	end
	return math.clamp(math.floor(value), low, high)
end

-- Clamps a saved progress into range and rolls any XP past the level (a
-- retuned curve, a hand-edited save) into the levels it pays for.
function Levels.repair(raw: any): Progress
	if type(raw) ~= "table" then
		return Levels.fresh()
	end
	local progress = {
		level = whole(raw.level, 1, CAP),
		xp = whole(raw.xp, 0, MAX_WHOLE),
		renown = whole(raw.renown, 0, MAX_WHOLE),
	}
	return (Levels.add(progress, 0))
end

function Levels.hud(progress: Progress): { level: number, xp: number, xpMax: number, renown: number }
	return {
		level = progress.level,
		xp = progress.xp,
		xpMax = Levels.toNext(progress.level),
		renown = progress.renown,
	}
end

return Levels
