--!strict
--[[
	Mastery: how a Brand a player owns levels through use (design p4 "Brand
	mastery", p6 "Brands level twice as fast through use" with the pass).
	The numbers are Tables.Brands.MASTERY. Plain arithmetic, the same on the
	server (OwnedBrands) and on any screen that shows it.

	  Mastery.xpToNext(level)   xp from `level` to the next; 0 at the cap
	  Mastery.levelOf(xp)       level, xp into it, xp it needs (0 at the cap)
	  Mastery.totalXp()         xp from level 1 to the cap
	  Mastery.power(level)      the Power attribute for that level (Brands.scaled reads it)
	  Mastery.hitXp(brand)      xp one hit on a creature that pays XP earns
]]

local Brands = require(script.Parent.Parent.Tables.Brands)

local M = Brands.MASTERY

assert(M.maxLevel >= 2, "Brands.MASTERY.maxLevel must be at least 2")

local Mastery = {}

function Mastery.xpToNext(level: number): number
	if level >= M.maxLevel then
		return 0
	end
	return M.firstLevelXp + M.levelXpStep * (math.max(level, 1) - 1)
end

function Mastery.levelOf(xp: number): (number, number, number)
	local left = if xp == xp then math.max(xp, 0) else 0
	local level = 1
	while level < M.maxLevel do
		local need = Mastery.xpToNext(level)
		if left < need then
			return level, left, need
		end
		left -= need
		level += 1
	end
	return M.maxLevel, 0, 0
end

function Mastery.totalXp(): number
	local total = 0
	for level = 1, M.maxLevel - 1 do
		total += Mastery.xpToNext(level)
	end
	return total
end

function Mastery.power(level: number): number
	local into = (math.clamp(level, 1, M.maxLevel) - 1) / (M.maxLevel - 1)
	return 1 + (M.powerAtMax - 1) * into
end

function Mastery.hitXp(brand: Brands.Brand): number
	return brand.damage * M.xpPerDamage
end

return Mastery
