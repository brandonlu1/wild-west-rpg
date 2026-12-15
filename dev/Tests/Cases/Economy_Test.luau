-- Tests for ReplicatedStorage.Shared.Economy: the purse (no double
-- spending, whole dollars, repair), kill income, and the counters' buy and
-- sell rules against a small test catalog. The last group checks the real
-- Tables.Vendors against Tables.Items, the horse coats and Shared.Screens,
-- and that nothing can be bought and sold back at a profit.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Shared = ReplicatedStorage.Shared
	local Economy = require(Shared.Economy)
	local Money = require(Shared.Tables.Money)
	local Experience = require(Shared.Tables.Experience)
	local Items = require(Shared.Tables.Items)
	local Vendors = require(Shared.Tables.Vendors)
	local Horse = require(Shared.Mounts.Horse)
	local Screens = require(Shared.Screens)
	local expect = t.expect

	local Purse, Income = Economy.Purse, Economy.Income

	-- Purse ----------------------------------------------------------------------

	t.test("a new purse holds the starting dollars", function()
		expect.equal(Purse.new().dollars, Money.STARTING_DOLLARS)
	end)

	t.test("spending takes whole dollars and never goes below zero", function()
		local purse = { dollars = 100 }
		expect.truthy(Purse.spend(purse, 60))
		expect.equal(purse.dollars, 40)
		local ok, err = Purse.spend(purse, 41)
		expect.falsy(ok)
		expect.equal(err, "not enough")
		expect.equal(purse.dollars, 40)
		expect.truthy(Purse.spend(purse, 40))
		expect.equal(purse.dollars, 0)
	end)

	-- Two requests checked against the same balance: only the first lands.
	t.test("the same dollars can't be spent twice", function()
		local purse = { dollars = 50 }
		local first = Purse.spend(purse, 50)
		local second, err = Purse.spend(purse, 50)
		expect.truthy(first)
		expect.falsy(second)
		expect.equal(err, "not enough")
		expect.equal(purse.dollars, 0)
	end)

	t.test("bad amounts are refused and change nothing", function()
		local purse = { dollars = 100 }
		for _, amount in { 0, -5, 1.5, 0 / 0, math.huge, Money.MOST_DOLLARS + 1, "10", nil } do
			local okAdd, errAdd = Purse.add(purse, amount :: any)
			local okSpend, errSpend = Purse.spend(purse, amount :: any)
			expect.falsy(okAdd)
			expect.falsy(okSpend)
			expect.equal(errAdd, "bad amount")
			expect.equal(errSpend, "bad amount")
		end
		expect.equal(purse.dollars, 100)
	end)

	t.test("a full purse refuses more", function()
		local purse = { dollars = Money.MOST_DOLLARS - 5 }
		expect.truthy(Purse.canTake(purse, 5))
		local ok, err = Purse.add(purse, 6)
		expect.falsy(ok)
		expect.equal(err, "purse full")
		expect.truthy(Purse.add(purse, 5))
		expect.equal(purse.dollars, Money.MOST_DOLLARS)
	end)

	t.test("repair makes a purse sound", function()
		local fresh, fixes = Purse.repair(nil)
		expect.equal(fresh.dollars, Money.STARTING_DOLLARS)
		expect.equal(#fixes, 1)
		local sound, none = Purse.repair({ dollars = 12 })
		expect.equal(sound.dollars, 12)
		expect.equal(#none, 0)
		expect.equal(Purse.repair({ dollars = "lots" }).dollars, 0)
		expect.equal(Purse.repair({ dollars = 0 / 0 }).dollars, 0)
		expect.equal(Purse.repair({ dollars = -3 }).dollars, 0)
		expect.equal(Purse.repair({ dollars = 7.9 }).dollars, 7)
		expect.equal(Purse.repair({ dollars = Money.MOST_DOLLARS * 2 }).dollars, Money.MOST_DOLLARS)
	end)

	-- Income -----------------------------------------------------------------------

	t.test("kill dollars grow with level and the creature's worth", function()
		local function expected(level, worth)
			return math.floor((Money.KILL_BASE + Money.KILL_PER_LEVEL * level) * worth)
		end
		expect.equal(Income.killDollars(1, 1), expected(1, 1))
		expect.equal(Income.killDollars(10, 1), expected(10, 1))
		expect.equal(Income.killDollars(10, 4), expected(10, 4))
		expect.equal(Income.killDollars(22, 40), expected(22, 40))
		expect.truthy(Income.killDollars(10, 1) > Income.killDollars(1, 1))
	end)

	-- The same tiers price XP (Tables.Experience), so every one must pay.
	t.test("every reward tier pays at least a dollar", function()
		for tier, worth in Experience.creatures do
			local dollars = Income.killDollars(1, worth)
			if dollars == nil or dollars < 1 then
				error(`tier {tier} pays {tostring(dollars)}`)
			end
		end
	end)

	t.test("kill dollars refuse bad levels and worths", function()
		expect.equal(Income.killDollars(5, nil), nil)
		expect.equal(Income.killDollars(5, "elite"), nil)
		expect.equal(Income.killDollars("5", 1), nil)
		expect.equal(Income.killDollars(0 / 0, 1), nil)
		expect.equal(Income.killDollars(math.huge, 1), nil)
		expect.equal(Income.killDollars(5, -math.huge), nil)
		expect.equal(Income.killDollars(-4, 1), Income.killDollars(0, 1))
	end)

	-- The Wallet's chips by the purse ----------------------------------------------

	t.test("money earned shows a chip by the purse; a charge or a refund doesn't", function()
		local Flows = Economy.Flows
		local Wallet = require(game:GetService("ServerScriptService").Server.Services.Economy.Wallet)
		local gains = {}
		local onLoaded, eaglesChanged
		Wallet.init({
			Saves = {
				section = function() end,
				dirty = function() end,
				onLoaded = function(fn)
					onLoaded = fn
				end,
			},
			UiBridge = {
				set = function() end,
				gain = function(_, kind, amount)
					table.insert(gains, `{kind} {amount}`)
				end,
			},
			Entities = { onKilled = function() end },
			Eagles = {
				onChanged = function(fn)
					eaglesChanged = fn
				end,
				balance = function()
					return 0
				end,
			},
		})
		Wallet.start()
		local player = { Name = "Earner", UserId = 7 } :: any
		onLoaded(player, { wallet = Purse.new() })
		expect.truthy(Wallet.pay(player, 120, Flows.quest("Bandits")))
		expect.truthy(Wallet.charge(player, 50, Flows.buy("Pick")))
		expect.truthy(Wallet.pay(player, 50, Flows.REFUND))
		eaglesChanged(player, 20, 20, Flows.LEVEL_UP)
		eaglesChanged(player, 0, -20, Flows.buy("XpTonic"))
		eaglesChanged(player, 20, 20, Flows.REFUND)
		expect.equal(table.concat(gains, ", "), "dollars 120, eagles 20")
	end)

	-- Vendor rules, on a test catalog ------------------------------------------------

	local CATALOG = {
		Pan = { name = "Pan", kind = "Tool", rarity = "Common" },
		Lamp = { name = "Lamp", kind = "Tool", rarity = "Common" },
		Rifle = { name = "Rifle", kind = "Gun", slot = "LongGun", rarity = "Common", gun = "Rifle" },
		Coat = { name = "Coat", kind = "Gear", slot = "Top", rarity = "Rare", level = 5 },
		Ore = { name = "Ore", kind = "Material", rarity = "Common", stack = 50 },
		Gold = { name = "Gold", kind = "Material", rarity = "Rare", stack = 25 },
	}
	local GUNS = { Rifle = { class = "Rifle", damage = 26 } }
	local VENDORS = {
		Store = {
			screen = "Shop",
			sells = { { item = "Pan", price = 40 }, { item = "Coat", price = 300, level = 2 }, { item = "Lamp", price = 80, level = 3 } },
			buys = { Pan = 10, Coat = 80 },
			crafts = {
				{ item = "Lamp", needs = { { item = "Ore", count = 3 }, { item = "Gold", count = 1 } }, fee = 20 },
				{ item = "Coat", needs = { { item = "Ore", count = 1 } }, fee = 90, level = 2 },
			},
		},
		Guns = { screen = "Gunsmith", sells = { { item = "Rifle", price = 900 } } },
		Clothes = { screen = "Tailor", sells = { { item = "Coat", price = 300 } } },
		Horses = { screen = "Stables", horses = { { coat = "Bay", price = 400 }, { coat = "Black", price = 650, level = 5 } } },
		Window = { screen = "Assay", buys = { Ore = 2, Gold = 15 } },
	}
	local SLOTS = { info = { Top = { level = 1 }, LongGun = { level = 15 } } }
	local V = Economy.Vendor.make(CATALOG, SLOTS, VENDORS, GUNS)

	local function facts(level, dollars, room)
		return { level = level, dollars = dollars, room = room }
	end

	t.test("buying checks the counter and its stock", function()
		local _, e1 = V.buyItem("Nowhere", "Pan", facts(1, 100, 5))
		local _, e2 = V.buyItem("Store", "Rifle", facts(30, 9999, 5))
		local _, e3 = V.buyItem("Store", "Nope", facts(1, 100, 5))
		expect.equal(e1, "unknown vendor")
		expect.equal(e2, "not sold here")
		expect.equal(e3, "not sold here")
		expect.equal(V.buyItem("Store", "Pan", facts(1, 40, 1)), 40)
	end)

	-- The highest of the row's, the item's and its slot's level gates a sale.
	t.test("buying waits for the highest level the row, item or slot asks", function()
		local _, e1 = V.buyItem("Store", "Lamp", facts(2, 999, 5))
		expect.equal(e1, "level")
		expect.equal(V.buyItem("Store", "Lamp", facts(3, 999, 5)), 80)
		local _, e2 = V.buyItem("Store", "Coat", facts(4, 999, 5))
		expect.equal(e2, "level") -- the coat's own level 5 beats the row's 2
		expect.equal(V.buyItem("Store", "Coat", facts(5, 999, 5)), 300)
		local _, e3 = V.buyItem("Guns", "Rifle", facts(14, 9999, 5))
		expect.equal(e3, "level") -- the long-gun slot opens at 15
		expect.equal(V.buyItem("Guns", "Rifle", facts(15, 9999, 5)), 900)
	end)

	t.test("buying needs the dollars and room in the bag", function()
		local _, e1 = V.buyItem("Store", "Pan", facts(1, 39, 5))
		local _, e2 = V.buyItem("Store", "Pan", facts(1, 40, 0))
		expect.equal(e1, "not enough")
		expect.equal(e2, "bag full")
	end)

	t.test("buying a horse checks coat, level, dollars and stalls", function()
		local _, e1 = V.buyHorse("Horses", "Pinto", facts(1, 999, 3))
		local _, e2 = V.buyHorse("Horses", "Black", facts(4, 999, 3))
		local _, e3 = V.buyHorse("Horses", "Bay", facts(1, 399, 3))
		local _, e4 = V.buyHorse("Horses", "Bay", facts(1, 400, 0))
		local _, e5 = V.buyHorse("Store", "Bay", facts(1, 400, 3))
		expect.equal(e1, "not sold here")
		expect.equal(e2, "level")
		expect.equal(e3, "not enough")
		expect.equal(e4, "stable full")
		expect.equal(e5, "not sold here")
		expect.equal(V.buyHorse("Horses", "Bay", facts(1, 400, 1)), 400)
	end)

	local function craftFacts(level, dollars, room, held)
		return {
			level = level,
			dollars = dollars,
			room = room,
			has = function(key)
				return held[key] or 0
			end,
		}
	end

	t.test("crafting checks the recipe, level, materials, fee and room in that order", function()
		local plenty = { Ore = 10, Gold = 2 }
		local _, e1 = V.craft("Nowhere", "Lamp", craftFacts(1, 999, 5, plenty))
		local _, e2 = V.craft("Store", "Pan", craftFacts(1, 999, 5, plenty))
		local _, e3 = V.craft("Store", "Coat", craftFacts(4, 999, 5, plenty))
		local _, e4 = V.craft("Store", "Lamp", craftFacts(1, 999, 5, { Ore = 2, Gold = 1 }))
		local _, e5 = V.craft("Store", "Lamp", craftFacts(1, 19, 5, plenty))
		local _, e6 = V.craft("Store", "Lamp", craftFacts(1, 20, 0, plenty))
		expect.equal(e1, "unknown vendor")
		expect.equal(e2, "not made here")
		expect.equal(e3, "level") -- the coat's own level 5 beats the recipe's 2
		expect.equal(e4, "materials")
		expect.equal(e5, "not enough")
		expect.equal(e6, "bag full")
		local recipe = V.craft("Store", "Lamp", craftFacts(1, 20, 1, { Ore = 3, Gold = 1 }))
		expect.equal(recipe.fee, 20)
		expect.equal(#recipe.needs, 2)
	end)

	t.test("selling pays only for what the counter buys, cheapest first", function()
		local lines, total = V.quoteSell("Window", { Gold = 2, Ore = 10, Pan = 3, Nothing = 0 })
		expect.equal(#lines, 2)
		expect.equal(lines[1].key, "Ore")
		expect.equal(lines[1].dollars, 20)
		expect.equal(lines[2].key, "Gold")
		expect.equal(lines[2].dollars, 30)
		expect.equal(total, 50)
		local none, zero = V.quoteSell("Guns", { Rifle = 1 })
		expect.equal(#none, 0)
		expect.equal(zero, 0)
		local _, empty = V.quoteSell("Window", { Ore = 0 })
		expect.equal(empty, 0)
	end)

	local BAG = {
		{ serial = "s1", key = "Pan", count = 1 },
		{ serial = "s2", key = "Ore", count = 30 },
		{ serial = "s3", key = "Rifle", count = 1 },
		{ serial = "s4", key = "Ore", count = 5 },
	}
	local VIEW_FACTS = {
		dollars = 120,
		bag = function()
			return BAG
		end,
		owns = function(key)
			return if key == "Coat" then 1 else 0
		end,
		spendable = function(key)
			return if key == "Ore" then 7 else 0
		end,
		horses = function()
			return { { serial = "h1", coat = "Bay" } }
		end,
	}

	t.test("the bag counts by key and the counter prices one", function()
		local counts = V.countBag(BAG)
		expect.equal(counts.Ore, 35)
		expect.equal(counts.Pan, 1)
		expect.equal(V.sellPrice("Window", "Gold"), 15)
		expect.equal(V.sellPrice("Window", "Pan"), nil)
		expect.equal(V.sellPrice("Nowhere", "Pan"), nil)
	end)

	t.test("each counter's screen data lists its stock and what you can sell", function()
		local shop = V.view("Store", VIEW_FACTS)
		expect.equal(shop.shop, "Store")
		expect.equal(shop.dollars, 120)
		expect.equal(#shop.buy, 3)
		expect.equal(shop.buy[2].level, 5) -- the coat's own level
		expect.equal(shop.buy[2].owned, 1)
		-- Every record, what the store buys first: the pan, then ore and the rifle at 0 in bag order.
		expect.equal(#shop.sell, 4)
		expect.equal(shop.sell[1].serial, "s1")
		expect.equal(shop.sell[1].item, "Pan")
		expect.equal(shop.sell[1].price, 10)
		expect.equal(shop.sell[1].value, 10)
		expect.equal(shop.sell[2].serial, "s2")
		expect.equal(shop.sell[2].price, 0)
		expect.equal(shop.sell[3].serial, "s3")
		expect.equal(shop.sell[4].serial, "s4")
		-- What it makes, with what the bag could give of each material.
		expect.equal(#shop.make, 2)
		expect.equal(shop.make[1].item, "Lamp")
		expect.equal(shop.make[1].fee, 20)
		expect.deepEqual(shop.make[1].needs, {
			{ item = "Ore", name = "Ore", count = 3, have = 7 },
			{ item = "Gold", name = "Gold", count = 1, have = 0 },
		})
		expect.equal(shop.make[2].level, 5)
		expect.equal(shop.make[2].owned, 1)

		local guns = V.view("Guns", VIEW_FACTS)
		expect.equal(guns.guns[1].class, "Rifle")
		expect.equal(guns.guns[1].damage, 26)
		expect.equal(guns.guns[1].level, 15)

		local clothes = V.view("Clothes", VIEW_FACTS)
		expect.equal(clothes.outfits[1].owned, true)

		local stables = V.view("Horses", VIEW_FACTS)
		expect.equal(stables.horses[1].horse, "h1")
		expect.equal(#stables.forSale, 2)

		local assay = V.view("Window", VIEW_FACTS)
		expect.equal(assay.ore[1].ore, "Ore")
		expect.equal(assay.ore[1].count, 35)
		expect.equal(assay.ore[1].total, 70)
		expect.equal(assay.ore[2].count, 0)
		expect.equal(assay.grandTotal, 70)

		expect.equal(V.view("Nowhere", VIEW_FACTS), nil)
	end)

	-- The real tables -------------------------------------------------------------------

	local function isPrice(n)
		return type(n) == "number" and n >= 1 and math.floor(n) == n
	end

	t.test("every vendor shows on a screen Shared.Screens has", function()
		for id, vendor in Vendors do
			local spec = Screens.get(vendor.screen)
			expect.truthy(spec ~= nil and spec.group == "screen")
			expect.truthy(id ~= "")
		end
	end)

	t.test("every row sells a real item or coat at a whole price", function()
		for id, vendor in Vendors do
			for _, row in vendor.sells or {} do
				local def = Items[row.item]
				if def == nil or def.retired or not isPrice(row.price) then
					error(`{id} sells '{row.item}' badly`)
				end
			end
			for _, row in vendor.horses or {} do
				if Horse.COATS[row.coat] == nil or not isPrice(row.price) then
					error(`{id} sells horse '{row.coat}' badly`)
				end
			end
			for key, price in vendor.buys or {} do
				if Items[key] == nil or not isPrice(price) then
					error(`{id} buys '{key}' badly`)
				end
			end
		end
	end)

	-- Buy anywhere, sell anywhere: never a profit.
	t.test("nothing sells back for more than it costs", function()
		local cheapest = {}
		for _, vendor in Vendors do
			for _, row in vendor.sells or {} do
				cheapest[row.item] = math.min(cheapest[row.item] or math.huge, row.price)
			end
		end
		for id, vendor in Vendors do
			for key, price in vendor.buys or {} do
				if cheapest[key] and price >= cheapest[key] then
					error(`{id} pays {price} for {key}, which sells for {cheapest[key]}`)
				end
			end
		end
	end)

	-- A craft's fee alone covers the best buy-back, so materials (free from
	-- kills) never turn into more dollars by way of a counter.
	t.test("no craft pays more back than its fee", function()
		for id, vendor in Vendors do
			for _, recipe in vendor.crafts or {} do
				for buyer, other in Vendors do
					local back = other.buys and other.buys[recipe.item]
					if back and back > recipe.fee then
						error(`{id} makes {recipe.item} for {recipe.fee}, {buyer} pays {back} for it`)
					end
				end
			end
		end
	end)

	t.test("every recipe makes and takes real items, in whole counts", function()
		local any = false
		for id, vendor in Vendors do
			for _, recipe in vendor.crafts or {} do
				any = true
				if Items[recipe.item] == nil then
					error(`{id} makes unknown item {recipe.item}`)
				end
				expect.truthy(recipe.fee >= 0 and recipe.fee % 1 == 0)
				expect.truthy(#recipe.needs > 0)
				for _, need in recipe.needs do
					if Items[need.item] == nil then
						error(`{id}'s {recipe.item} needs unknown item {need.item}`)
					end
					expect.truthy(need.count >= 1 and need.count % 1 == 0)
				end
			end
		end
		expect.truthy(any) -- the saddler makes bags
	end)

	t.test("the assay buys only ore and materials", function()
		for key in Vendors.Assay.buys do
			expect.equal(Items[key].kind, "Material")
		end
	end)

	t.test("the intents the counters answer exist on their screens", function()
		for _, intent in { "Shop.Buy", "Shop.Sell", "Gunsmith.Buy", "Tailor.Buy", "Stables.Buy", "Assay.Sell", "Assay.SellAll" } do
			local info = Screens.intent(intent)
			expect.truthy(info ~= nil and not info.clientOnly)
		end
	end)

	-- A Shop counter is a talk with its keeper, who needs a name plate.
	t.test("every Shop counter has a keeper", function()
		for id, vendor in Vendors do
			if vendor.screen == "Shop" then
				local keeper = vendor.keeper
				if keeper == nil or keeper.speaker == "" or keeper.role == "" then
					error(`{id} is a Shop counter with no keeper`)
				end
			end
		end
	end)

	-- The data a counter sends has every field its placeholder's sample has
	-- (Eagles are another feature's).
	t.test("each real counter's data has its screen's fields", function()
		local Vendor = Economy.Vendor
		local none = function()
			return {}
		end
		local zero = function()
			return 0
		end
		local factsAll = { dollars = 0, bag = none, horses = none, owns = zero, spendable = zero }
		for id, vendor in Vendors do
			local data = Vendor.view(id, factsAll)
			expect.truthy(data ~= nil)
			for field in Screens.get(vendor.screen).sample do
				if field ~= "eagles" and data[field] == nil then
					error(`{id}'s data has no '{field}'`)
				end
			end
		end
	end)

	-- Bag space grows with the bag you buy (the user's design).
	t.test("the General Store sells the bags at their own levels", function()
		local Vendor = Economy.Vendor
		for _, key in { "PossiblesBag", "Haversack", "TooledSatchel" } do
			local need = Items[key].level or 1
			if not Vendor.buyItem("GeneralStore", key, facts(need, 99999, 1)) then
				error(`{key} isn't for sale at its own level`)
			end
			if need > 1 then
				expect.equal(select(2, Vendor.buyItem("GeneralStore", key, facts(need - 1, 99999, 1))), "level")
			end
		end
	end)

	t.test("a bag bought at the counter is worn and adds its space", function()
		local Inventory = require(Shared.Inventory)
		local Model = Inventory.Model
		local n = 0
		local function newId()
			n += 1
			return "s" .. n
		end
		local level = Items.Haversack.level
		local listed
		for _, row in Vendors.GeneralStore.sells :: { any } do
			listed = if row.item == "Haversack" then row.price else listed
		end
		local data = Model.new()
		local price = Economy.Vendor.buyItem("GeneralStore", "Haversack", facts(level, listed, Model.roomFor(data, "Haversack")))
		expect.equal(price, listed)
		local bought = Model.grant(data, "Haversack", 1, "shop:GeneralStore", 0, newId) -- as the counter grants it
		expect.equal(bought.placed, 1)
		local before = Model.capacity(data)
		expect.truthy(Model.equip(data, bought.ids[1], level))
		expect.equal(Model.capacity(data), before + Items.Haversack.space)
		local satchel = Model.grant(data, "TooledSatchel", 1, "x", 0, newId)
		local _, err = Model.equip(data, satchel.ids[1], Items.TooledSatchel.level - 1)
		expect.equal(err, "level")
	end)
end
