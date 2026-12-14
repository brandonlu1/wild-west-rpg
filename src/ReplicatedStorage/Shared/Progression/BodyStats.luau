--!strict
--[[
	BodyStats: what a player's level, gear and Body stats (the Skills tab's stats) do to their character
	(skill tree design, 2026-12-06: the Body stats, +2 max health a level).

	  BodyStats.compute(level, gearHealth, bonus) -> Stats
	      bonus(stat) is the summed effect of the Body ranks (Skills.statBonus)
	  BodyStats.write(character, stats)
	      the movement and aim scales, as Shared/Movement/CharacterScales
	      attributes (server only)

	Max health and jump height are Humanoid properties: Progression/PlayerBody
	sets those from the same Stats.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CharacterScales = require(ReplicatedStorage.Shared.Movement.CharacterScales)

local BodyStats = {}

export type Stats = {
	maxHealth: number,
	jumpScale: number,
	scales: { [CharacterScales.Scale]: number },
}

local BASE_HEALTH = 100 -- a level 1 character with no gear
local HEALTH_PER_LEVEL = 2 -- each level past the first
-- Refill and cooldown times never drop below this share, whatever a retune of the tree sums to.
local MIN_TIME_SCALE = 0.25

function BodyStats.compute(level: number, gearHealth: number, bonus: (stat: string) -> number): Stats
	assert(level >= 1 and level % 1 == 0, "BodyStats.compute: level must be a whole number from 1")
	return {
		maxHealth = BASE_HEALTH + gearHealth + HEALTH_PER_LEVEL * (level - 1) + bonus("maxHealth"),
		jumpScale = 1 + bonus("jumpHeight"),
		scales = {
			RunScale = 1 + bonus("runSpeed"),
			EnergyScale = 1 + bonus("energyMax"),
			RefillScale = math.max(MIN_TIME_SCALE, 1 - bonus("energyRecovery")),
			CooldownScale = math.max(MIN_TIME_SCALE, 1 + bonus("moveCooldown")),
			SpreadScale = math.max(0, 1 + bonus("aimSway")),
		},
	}
end

function BodyStats.write(character: Model, stats: Stats)
	for _, scale in CharacterScales.ALL do
		CharacterScales.set(character, scale, stats.scales[scale])
	end
end

return BodyStats
