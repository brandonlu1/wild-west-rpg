--!strict
--[[
	BodyStats: what a player's level, gear and Body tree do to their character
	(skill tree design, 2026-12-06: the Body stats, +2 max health a level).

	The server's PlayerBody works the numbers out and writes them on the
	character; Shared/Movement (on the server and on the predicting device),
	the shooter's device and the HUD read them back, so both sides of the
	movement simulation use the same numbers.

	  BodyStats.compute(level, gearHealth, bonus) -> Stats
	      bonus(stat) is the summed effect of the Body ranks (Skills.statBonus)
	  BodyStats.write(character, stats)  the character attributes (server only)
	  BodyStats.runScale(character)      run speed multiplier
	  BodyStats.energyScale(character)   most energy multiplier
	  BodyStats.refillScale(character)   share of the usual time energy takes to come back
	  BodyStats.cooldownScale(character) share of the usual dash and roll cooldowns
	  BodyStats.spreadScale(character)   share of the usual shot spread
	Each reads 1 on a character without the attribute (no ranks yet). Max
	health and jump height are Humanoid properties, so the server sets those.
]]

local BodyStats = {}

export type Stats = {
	maxHealth: number,
	jumpScale: number,
	runScale: number,
	energyScale: number,
	refillScale: number,
	cooldownScale: number,
	spreadScale: number,
}

local BASE_HEALTH = 100 -- a level 1 character with no gear
local HEALTH_PER_LEVEL = 2 -- each level past the first
-- Refill and cooldown times never drop below this share, whatever a retune of the tree sums to.
local MIN_TIME_SCALE = 0.25

local ATTRIBUTE = {
	runScale = "BodyRun",
	energyScale = "BodyEnergy",
	refillScale = "BodyRefill",
	cooldownScale = "BodyCooldown",
	spreadScale = "BodySpread",
}

function BodyStats.compute(level: number, gearHealth: number, bonus: (stat: string) -> number): Stats
	assert(level >= 1 and level % 1 == 0, "BodyStats.compute: level must be a whole number from 1")
	return {
		maxHealth = BASE_HEALTH + gearHealth + HEALTH_PER_LEVEL * (level - 1) + bonus("maxHealth"),
		jumpScale = 1 + bonus("jumpHeight"),
		runScale = 1 + bonus("runSpeed"),
		energyScale = 1 + bonus("energyMax"),
		refillScale = math.max(MIN_TIME_SCALE, 1 - bonus("energyRecovery")),
		cooldownScale = math.max(MIN_TIME_SCALE, 1 + bonus("moveCooldown")),
		spreadScale = math.max(0, 1 + bonus("aimSway")),
	}
end

function BodyStats.write(character: Model, stats: Stats)
	for key, name in ATTRIBUTE do
		local value = (stats :: any)[key] :: number
		-- 1 changes nothing, so a character without ranks carries no attribute
		local stored = if value == 1 then nil else value
		if character:GetAttribute(name) ~= stored then
			character:SetAttribute(name, stored)
		end
	end
end

local function read(character: Model, name: string): number
	local value = character:GetAttribute(name)
	return if type(value) == "number" then value else 1
end

function BodyStats.runScale(character: Model): number
	return read(character, ATTRIBUTE.runScale)
end

function BodyStats.energyScale(character: Model): number
	return read(character, ATTRIBUTE.energyScale)
end

function BodyStats.refillScale(character: Model): number
	return read(character, ATTRIBUTE.refillScale)
end

function BodyStats.cooldownScale(character: Model): number
	return read(character, ATTRIBUTE.cooldownScale)
end

function BodyStats.spreadScale(character: Model): number
	return read(character, ATTRIBUTE.spreadScale)
end

return BodyStats
