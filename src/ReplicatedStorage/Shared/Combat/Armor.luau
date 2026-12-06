--!strict
--[[
	Armor: how much of a blow gets through a player's armor. Shared, so the
	server (DamageChain.hurtPlayer) and any screen that shows armor agree.

	Gear armor is in points (Tables.Items stats.armor); the character's
	`Armor` attribute holds the total (Server Trading/Inventory). Each point
	turns a little less than the one before, so armor never makes anyone
	immune: at HALF points a blow does half.

	  armor   0     3    6    10   20   40
	  taken   100%  87%  77%  67%  50%  33%

	Poison and burning ticks and venom puddles skip armor (it turns blows,
	not venom or fire).
]]

local Armor = {}

Armor.HALF = 20 -- armor points that halve every blow

-- The share of a blow that gets through `armor` points (1 with none).
function Armor.share(armor: number): number
	if armor ~= armor or armor <= 0 then -- NaN or no armor
		return 1
	end
	return Armor.HALF / (Armor.HALF + armor)
end

-- The damage a blow of `damage` does through `armor` (0 for none or NaN).
function Armor.taken(damage: number, armor: number): number
	if damage ~= damage or damage <= 0 then
		return 0
	end
	return damage * Armor.share(armor)
end

return Armor
