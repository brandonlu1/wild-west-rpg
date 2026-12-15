--!strict
--[[
	Economy.Vendor: the rules of buying and selling at a town counter, as
	plain functions over Tables.Vendors and the facts the server passes in.
	No Instances, no network, no clock, so the server's Vendors service and
	the tests share it.

	  Vendor.get(id)                     the counter's row in Tables.Vendors, or nil
	  Vendor.buyItem(id, key, facts)     -> price?, error?   facts: { level, dollars, room }
	  Vendor.buyHorse(id, coat, facts)   -> price?, error?   room = free stalls
	  Vendor.craft(id, key, facts)       -> recipe?, error?  facts: BuyFacts + has(key),
	                                     the materials in the bag
	  Vendor.sellPrice(id, key)          -> dollars the counter pays for one, or nil
	  Vendor.quoteSell(id, counts)       -> lines, total     counts: item key -> how many
	  Vendor.countBag(bag)               -> item key -> how many, over bag records
	  Vendor.view(id, facts)             the counter's screen data (ViewFacts below),
	                                     in the shape of its Spec's sample in Shared.Screens

	An item's level to buy is the highest of its row's, its own and its
	slot's (a long gun waits for the level-15 slot).

	Errors are short codes the client can put into words: "unknown vendor",
	"not sold here", "level", "not enough", "bag full", "stable full",
	"not made here", "materials".

	Vendor.make(items, slots, vendors, guns) builds the same API over other
	tables (tests). Every horse coat and item key in Tables.Vendors is
	checked against Shared.Mounts.Horse and Tables.Items by Economy_Test,
	not at run time.
]]

local Guns = require(script.Parent.Parent.Tables.Guns)
local Items = require(script.Parent.Parent.Tables.Items)
local Slots = require(script.Parent.Parent.Inventory.Slots)
local VendorTable = require(script.Parent.Parent.Tables.Vendors)

export type BuyFacts = { level: number, dollars: number, room: number }
export type CraftFacts = { level: number, dollars: number, room: number, has: (key: string) -> number }
export type SellLine = { key: string, count: number, price: number, dollars: number }
export type BagRecord = { serial: string, key: string, count: number }
-- Each screen asks only for what it shows, so the server reads no more.
export type ViewFacts = {
	dollars: number,
	bag: () -> { BagRecord }, -- the bag in order
	owns: (key: string) -> number, -- copies owned, worn or not
	spendable: (key: string) -> number, -- copies a craft can take: in the bag, not locked
	horses: () -> { { serial: string, coat: string } },
}

local function make(items: { [string]: any }, slots: any, vendors: { [string]: any }, guns: { [string]: any })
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
		local slot = def and def.slot and slots.info[def.slot]
		return math.max(row.level or 1, def and def.level or 1, slot and slot.level or 1)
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

	-- Level first, then materials, then the fee: the order the keeper explains them.
	function V.craft(id: string, key: string, facts: CraftFacts): (any?, string?)
		local vendor = vendors[id]
		if vendor == nil then
			return nil, "unknown vendor"
		end
		local recipe = rowFor(vendor.crafts, "item", key)
		if recipe == nil or items[key] == nil then
			return nil, "not made here"
		end
		if facts.level < levelFor(recipe) then
			return nil, "level"
		end
		for _, need in recipe.needs do
			if facts.has(need.item) < need.count then
				return nil, "materials"
			end
		end
		if facts.dollars < recipe.fee then
			return nil, "not enough"
		end
		if facts.room < 1 then
			return nil, "bag full"
		end
		return recipe, nil
	end

	function V.sellPrice(id: string, key: string): number?
		local vendor = vendors[id]
		return vendor and vendor.buys and vendor.buys[key]
	end

	local function cheapestFirst(a: SellLine, b: SellLine): boolean
		return if a.price ~= b.price then a.price < b.price else a.key < b.key
	end

	-- What the counter pays for `counts`: one line per key it buys and the
	-- player has, cheapest first, and the total.
	function V.quoteSell(id: string, counts: { [string]: number }): ({ SellLine }, number)
		local lines: { SellLine } = {}
		local total = 0
		for key, count in counts do
			local price = V.sellPrice(id, key)
			if price and count >= 1 then
				table.insert(lines, { key = key, count = count, price = price, dollars = price * count })
				total += price * count
			end
		end
		table.sort(lines, cheapestFirst)
		return lines, total
	end

	function V.countBag(bag: { BagRecord }): { [string]: number }
		local counts = {}
		for _, record in bag do
			counts[record.key] = (counts[record.key] or 0) + record.count
		end
		return counts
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

	-- Every bag record, the ones the counter buys first (price 0: not bought here, so the
	-- keeper can say where to go), in bag order within each.
	views.Shop = function(id: string, vendor: any, facts: ViewFacts): { [string]: any }
		local sell = {}
		for i, record in facts.bag() do
			local price = V.sellPrice(id, record.key) or 0
			table.insert(sell, {
				serial = record.serial,
				item = record.key,
				name = nameOf(record.key),
				count = record.count,
				price = price,
				value = price * record.count,
				order = i,
			})
		end
		table.sort(sell, function(a, b)
			if (a.price > 0) ~= (b.price > 0) then
				return a.price > 0
			end
			return a.order < b.order
		end)
		for _, row in sell do
			row.order = nil
		end
		local buy = buyRows(vendor)
		for _, row in buy do
			row.owned = facts.owns(row.item)
		end
		-- What the keeper makes, with how much of each material a craft could take.
		local make = {}
		for _, recipe in vendor.crafts or {} do
			local needs = {}
			for _, need in recipe.needs do
				table.insert(needs, { item = need.item, name = nameOf(need.item), count = need.count, have = facts.spendable(need.item) })
			end
			table.insert(make, {
				item = recipe.item,
				name = nameOf(recipe.item),
				fee = recipe.fee,
				level = levelFor(recipe),
				owned = facts.owns(recipe.item),
				needs = needs,
			})
		end
		return { shop = id, dollars = facts.dollars, buy = buy, sell = sell, make = make }
	end

	views.Gunsmith = function(_id: string, vendor: any, facts: ViewFacts): { [string]: any }
		local rows = buyRows(vendor)
		for _, row in rows do
			local def = items[row.item]
			local gun = def and def.gun and guns[def.gun]
			row.class = if gun then gun.class else "-"
			row.damage = if gun then gun.damage else 0
		end
		-- `owned` (upgrades, engravings) and `case` (Eagles) belong to other features.
		return { dollars = facts.dollars, guns = rows, owned = {}, case = {} }
	end

	-- TODO(shopkeeper screens task): the placeholder Tailor screen lists Eagles
	-- only; its real screen must show this dollar `price` (screens are out of
	-- this backend's scope).
	views.Tailor = function(_id: string, vendor: any, facts: ViewFacts): { [string]: any }
		local outfits = buyRows(vendor)
		for _, row in outfits do
			row.owned = facts.owns(row.item) > 0
		end
		return { dollars = facts.dollars, outfits = outfits, dyes = {} }
	end

	views.Stables = function(_id: string, vendor: any, facts: ViewFacts): { [string]: any }
		local owned = {}
		for _, horse in facts.horses() do
			table.insert(owned, { horse = horse.serial, name = horse.coat, breed = horse.coat, stabled = true })
		end
		local forSale = {}
		for _, row in vendor.horses or {} do
			table.insert(forSale, { horse = row.coat, name = row.coat, price = row.price, level = levelFor(row) })
		end
		return { dollars = facts.dollars, horses = owned, forSale = forSale, cosmetics = {} }
	end

	-- Every ore the window buys, held or not, priced by the same quote a sale pays.
	views.Assay = function(id: string, vendor: any, facts: ViewFacts): { [string]: any }
		local held = V.countBag(facts.bag())
		local lines, grandTotal = V.quoteSell(id, held)
		for key, price in vendor.buys or {} do
			if (held[key] or 0) < 1 then
				table.insert(lines, { key = key, count = 0, price = price, dollars = 0 })
			end
		end
		table.sort(lines, cheapestFirst)
		local ore = {}
		for _, line in lines do
			table.insert(ore, { ore = line.key, name = nameOf(line.key), count = line.count, price = line.price, total = line.dollars })
		end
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

local Vendor = make(Items, Slots, VendorTable, Guns)
Vendor.make = make
return Vendor
