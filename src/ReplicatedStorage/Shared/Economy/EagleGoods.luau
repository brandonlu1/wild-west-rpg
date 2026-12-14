--!strict
--[[
	Economy.EagleGoods: the rules of the Eagle shop (Tables.EagleShop), as
	plain functions the EagleShop service and the tests share.

	  EagleGoods.find(key)                       -> Item?
	  EagleGoods.robuxEquivalent(eagles, pouch?) -> Robux in the smallest pack, or
	                                                UNKNOWN_PRICE while Roblox hasn't given it
	  EagleGoods.label(item)                     -> the name, with every outcome's odds
	                                                for a paid random item
	  EagleGoods.storeRows(pouch?)               -> the Store tab's "For Eagles" rows
	  EagleGoods.problems(items)                 -> what is wrong with a shop table
]]

local EagleBalance = require(script.Parent.EagleBalance)
local EaglesTable = require(script.Parent.Parent.Tables.Eagles)
local EagleShopTable = require(script.Parent.Parent.Tables.EagleShop)
local Items = require(script.Parent.Parent.Tables.Items)
local Looks = require(script.Parent.Parent.Tables.Looks)
local Odds = require(script.Parent.Odds)

local EagleGoods = {}

-- p6's price band for each kind of look
local LOOK_PRICES: { [string]: { number } } = {
	gun = { 150, 500 },
	horse = { 200, 600 },
	outfit = { 250, 700 },
}
local KINDS: { [string]: boolean } = {
	boost = true,
	gift = true,
	cosmetic = true,
	roll = true,
	direct = true,
	engraving = true,
	edition = true,
	convenience = true,
}
table.freeze(LOOK_PRICES)
table.freeze(KINDS)

-- What a Robux price shows before Roblox has answered.
EagleGoods.UNKNOWN_PRICE = "?"

local byKey: { [string]: EagleShopTable.Item } = {}
for _, item in EagleShopTable do
	byKey[item.key] = item
end

function EagleGoods.find(key: any): EagleShopTable.Item?
	return if type(key) == "string" then byKey[key] else nil
end

function EagleGoods.robuxEquivalent(eagles: number, pouchRobux: number?): number | string
	if pouchRobux == nil then
		return EagleGoods.UNKNOWN_PRICE
	end
	local pouch = EaglesTable.packs[EaglesTable.SMALLEST].eagles
	return math.ceil(eagles / pouch) * pouchRobux
end

function EagleGoods.label(item: EagleShopTable.Item): string
	if not item.random or item.odds == nil then
		return item.name
	end
	local parts = {}
	for _, chance in item.odds do
		table.insert(parts, `{chance.outcome} {Odds.percent(chance.percent)}`)
	end
	return `{item.name} ({table.concat(parts, ", ")})`
end

function EagleGoods.storeRows(pouchRobux: number?): { { [string]: any } }
	local rows: { { [string]: any } } = {}
	for _, item in EagleShopTable do
		if item.onSale then
			local row: { [string]: any } = {
				item = item.key,
				name = EagleGoods.label(item),
				eagles = item.eagles,
				robuxEquivalent = EagleGoods.robuxEquivalent(item.eagles, pouchRobux),
			}
			table.insert(rows, row)
		end
	end
	return rows
end

function EagleGoods.problems(items: { EagleShopTable.Item }): { string }
	local found = {}
	local seen = {}
	local function check(ok: boolean, message: string)
		if not ok then
			table.insert(found, message)
		end
	end
	for _, item in items do
		local key = tostring(item.key)
		check(type(item.key) == "string" and item.key ~= "", `a row has no key`)
		check(not seen[key], `{key} is listed twice`)
		seen[key] = true
		check(type(item.name) == "string" and item.name ~= "", `{key} has no name`)
		check(EagleBalance.isAmount(item.eagles), `{key}: price must be a whole number of Eagles`)
		check(KINDS[item.kind] == true, `{key}: unknown kind {tostring(item.kind)}`)
		if item.onSale then
			check(item.waitsFor == nil, `{key} is on sale but says it waits for {tostring(item.waitsFor)}`)
		else
			check(type(item.waitsFor) == "string", `{key} isn't on sale: say what it waits for`)
		end
		if item.kind == "cosmetic" then
			local band = item.look and LOOK_PRICES[item.look]
			check(band ~= nil, `{key}: a cosmetic needs a look (gun, horse or outfit)`)
			if band then
				check(item.eagles >= band[1] and item.eagles <= band[2], `{key}: {item.eagles} is outside p6's {band[1]}-{band[2]}`)
			end
			if item.onSale then
				local def = item.item and Items[item.item]
				check(
					def ~= nil and def.kind == "Cosmetic" and def.tradeable == false and def.name == item.name,
					`{key}: a cosmetic on sale delivers an untradeable Cosmetic of the same name from Tables.Items`
				)
				check(def == nil or (def.look ~= nil and Looks[def.look] ~= nil), `{key}: a cosmetic on sale must show when worn (a look in Tables.Looks)`)
			end
		else
			check(item.item == nil, `{key}: only a cosmetic delivers an item`)
		end
		if item.random then
			local total = 0
			for _, chance in item.odds or {} do
				check(type(chance.outcome) == "string" and chance.outcome ~= "", `{key}: an outcome has no name`)
				check(chance.percent > 0 and math.floor(chance.percent) == chance.percent, `{key}: odds are whole percents above 0`)
				total += chance.percent
			end
			check(item.odds ~= nil and total == 100, `{key} is random: its odds must add to 100 (they add to {total})`)
		else
			check(item.odds == nil, `{key} has odds but isn't random`)
		end
	end
	return found
end

return EagleGoods
