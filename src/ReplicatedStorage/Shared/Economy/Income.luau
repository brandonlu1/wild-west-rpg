--!strict
--[[
	Economy.Income: what play pays in Dollars, from the numbers in
	Tables.Money. Selling at a counter is priced in Tables.Vendors instead.
]]

local Money = require(script.Parent.Parent.Tables.Money)

local Income = {}

-- Dollars for killing a creature of this level and rank ("mob", "elite",
-- "boss"), like its XP worth (design p4). nil for a rank Money doesn't
-- know or a level that isn't a finite number, so the caller can say which.
function Income.killDollars(level: any, rank: any): number?
	local worth = if type(rank) == "string" then Money.RANK_WORTH[rank] else nil
	if worth == nil or type(level) ~= "number" or level ~= level or math.abs(level) == math.huge then
		return nil
	end
	local perKill = Money.KILL_BASE + Money.KILL_PER_LEVEL * math.max(0, level)
	return math.floor(perKill * worth)
end

return Income
