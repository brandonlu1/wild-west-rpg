--!strict
--[[
	Economy.Purse: a player's Dollars as plain functions over the saved data
	(Saves section "wallet": { dollars }). No Instances, no network, no clock,
	so the server's Wallet service and the tests share it.

	Amounts are whole dollars from 1 up. Every change checks first and only
	then writes, so a refused change leaves the purse as it was. Errors are
	short codes the client can put into words:
	  "bad amount", "not enough", "purse full"
]]

local Money = require(script.Parent.Parent.Tables.Money)

export type Data = { dollars: number }

local Purse = {}

-- A whole number of dollars, at least 1 and within what a purse holds.
function Purse.isAmount(n: any): boolean
	return type(n) == "number" and n == n and n >= 1 and n <= Money.MOST_DOLLARS and math.floor(n) == n
end

function Purse.new(): Data
	return { dollars = Money.STARTING_DOLLARS }
end

-- Makes loaded data sound: whole dollars between 0 and the most a purse
-- holds. Returns the data and what it changed, for the logs.
function Purse.repair(raw: any): (Data, { string })
	if type(raw) ~= "table" then
		return Purse.new(), { "no purse: a new one" }
	end
	local fixes = {}
	local dollars = raw.dollars
	if type(dollars) ~= "number" or dollars ~= dollars then
		table.insert(fixes, `dollars {tostring(dollars)}: 0`)
		raw.dollars = 0
	elseif dollars < 0 or dollars > Money.MOST_DOLLARS or math.floor(dollars) ~= dollars then
		raw.dollars = math.clamp(math.floor(dollars), 0, Money.MOST_DOLLARS)
		table.insert(fixes, `dollars {dollars}: {raw.dollars}`)
	end
	return raw :: Data, fixes
end

function Purse.has(data: Data, amount: number): boolean
	return data.dollars >= amount
end

-- Room for `amount` more before the purse is full.
function Purse.canTake(data: Data, amount: number): boolean
	return data.dollars + amount <= Money.MOST_DOLLARS
end

function Purse.add(data: Data, amount: number): (boolean, string?)
	if not Purse.isAmount(amount) then
		return false, "bad amount"
	end
	if not Purse.canTake(data, amount) then
		return false, "purse full"
	end
	data.dollars += amount
	return true, nil
end

function Purse.spend(data: Data, amount: number): (boolean, string?)
	if not Purse.isAmount(amount) then
		return false, "bad amount"
	end
	if not Purse.has(data, amount) then
		return false, "not enough"
	end
	data.dollars -= amount
	return true, nil
end

return Purse
