--!strict
--[[
	Mastery: how a Brand a player owns levels through use (design p4 "Brand
	mastery", p6 "Brands level twice as fast through use" with the pass).
	The numbers are Tables.Brands.MASTERY. Plain arithmetic, the same on the
	server (OwnedBrands) and on any screen that shows it.

	  Mastery.xpToNext(level)   xp from `level` to the next; 0 at the cap
	  Mastery.levelOf(xp)       level, xp into it, xp it needs (0 at the cap)
	  Mastery.FULL_XP           the xp the top level starts at: fully mastered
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

-- The total xp each level starts at (level 1 at 0): levelOf runs on every Brand hit.
local startsAt: { number } = { 0 }
for level = 2, M.maxLevel do
	startsAt[level] = startsAt[level - 1] + Mastery.xpToNext(level - 1)
end

Mastery.FULL_XP = startsAt[M.maxLevel]

function Mastery.levelOf(xp: number): (number, number, number)
	local total = if xp == xp then math.max(xp, 0) else 0
	-- The highest level that starts at or below `total`.
	local low, high = 1, M.maxLevel
	while low < high do
		local middle = (low + high + 1) // 2
		if startsAt[middle] <= total then
			low = middle
		else
			high = middle - 1
		end
	end
	if low == M.maxLevel then
		return low, 0, 0
	end
	return low, total - startsAt[low], Mastery.xpToNext(low)
end

function Mastery.power(level: number): number
	local into = (math.clamp(level, 1, M.maxLevel) - 1) / (M.maxLevel - 1)
	return 1 + (M.powerAtMax - 1) * into
end

function Mastery.hitXp(brand: Brands.Brand): number
	return brand.damage * M.xpPerDamage
end

return Mastery
