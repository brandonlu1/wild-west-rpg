--!strict
--[[
	Economy.EagleIncome: what play pays in Eagles, from the numbers in
	Tables.Eagles. Plain functions; the Eagles service applies them.

	Level-ups and story milestones are settled against what the save says was
	already paid (EagleBalance's paidToLevel and milestones), not counted from
	events, so a save from before Eagles existed, or a server that stopped
	between a level-up and its payment, is paid exactly once on the next load.
]]

local EaglesTable = require(script.Parent.Parent.Tables.Eagles)
local Whole = require(script.Parent.Parent.Util.Whole)

local EagleIncome = {}

-- Eagles owed for levels above `paidToLevel` up to `level` (to the cap),
-- and the new paidToLevel.
function EagleIncome.levelUps(paidToLevel: number, level: number): (number, number)
	local reached = math.min(math.floor(level), EaglesTable.levelUps.toLevel)
	if reached <= paidToLevel then
		return 0, paidToLevel
	end
	return (reached - paidToLevel) * EaglesTable.levelUps.eagles, reached
end

-- The milestone facts the player holds that aren't paid yet, sorted so the payments log in a fixed order.
function EagleIncome.milestonesOwed(
	paid: { [string]: boolean },
	holds: (string) -> boolean,
	facts: { [string]: { milestone: boolean? } }
): { string }
	local owed = {}
	for name, fact in facts do
		if fact.milestone and not paid[name] and holds(name) then
			table.insert(owed, name)
		end
	end
	table.sort(owed)
	return owed
end

-- What an earning source pays: its fixed amount, or `amount` when the source
-- lets the caller choose within its range. nil and why when it can't pay.
function EagleIncome.earning(source: string, amount: number?): (number?, string?)
	local row = EaglesTable.earnings[source]
	if row == nil then
		return nil, "unknown source"
	end
	if row.eagles then
		if amount ~= nil then
			return nil, "fixed amount"
		end
		return row.eagles, nil
	end
	local least, most = row.least :: number, row.most :: number
	if type(amount) ~= "number" or Whole.of(amount, least, most) ~= amount then
		return nil, "amount out of range"
	end
	return amount, nil
end

return EagleIncome
