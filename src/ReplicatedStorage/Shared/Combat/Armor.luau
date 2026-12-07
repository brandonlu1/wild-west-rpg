--!strict
--[[
	Armor: how much of a blow gets through a player's armor. Shared, so the
	server (DamageChain.hurtPlayer) and any screen that shows armor agree.

	Gear armor is in points (Tables.Items stats.armor); the character's
	`Armor` attribute holds the total (Server Progression/PlayerBody, from the gear). Each point
	turns a little less than the one before, so armor never makes anyone
	immune: at HALF points a blow does half.

	  armor   0     3    6    10   20   40
	  taken   100%  87%  77%  67%  50%  33%

	Each hit has a kind: armor turns a "blow" (bites, claws, bullets, Brands),
	not "venom" (poison, snake spit puddles) or "fire" (burning).
]]

local Armor = {}

export type Kind = "blow" | "venom" | "fire"

Armor.HALF = 20 -- armor points that halve every blow

local TURNS: { [string]: boolean } = { blow = true, venom = false, fire = false } -- which kinds armor turns

-- The share of a blow that gets through `armor` points (1 with none).
function Armor.share(armor: number): number
	if armor ~= armor or armor <= 0 then -- NaN or no armor
		return 1
	end
	return Armor.HALF / (Armor.HALF + armor)
end

-- The damage a hit of `damage` and `kind` (default "blow") does through
-- `armor` (0 for none or NaN).
function Armor.taken(damage: number, armor: number, kind: Kind?): number
	local turned = TURNS[kind or "blow"]
	if turned == nil then
		error(`Armor.taken: no damage kind '{kind}'`, 2)
	end
	if damage ~= damage or damage <= 0 then
		return 0
	end
	return if turned then damage * Armor.share(armor) else damage
end

return Armor
