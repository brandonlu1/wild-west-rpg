-- Tests for Eagles (design p6): the balance that keeps earned and bought
-- apart (spend order, earned-only rolls, no double spending, repair), free
-- income (level-ups, milestones, earning sources), the Eagle shop's table and
-- its Store rows, the packs against Tables.Purchases, Eagles' dashboard
-- reasons, the XP boosts, and TownGrid.floorAt for the saloon round.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Shared = ReplicatedStorage.Shared
	local Economy = require(Shared.Economy)
	local EaglesTable = require(Shared.Tables.Eagles)
	local EagleShopTable = require(Shared.Tables.EagleShop)
	local BoostsTable = require(Shared.Tables.Boosts)
	local Facts = require(Shared.Tables.Facts)
	local Items = require(Shared.Tables.Items)
	local Looks = require(Shared.Tables.Looks)
	local PurchasesTable = require(Shared.Tables.Purchases)
	local TownGrid = require(Shared.Tables.TownGrid)
	local Screens = require(Shared.Screens)
	local Boosts = require(Shared.Progression.Boosts)
	local expect = t.expect

	local EagleBalance, EagleIncome, EagleGoods, Flows =
		Economy.EagleBalance, Economy.EagleIncome, Economy.EagleGoods, Economy.Flows

	local function balanceOf(earned: number, bought: number)
		local data = EagleBalance.new()
		data.earned, data.bought = earned, bought
		return data
	end

	local function keysOf(row: { [string]: any }): string
		local keys = {}
		for key in row do
			table.insert(keys, key)
		end
		table.sort(keys)
		return table.concat(keys, ",")
	end

	-- Balance ----------------------------------------------------------------------

	t.test("a new balance is empty and has paid no level", function()
		local data = EagleBalance.new()
		expect.equal(EagleBalance.total(data), 0)
		expect.equal(data.paidToLevel, 1)
		expect.deepEqual(data.milestones, {})
	end)

	t.test("earned and bought are kept apart and shown as one total", function()
		local data = EagleBalance.new()
		expect.truthy(EagleBalance.add(data, 30, "earned"))
		expect.truthy(EagleBalance.add(data, 100, "bought"))
		expect.equal(data.earned, 30)
		expect.equal(data.bought, 100)
		expect.equal(EagleBalance.total(data), 130)
	end)

	t.test("spending takes bought Eagles first, then earned", function()
		local data = balanceOf(40, 100)
		local split = EagleBalance.spend(data, 120, false)
		expect.deepEqual(split, { earned = 20, bought = 100 })
		expect.equal(data.earned, 20)
		expect.equal(data.bought, 0)
	end)

	t.test("an earned-only spend leaves bought Eagles alone", function()
		local data = balanceOf(150, 500)
		local split = EagleBalance.spend(data, 100, true)
		expect.deepEqual(split, { earned = 100, bought = 0 })
		expect.equal(data.bought, 500)
	end)

	t.test("an earned-only spend says when only bought Eagles would cover it", function()
		local data = balanceOf(50, 500)
		local split, err = EagleBalance.spend(data, 100, true)
		expect.equal(split, nil)
		expect.equal(err, "not enough earned")
		expect.equal(EagleBalance.total(data), 550)
		local _, short = EagleBalance.spend(data, 600, true)
		expect.equal(short, "not enough")
	end)

	t.test("a spend is all or nothing and the same Eagles can't be spent twice", function()
		local data = balanceOf(30, 50)
		expect.truthy(EagleBalance.spend(data, 80, false))
		local split, err = EagleBalance.spend(data, 80, false)
		expect.equal(split, nil)
		expect.equal(err, "not enough")
		expect.equal(EagleBalance.total(data), 0)
	end)

	t.test("amounts must be whole and from 1 up", function()
		local data = balanceOf(100, 100)
		for _, bad in { 0, -5, 1.5, 0 / 0, math.huge, "10" :: any } do
			local ok, err = EagleBalance.add(data, bad, "earned")
			expect.falsy(ok)
			expect.equal(err, "bad amount")
			local split, spendErr = EagleBalance.spend(data, bad, false)
			expect.equal(split, nil)
			expect.equal(spendErr, "bad amount")
		end
		expect.equal(EagleBalance.total(data), 200)
	end)

	t.test("a balance can't pass its bound", function()
		local data = balanceOf(0, EaglesTable.MOST - 10)
		local ok, err = EagleBalance.add(data, 11, "bought")
		expect.falsy(ok)
		expect.equal(err, "full")
		expect.equal(data.bought, EaglesTable.MOST - 10)
	end)

	t.test("a refund puts a charge back where it came from", function()
		local data = balanceOf(40, 100)
		local split = EagleBalance.spend(data, 120, false) :: any
		EagleBalance.refund(data, split)
		expect.equal(data.earned, 40)
		expect.equal(data.bought, 100)
	end)

	t.test("repair keeps good fields, fixes bad ones and keeps paid milestones", function()
		local data, fixes = EagleBalance.repair({
			earned = -3,
			bought = 12.7,
			paidToLevel = "x",
			milestones = { Act1Finished = true, [5] = true, Other = "yes" },
		})
		expect.equal(data.earned, 0)
		expect.equal(data.bought, 12)
		expect.equal(data.paidToLevel, 1)
		expect.deepEqual(data.milestones, { Act1Finished = true })
		expect.truthy(#fixes >= 4)
	end)

	t.test("repair of a missing section is a new balance with nothing to report", function()
		local data, fixes = EagleBalance.repair(nil)
		expect.deepEqual(data, EagleBalance.new())
		expect.equal(#fixes, 0)
	end)

	-- Income -----------------------------------------------------------------------

	t.test("level-ups pay for every level to the cap, once", function()
		local per, cap = EaglesTable.levelUps.eagles, EaglesTable.levelUps.toLevel
		local owed, paidTo = EagleIncome.levelUps(1, 60)
		expect.equal(owed, (cap - 1) * per)
		expect.equal(paidTo, cap)
		expect.equal(owed, 580) -- design p6: 20 a level to 30
		local again = EagleIncome.levelUps(paidTo, 60)
		expect.equal(again, 0)
	end)

	t.test("level-ups pay only levels past the watermark", function()
		local owed, paidTo = EagleIncome.levelUps(5, 7)
		expect.equal(owed, 2 * EaglesTable.levelUps.eagles)
		expect.equal(paidTo, 7)
		local none, same = EagleIncome.levelUps(7, 7)
		expect.equal(none, 0)
		expect.equal(same, 7)
		local lower = EagleIncome.levelUps(7, 3)
		expect.equal(lower, 0)
	end)

	t.test("milestones owed are the held, unpaid milestone facts, in order", function()
		local facts = {
			B = { milestone = true },
			A = { milestone = true },
			C = { milestone = true },
			NotOne = {},
		}
		local held = { A = true, B = true, NotOne = true }
		local owed = EagleIncome.milestonesOwed({ B = true }, function(name)
			return held[name] == true
		end, facts)
		expect.deepEqual(owed, { "A" })
		local all = EagleIncome.milestonesOwed({}, function()
			return true
		end, facts)
		expect.deepEqual(all, { "A", "B", "C" })
	end)

	t.test("the story has at least one milestone fact", function()
		local count = 0
		for _, fact in Facts do
			if fact.milestone then
				count += 1
			end
		end
		expect.truthy(count >= 1)
		expect.truthy(Facts.Act1Finished.milestone)
	end)

	t.test("fixed sources pay their amount and refuse another", function()
		expect.equal(EagleIncome.earning("dailyJob"), EaglesTable.earnings.dailyJob.eagles)
		local amount, err = EagleIncome.earning("dailyJob", 99)
		expect.equal(amount, nil)
		expect.equal(err, "fixed amount")
	end)

	t.test("ranged sources pay a whole amount within their range", function()
		local cache = EaglesTable.earnings.miningCache
		expect.equal(EagleIncome.earning("miningCache", cache.least), cache.least)
		expect.equal(EagleIncome.earning("miningCache", cache.most), cache.most)
		for _, bad in { cache.least - 1, cache.most + 1, 10.5, 0 / 0 } do
			local amount, err = EagleIncome.earning("miningCache", bad)
			expect.equal(amount, nil)
			expect.equal(err, "amount out of range")
		end
		local none, missing = EagleIncome.earning("miningCache")
		expect.equal(none, nil)
		expect.equal(missing, "amount out of range")
	end)

	t.test("an unknown source pays nothing", function()
		local amount, err = EagleIncome.earning("lottery")
		expect.equal(amount, nil)
		expect.equal(err, "unknown source")
	end)

	t.test("every earning source pays whole Eagles from 1 up", function()
		for source, row in EaglesTable.earnings do
			local least = row.eagles or row.least
			local most = row.eagles or row.most
			expect.truthy(EagleBalance.isAmount(least))
			expect.truthy(EagleBalance.isAmount(most))
			expect.truthy(least <= most)
			expect.truthy(EagleIncome.earning(source, if row.eagles then nil else least) ~= nil)
		end
	end)

	-- Packs ------------------------------------------------------------------------

	t.test("every pack is a developer product with a name and buys whole rolls", function()
		local count = 0
		for key, pack in EaglesTable.packs do
			count += 1
			local entry = PurchasesTable.products[key]
			expect.truthy(entry ~= nil)
			expect.truthy(type(entry.name) == "string" and entry.name ~= "")
			expect.truthy(EagleBalance.isAmount(pack.eagles))
			expect.equal(pack.eagles % EaglesTable.ROLL, 0)
		end
		expect.equal(count, 4)
		expect.truthy(EaglesTable.packs[EaglesTable.SMALLEST] ~= nil)
		for _, pack in EaglesTable.packs do
			expect.truthy(pack.eagles >= EaglesTable.packs[EaglesTable.SMALLEST].eagles)
		end
	end)

	-- Shop -------------------------------------------------------------------------

	t.test("the Eagle shop table has no problems", function()
		expect.equal(table.concat(EagleGoods.problems(EagleShopTable), "\n"), "")
	end)

	t.test("the shop's checks catch bad rows", function()
		local bad = {
			{ key = "A", name = "A", eagles = 10, kind = "boost", onSale = true },
			{ key = "A", name = "", eagles = 1.5, kind = "nope", onSale = false },
			{
				key = "Roll",
				name = "Roll",
				eagles = 100,
				kind = "roll",
				onSale = false,
				waitsFor = "x",
				random = true,
				odds = { { outcome = "Common", percent = 50 }, { outcome = "Rare", percent = 40 } },
			},
			{ key = "Plain", name = "Plain", eagles = 5, kind = "boost", onSale = true, odds = { { outcome = "X", percent = 100 } } },
		}
		local problems = table.concat(EagleGoods.problems(bad :: any), "\n")
		local expectedProblems = {
			"A is listed twice",
			"A has no name",
			"A: price must be",
			"A: unknown kind",
			"A isn't on sale",
			"Roll is random: its odds must add to 100 (they add to 90)",
			"Plain has odds but isn't random",
		}
		for _, expected in expectedProblems do
			expect.truthy(string.find(problems, expected, 1, true) ~= nil)
		end
	end)

	t.test("a cosmetic on sale must deliver its untradeable Cosmetic from Items, and only a cosmetic delivers one", function()
		local bad = {
			{ key = "NoItem", name = "NoItem", eagles = 300, kind = "cosmetic", look = "outfit", onSale = true },
			{ key = "Hat", name = "Not the hat's name", eagles = 300, kind = "cosmetic", look = "outfit", item = "BlackStetson", onSale = true },
			{ key = "Gear", name = "Trail Duster", eagles = 300, kind = "cosmetic", look = "outfit", item = "TrailDuster", onSale = true },
			{ key = "Tonic", name = "Tonic", eagles = 50, kind = "boost", item = "BlackStetson", onSale = true },
		}
		local problems = EagleGoods.problems(bad :: any)
		for _, key in { "NoItem", "Hat", "Gear" } do
			expect.truthy(string.find(table.concat(problems, "\n"), `{key}: a cosmetic on sale delivers`, 1, true) ~= nil)
		end
		expect.truthy(table.find(problems, "Tonic: only a cosmetic delivers an item") ~= nil)
		for _, item in EagleShopTable do
			if item.kind == "cosmetic" and item.onSale then
				local def = (Items :: any)[item.item :: string]
				expect.equal(def.kind, "Cosmetic")
				expect.truthy(def.look ~= nil and (Looks :: any)[def.look] ~= nil)
			end
		end
	end)

	t.test("a paid random item shows every outcome's odds", function()
		local roll = EagleGoods.find("BrandRoll") :: any
		expect.truthy(roll.random)
		local label = EagleGoods.label(roll)
		for _, chance in roll.odds do
			expect.truthy(string.find(label, `{chance.outcome} {chance.percent}%`, 1, true) ~= nil)
		end
		expect.equal(EagleGoods.label(EagleGoods.find("XpTonic") :: any), "XP Tonic")
	end)

	t.test("the Robux equivalent is the smallest packs it takes, or ? before the price is known", function()
		expect.equal(EagleGoods.robuxEquivalent(150, 99), 198)
		expect.equal(EagleGoods.robuxEquivalent(100, 99), 99)
		expect.equal(EagleGoods.robuxEquivalent(1300, 99), 1287)
		expect.equal(EagleGoods.robuxEquivalent(150, nil), EagleGoods.UNKNOWN_PRICE)
	end)

	t.test("the Store lists only what's on sale, in the Store tab's shape", function()
		local rows = EagleGoods.storeRows(99)
		local sample = (Screens.get("Store") :: any).sample
		expect.truthy(#rows >= 3)
		for _, row in rows do
			local item = EagleGoods.find(row.item) :: any
			expect.truthy(item.onSale)
			expect.equal(keysOf(row), keysOf(sample.items[1]))
		end
		for _, item in EagleShopTable do
			if not item.onSale then
				for _, row in rows do
					expect.truthy(row.item ~= item.key)
				end
			end
		end
	end)

	t.test("the design's shop items are all rows, and the Respec Token isn't one", function()
		for _, key in { "XpTonic", "RoundOnTheHouse", "BrandSeal", "OwnersEngraving", "BrandRoll", "BrandRoll10" } do
			expect.truthy(EagleGoods.find(key) ~= nil)
		end
		expect.falsy((EagleGoods.find("OwnersEngraving") :: any).onSale) -- the Brand rows follow Tables.BrandRolls (BrandRolls_Test)
		expect.equal(EagleGoods.find("RespecToken"), nil)
		expect.equal(EagleGoods.find(42), nil)
	end)

	t.test("the confirm popup's data matches its sample", function()
		local sample = (Screens.get("PurchaseConfirm") :: any).sample
		expect.equal(keysOf(sample), "after,eagles,item,robux,token")
	end)

	t.test("an offer in the shop's popup is taken once, and only by its own token", function()
		local EagleShop = require(game:GetService("ServerScriptService").Server.Services.Economy.EagleShop)
		local opened, handlers = {}, {}
		EagleShop.init({
			UiBridge = {
				on = function(intent, handler)
					handlers[intent] = handler
				end,
				open = function(_, id, data)
					opened[id] = data
				end,
			},
			Eagles = {
				balance = function()
					return 500
				end,
			},
			Purchases = {
				price = function()
					return 99
				end,
			},
		})
		-- Rows on sale that another service opens, so the shop will start.
		for _, key in { "BrandRoll", "BrandRoll10", "BrandSeal" } do
			if (EagleGoods.find(key) :: any).onSale then
				EagleShop.opens(key, function()
					return true
				end)
			end
		end
		EagleShop.start()

		local player = { Name = "Buyer", UserId = 5 }
		local taken = 0
		EagleShop.offer(player :: any, "Brand Roll", 100, function()
			taken += 1
			return true
		end)
		local popup = opened.PurchaseConfirm
		expect.equal(keysOf(popup), "after,eagles,item,robux,token")
		expect.equal(popup.after, 400)
		expect.equal(popup.robux, 99)
		expect.falsy(handlers["PurchaseConfirm.Yes"](player, { token = "another" }))
		expect.equal(taken, 0)
		expect.truthy(handlers["PurchaseConfirm.Yes"](player, { token = popup.token }))
		expect.falsy(handlers["PurchaseConfirm.Yes"](player, { token = popup.token }))
		expect.equal(taken, 1)
	end)

	-- Dashboard reasons ----------------------------------------------------------------

	t.test("Eagles' reasons are named on the Economy dashboard in Eagles", function()
		local cases = {
			{ Flows.LEVEL_UP, 20, "Source", "Gameplay", "LevelUp" },
			{ Flows.story("Act1Finished"), 50, "Source", "Quest", "Act1Finished" },
			{ Flows.earn("dailyJob"), 15, "Source", "Gameplay", "dailyJob" },
			{ Flows.pack("Pouch"), 100, "Source", "IAP", "Pouch" },
			{ Flows.buy("XpTonic"), -50, "Sink", "Shop", "XpTonic" },
			{ Flows.REFUND, 50, "Source", "Shop", "Refund" },
		}
		for _, case in cases do
			local event = Flows.describe(case[1], case[2], Flows.EAGLES) :: any
			expect.equal(event.currency, Flows.EAGLES)
			expect.equal(event.flow, case[3])
			expect.equal(event.transactionType, case[4])
			expect.equal(event.sku, case[5])
			expect.equal(event.amount, math.abs(case[2]))
		end
		expect.equal((Flows.describe(Flows.KILL, 5, Flows.DOLLARS) :: any).currency, Flows.DOLLARS)
	end)

	-- Boosts -----------------------------------------------------------------------

	t.test("boosts add up: tonic and pass make triple, a round adds a quarter", function()
		expect.equal(Boosts.multiplier({ tonic = false, pass = false, round = false }), 1)
		expect.equal(Boosts.multiplier({ tonic = true, pass = false, round = false }), 2)
		expect.equal(Boosts.multiplier({ tonic = true, pass = true, round = false }), 3)
		expect.equal(Boosts.multiplier({ tonic = false, pass = false, round = true }), 1.25)
		expect.equal(Boosts.multiplier({ tonic = true, pass = true, round = true }), 3.25)
	end)

	t.test("tonics stack up to their cap", function()
		local tonic = BoostsTable.TONIC
		expect.equal(Boosts.addTonic(0), tonic.seconds)
		expect.equal(Boosts.addTonic(-30), tonic.seconds)
		expect.equal(Boosts.addTonic(tonic.mostSeconds - tonic.seconds), tonic.mostSeconds)
		local after, err = Boosts.addTonic(tonic.mostSeconds - tonic.seconds + 1)
		expect.equal(after, nil)
		expect.equal(err, "full")
	end)

	t.test("saved tonic time is repaired into range", function()
		local mostSeconds = BoostsTable.TONIC.mostSeconds
		expect.equal(Boosts.repair({ tonicSeconds = -5 }).tonicSeconds, 0)
		expect.equal(Boosts.repair({ tonicSeconds = mostSeconds * 2 }).tonicSeconds, mostSeconds)
		expect.equal(Boosts.repair({ tonicSeconds = "x" }).tonicSeconds, 0)
		local saved, fixes = Boosts.repair({ tonicSeconds = 120 })
		expect.equal(saved.tonicSeconds, 120)
		expect.equal(#fixes, 0)
		expect.equal(#select(2, Boosts.repair(nil)), 0)
	end)

	t.test("the HUD lists running boosts with whole minutes left, in the Boosts bit's shape", function()
		local sample = (Screens.get("Boosts") :: any).sample
		local rows = Boosts.rows({ tonicSeconds = 61, roundSeconds = 1, pass = true })
		expect.equal(#rows, 3)
		expect.equal(rows[1].minutesLeft, 2)
		expect.equal(rows[2].minutesLeft, "always")
		expect.equal(rows[3].minutesLeft, 1)
		expect.equal(`{rows[1].kind} {rows[2].kind} {rows[3].kind}`, "tonic pass round")
		expect.equal(rows[2].bonus, "2x")
		expect.equal(rows[3].bonus, "+25%")
		for _, row in rows do
			expect.equal(keysOf(row), keysOf(sample.boosts[1]))
		end
		expect.equal(#Boosts.rows({ tonicSeconds = 0, roundSeconds = 0, pass = false }), 0)
	end)

	-- Saloon floors --------------------------------------------------------------------

	t.test("every saloon floor tile is found where it stands, and the street isn't", function()
		local ROOT_ABOVE_FLOOR = 3 -- a character's root over the floor it stands on
		for _, building in BoostsTable.SALOONS do
			local floors = TownGrid.BUILDINGS[building]
			expect.truthy(floors ~= nil)
			for name, floor in floors do
				for _, tile in { { 0, 0 }, { floor.cols - 1, floor.rows - 1 } } do
					local at = TownGrid.tileCentre(building, name, tile[1], tile[2]) + Vector3.new(0, ROOT_ABOVE_FLOOR, 0)
					expect.equal(TownGrid.floorAt(building, at), name)
				end
			end
			local street = TownGrid.PLACE[building] * Vector3.new(0, 4, 0) -- the kit's origin, outside every floor
			expect.equal(TownGrid.floorAt(building, street), nil)
			local roof = TownGrid.tileCentre(building, next(floors) :: string, 0, 0) + Vector3.new(0, 200, 0)
			expect.equal(TownGrid.floorAt(building, roof), nil)
		end
		expect.equal(TownGrid.floorAt("Nowhere", Vector3.zero), nil)
	end)
end
