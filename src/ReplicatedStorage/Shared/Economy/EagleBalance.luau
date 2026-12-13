--!strict
--[[
	Economy.EagleBalance: a player's Eagles as plain functions over the saved
	data (Saves section "eagles"). No Instances, no network, no clock, so the
	server's Eagles service and the tests share it.

	  earned       Eagles from play
	  bought       Eagles from packs
	  paidToLevel  the highest level whose level-up Eagles are paid (EagleIncome)
	  milestones   story facts whose milestone Eagles are paid

	The player sees one total. Spending takes bought Eagles first, then earned
	ones, so earned Eagles stay for rolls where paid random items are restricted
	(design p6); an earned-only spend never touches bought Eagles. Every change
	checks first and only then writes. Errors: "bad amount", "not enough",
	"not enough earned", "full".
]]

local EaglesTable = require(script.Parent.Parent.Tables.Eagles)
local Whole = require(script.Parent.Parent.Util.Whole)

export type Data = {
	earned: number,
	bought: number,
	paidToLevel: number,
	milestones: { [string]: boolean },
}
export type Kind = "earned" | "bought"
-- How much of a spend came from each balance, so a refund puts it back where it was.
export type Split = { earned: number, bought: number }

local EagleBalance = {}

function EagleBalance.isAmount(n: any): boolean
	return type(n) == "number" and n == n and n >= 1 and n <= EaglesTable.MOST and math.floor(n) == n
end

function EagleBalance.new(): Data
	return { earned = 0, bought = 0, paidToLevel = 1, milestones = {} }
end

function EagleBalance.total(data: Data): number
	return data.earned + data.bought
end

-- Makes loaded data sound; returns the data and what it changed, for the logs.
function EagleBalance.repair(raw: any): (Data, { string })
	if type(raw) ~= "table" then
		return EagleBalance.new(), if raw == nil then {} else { "no Eagles: new ones" }
	end
	local fixes = {}
	local function clamp(field: string, low: number, high: number): number
		local value = Whole.of(raw[field], low, high)
		if value ~= raw[field] then
			table.insert(fixes, `{field} {tostring(raw[field])}: {value}`)
		end
		return value
	end
	local data = EagleBalance.new()
	data.earned = clamp("earned", 0, EaglesTable.MOST)
	data.bought = clamp("bought", 0, EaglesTable.MOST)
	data.paidToLevel = clamp("paidToLevel", 1, EaglesTable.levelUps.toLevel)
	for name, paid in if type(raw.milestones) == "table" then raw.milestones else {} do
		if type(name) == "string" and paid == true then
			data.milestones[name] = true
		else
			table.insert(fixes, `milestone {tostring(name)}: dropped`)
		end
	end
	return data, fixes
end

function EagleBalance.add(data: Data, amount: number, kind: Kind): (boolean, string?)
	if not EagleBalance.isAmount(amount) then
		return false, "bad amount"
	end
	local held = if kind == "bought" then data.bought else data.earned
	if held + amount > EaglesTable.MOST then
		return false, "full"
	end
	if kind == "bought" then
		data.bought += amount
	else
		data.earned += amount
	end
	return true, nil
end

-- What a spend would take from each balance, or nil and why it can't happen.
function EagleBalance.quote(data: Data, amount: number, earnedOnly: boolean): (Split?, string?)
	if not EagleBalance.isAmount(amount) then
		return nil, "bad amount"
	end
	if earnedOnly then
		if data.earned < amount then
			return nil, if EagleBalance.total(data) >= amount then "not enough earned" else "not enough"
		end
		return { earned = amount, bought = 0 }, nil
	end
	if EagleBalance.total(data) < amount then
		return nil, "not enough"
	end
	local fromBought = math.min(data.bought, amount)
	return { earned = amount - fromBought, bought = fromBought }, nil
end

function EagleBalance.spend(data: Data, amount: number, earnedOnly: boolean): (Split?, string?)
	local split, err = EagleBalance.quote(data, amount, earnedOnly)
	if split then
		data.earned -= split.earned
		data.bought -= split.bought
	end
	return split, err
end

-- Puts a spend back exactly where it came from (a purchase that couldn't be delivered).
function EagleBalance.refund(data: Data, split: Split)
	data.earned = math.min(data.earned + split.earned, EaglesTable.MOST)
	data.bought = math.min(data.bought + split.bought, EaglesTable.MOST)
end

return EagleBalance
