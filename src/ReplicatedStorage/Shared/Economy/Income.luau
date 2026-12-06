--!strict
--[[
	Economy.Income: what play pays in Dollars, from the numbers in
	Tables.Money. Selling at a counter is priced in Tables.Vendors instead.
]]

local Money = require(script.Parent.Parent.Tables.Money)

local Income = {}

local function isFinite(n: any): boolean
	return type(n) == "number" and n == n and math.abs(n) ~= math.huge
end

-- Dollars for killing a creature of this level that is worth `worth`
-- kills (its tier in Tables.Experience.creatures), like its XP (design
-- p4). nil when either isn't a finite number, so the caller can say which.
function Income.killDollars(level: any, worth: any): number?
	if not isFinite(level) or not isFinite(worth) then
		return nil
	end
	local perKill = Money.KILL_BASE + Money.KILL_PER_LEVEL * math.max(0, level)
	return math.floor(perKill * math.max(0, worth))
end

return Income
