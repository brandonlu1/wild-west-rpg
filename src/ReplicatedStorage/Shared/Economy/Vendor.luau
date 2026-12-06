--!strict
--[[
	Economy.Vendor: the rules of buying and selling at a town counter, as
	plain functions over Tables.Vendors and the facts the server passes in.
	No Instances, no network, no clock, so the server's Vendors service and
	the tests share it.

	  Vendor.get(id)                     the counter's row in Tables.Vendors, or nil
	  Vendor.buyItem(id, key, facts)     -> price?, error?   facts: { level, dollars, room }
	  Vendor.buyHorse(id, coat, facts)   -> price?, error?   room = free stalls
	  Vendor.quoteSell(id, counts)       -> lines, total     counts: item key -> how many
	  Vendor.view(id, facts)             the counter's screen data (ViewFacts below),
	                                     in the shape of its Spec's sample in Shared.Screens

	Errors are short codes the client can put into words: "unknown vendor",
	"not sold here", "level", "not enough", "bag full", "stable full".

	Vendor.make(items, vendors, guns) builds the same API over other tables
	(tests). Every horse coat and item key in Tables.Vendors is checked against
	Shared.Mounts.Horse and Tables.Items by Economy_Test, not at run time.
]]

local Guns = require(script.Parent.Parent.Tables.Guns)
local Items = require(script.Parent.Parent.Tables.Items)
local VendorTable = require(script.Parent.Parent.Tables.Vendors)

export type BuyFacts = { level: number, dollars: number, room: number }
export type SellLine = { key: string, count: number, price: number, dollars: number }
export type BagRecord = { serial: string, key: string, count: number }
export type ViewFacts = {
	dollars: number,
	bag: { BagRecord }, -- the bag in order
	owns: { [string]: number }, -- item key -> copies owned, worn or not
	horses: { { serial: string, coat: string } },
}

local function make(items: { [string]: any }, vendors: { [string]: any }, guns: { [string]: any })
	local V = {}

	function V.get(id: string): any
		return vendors[id]
	end

	local function rowFor(list: { any }?, field: string, value: string): any
		for _, row in list or {} do
			if row[field] == value then
				return row
			end
		end
		return nil
	end

	local function levelFor(row: any): number
		local def = row.item and items[row.item]
		return row.level or (def and def.level) or 1
	end

	-- The checks every purchase makes once its row is known, cheapest refusal first.
	local function afford(row: any, facts: BuyFacts, roomError: string): (number?, string?)
		if facts.level < levelFor(row) then
			return nil, "level"
		end
		if facts.dollars < row.price then
			return nil, "not enough"
		end
		if facts.room < 1 then
			return nil, roomError
		end
		return row.price, nil
	end

	function V.buyItem(id: string, key: string, facts: BuyFacts): (number?, string?)
		local vendor = vendors[id]
		if vendor == nil then
			return nil, "unknown vendor"
		end
		local row = rowFor(vendor.sells, "item", key)
		if row == nil or items[key] == nil then
			return nil, "not sold here"
		end
		return afford(row, facts, "bag full")
	end

	function V.buyHorse(id: string, coat: string, facts: BuyFacts): (number?, string?)
		local vendor = vendors[id]
		if vendor == nil then
			return nil, "unknown vendor"
		end
		local row = rowFor(vendor.horses, "coat", coat)
		if row == nil then
			return nil, "not sold here"
		end
		return afford(row, facts, "stable full")
	end

	-- What the counter pays for `counts` (item key -> how many): one line
	-- per key it buys and the player has, cheapest first, and the total.
	function V.quoteSell(id: string, counts: { [string]: number }): ({ SellLine }, number)
		local lines: { SellLine } = {}
		local total = 0
		local vendor = vendors[id]
		local buys = vendor and vendor.buys
		if buys == nil then
			return lines, 0
		end
		for key, count in counts do
			local price = buys[key]
			if price and count >= 1 then
				table.insert(lines, { key = key, count = count, price = price, dollars = price * count })
				total += price * count
			end
		end
		table.sort(lines, function(a: SellLine, b: SellLine)
			return if a.price ~= b.price then a.price < b.price else a.key < b.key
		end)
		return lines, total
	end

	-- Screen data ----------------------------------------------------------------

	local function nameOf(key: string): string
		local def = items[key]
		return if def then def.name else key
	end

	local function buyRows(vendor: any): { any }
		local rows = {}
		for _, row in vendor.sells or {} do
			table.insert(rows, { item = row.item, name = nameOf(row.item), price = row.price, level = levelFor(row) })
		end
		return rows
	end

	type View = (id: string, vendor: any, facts: ViewFacts) -> { [string]: any }
	local views: { [string]: View } = {}

	views.Shop = function(id: string, vendor: any, facts: ViewFacts): { [string]: any }
		local sell = {}
		for _, record in facts.bag do
			local price = vendor.buys and vendor.buys[record.key]
			if price then
				table.insert(sell, { serial = record.serial, name = nameOf(record.key), count = record.count, value = price * record.count })
			end
		end
		return { shop = id, dollars = facts.dollars, buy = buyRows(vendor), sell = sell }
	end

	views.Gunsmith = function(_id: string, vendor: any, facts: ViewFacts): { [string]: any }
		local rows = {}
		for _, row in buyRows(vendor) do
			local def = items[row.item]
			local gun = def and def.gun and guns[def.gun]
			row.class = if gun then gun.class else "-"
			row.damage = if gun then gun.damage else 0
			table.insert(rows, row)
		end
		-- `owned` (upgrades, engravings) and `case` (Eagles) belong to other features.
		return { dollars = facts.dollars, guns = rows, owned = {}, case = {} }
	end

	-- TODO(shopkeeper screens task): the placeholder Tailor screen lists Eagles
	-- only; its real screen must show this dollar `price` (screens are out of
	-- this backend's scope).
	views.Tailor = function(_id: string, vendor: any, facts: ViewFacts): { [string]: any }
		local outfits = {}
		for _, row in buyRows(vendor) do
			table.insert(outfits, { item = row.item, name = row.name, price = row.price, level = row.level, owned = (facts.owns[row.item] or 0) > 0 })
		end
		return { dollars = facts.dollars, outfits = outfits, dyes = {} }
	end

	views.Stables = function(_id: string, vendor: any, facts: ViewFacts): { [string]: any }
		local owned = {}
		for _, horse in facts.horses do
			table.insert(owned, { horse = horse.serial, name = horse.coat, breed = horse.coat, stabled = true })
		end
		local forSale = {}
		for _, row in vendor.horses or {} do
			table.insert(forSale, { horse = row.coat, name = row.coat, price = row.price, level = row.level or 1 })
		end
		return { dollars = facts.dollars, horses = owned, forSale = forSale, cosmetics = {} }
	end

	views.Assay = function(id: string, vendor: any, facts: ViewFacts): { [string]: any }
		local counts = {}
		for key in vendor.buys or {} do
			counts[key] = 0
		end
		for _, record in facts.bag do
			if counts[record.key] then
				counts[record.key] += record.count
			end
		end
		local ore = {}
		local grandTotal = 0
		for key, count in counts do
			local price = vendor.buys[key]
			table.insert(ore, { ore = key, name = nameOf(key), count = count, price = price, total = price * count })
			grandTotal += price * count
		end
		table.sort(ore, function(a: any, b: any)
			return if a.price ~= b.price then a.price < b.price else a.ore < b.ore
		end)
		return { dollars = facts.dollars, ore = ore, grandTotal = grandTotal }
	end

	function V.view(id: string, facts: ViewFacts): { [string]: any }?
		local vendor = vendors[id]
		if vendor == nil then
			return nil
		end
		local build = views[vendor.screen]
		if build == nil then
			return nil
		end
		return build(id, vendor, facts)
	end

	return V
end

local Vendor = make(Items, VendorTable, Guns)
Vendor.make = make
return Vendor
