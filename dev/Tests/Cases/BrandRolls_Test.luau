-- Tests for Brand rolls: the rules (Shared.Brands.Rolls), a statistical check of
-- the odds and pity, and the service (Progression.BrandRolls) against stand-ins
-- for money, saves, the bag and the screens.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local ServerScriptService = game:GetService("ServerScriptService")
	local Workspace = game:GetService("Workspace")

	local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
	local EagleBalance = require(ReplicatedStorage.Shared.Economy.EagleBalance)
	local Mastery = require(ReplicatedStorage.Shared.Brands.Mastery)
	local Odds = require(ReplicatedStorage.Shared.Economy.Odds)
	local Owned = require(ReplicatedStorage.Shared.Brands.Owned)
	local Rolls = require(ReplicatedStorage.Shared.Brands.Rolls)
	local Screens = require(ReplicatedStorage.Shared.Screens)
	local ShopTable = require(ReplicatedStorage.Shared.Tables.EagleShop)
	local Table = require(ReplicatedStorage.Shared.Tables.BrandRolls)
	local BrandRolls = require(ServerScriptService.Server.Services.Progression.BrandRolls)

	local expect = t.expect

	local EPICS = Rolls.brandsOf("Epic")
	local MASTERED_XP = 0
	for level = 1, Brands.MASTERY.maxLevel - 1 do
		MASTERED_XP += Mastery.xpToNext(level)
	end

	-- A seeded generator, so the statistics come out the same every run.
	local function seeded(seed: number): () -> number
		local state = seed
		return function()
			state = (state * 48271) % 2147483647
			return (state - 1) / 2147483646
		end
	end

	local function always(value: number): () -> number
		return function()
			return value
		end
	end

	local function ownAll(xp: number): { [string]: number }
		local owned = {}
		for key in Brands.pool do
			owned[key] = xp
		end
		return owned
	end

	-- Rolls.odds rows name the rarity; chance rows (the table's, a guarantee's) the outcome.
	local function percentsBy(rows)
		local percents = {}
		for _, row in rows do
			percents[row.rarity or row.outcome] = row.percent
		end
		return percents
	end

	local function epicOrBetter(rarity: string): boolean
		return rarity == "Epic" or rarity == "Legendary"
	end

	-- Rules --------------------------------------------------------------------

	t.test("the shop sells rolls only when the switch is on, at the table's odds", function()
		local found = 0
		for _, item in ShopTable do
			if item.key == "BrandRoll" or item.key == "BrandRoll10" or item.key == "BrandSeal" then
				found += 1
				expect.equal(item.onSale, Table.open)
				if item.random then
					expect.equal(item.odds, Table.odds)
				end
			end
		end
		expect.equal(found, 3)
	end)

	t.test("rolls can't open while any Brand in the pool is still unbuilt", function()
		if not Table.open then
			return
		end
		for key, entry in Brands.pool do
			if not entry.playable then
				error(`BrandRolls.open is true but {key} isn't playable`)
			end
		end
	end)

	t.test("the odds are p6's, per Brand they split the rarity's", function()
		local state = Rolls.fresh()
		local percents = percentsBy(Rolls.odds(state))
		expect.equal(percents.Common, 55)
		expect.equal(percents.Rare, 33)
		expect.equal(percents.Epic, 10)
		expect.equal(percents.Legendary, 2)
		local total, rows = 0, Rolls.brandOdds(state, {})
		for _, row in rows do
			total += row.percent
			expect.near(row.percent, percents[row.rarity] / #Rolls.brandsOf(row.rarity))
		end
		expect.near(total, 100)
		local pool = 0
		for _ in Brands.pool do
			pool += 1
		end
		expect.equal(#rows, pool)
	end)

	t.test("the odds shown before a guaranteed roll are that roll's", function()
		local tenth = { rolls = 9, sinceLegendary = 9, tokens = 0 }
		expect.equal(Rolls.untilEpic(tenth), 1)
		local percents = percentsBy(Rolls.odds(tenth))
		expect.equal(percents.Common, 0)
		expect.equal(percents.Rare, 0)
		expect.equal(percents.Epic, 98)
		expect.equal(percents.Legendary, 2)

		local fiftieth = { rolls = 49, sinceLegendary = 49, tokens = 0 }
		expect.equal(Rolls.untilLegendary(fiftieth), 1)
		expect.equal(percentsBy(Rolls.odds(fiftieth)).Legendary, 100)
	end)

	t.test("chances show to four places below their first digit, and none above 0 as 0%", function()
		expect.equal(Odds.percent(55), "55%")
		expect.equal(Odds.percent(100), "100%")
		expect.equal(Odds.percent(0), "0%")
		expect.equal(Odds.percent(55 / 6), "9.1667%")
		expect.equal(Odds.percent(10 / 3), "3.3333%")
		expect.equal(Odds.percent(2 / 3), "0.66667%")
		expect.equal(Odds.percent(110 / 6), "18.333%")
		expect.equal(Odds.percent(0.5), "0.5%")
		expect.equal(Odds.percent(1 / 81000), "0.000012346%")
		expect.equal(Odds.percent(9.999996), "10%")
		for _, bad in { -1, 100.5, 0 / 0, math.huge } do
			expect.throws(function()
				Odds.percent(bad)
			end)
		end
		-- Any chance: the text is within half a unit of the fourth place below its first digit.
		local random = seeded(7)
		for _ = 1, 2000 do
			local value = 10 ^ (random() * 8 - 6) -- 0.000001% to 100%
			local shown = Odds.percent(value)
			local unit = 10 ^ (math.floor(math.log10(value)) - 4)
			expect.truthy(shown ~= "0%")
			expect.truthy(math.abs(tonumber(string.sub(shown, 1, -2)) :: number - value) <= unit / 2 * (1 + 1e-9))
		end
	end)

	t.test("a pack's guaranteed rolls are where the draw puts them, and fall away after a lucky Legendary", function()
		local function pityShown(odds): string?
			local percents = percentsBy(odds)
			if percents.Legendary == 100 then
				return "Legendary"
			end
			return if percents.Common == 0 then "Epic" else nil
		end
		expect.equal(pityShown(Table.odds), nil)
		for rolls = 0, Table.epicEvery - 1 do
			for since = Table.legendaryBy - 12, Table.legendaryBy - 1 do
				local state = { rolls = rolls, sinceLegendary = since, tokens = 0 }
				local guarantees = Rolls.packGuarantees(state, 10)
				local byRoll = {}
				for _, guarantee in guarantees do
					byRoll[guarantee.roll] = guarantee
				end
				-- No luck: only the guarantees give better than Common.
				local unlucky = Rolls.draw(state, {}, 10, always(0))
				for number, result in unlucky do
					local guarantee = byRoll[number]
					expect.equal(result.pity, if guarantee then pityShown(guarantee.odds) else nil)
				end
				-- A Legendary every roll: a later Legendary guarantee falls back to its other odds.
				local lucky = Rolls.draw(state, {}, 10, always(0.999))
				for number, result in lucky do
					local guarantee = byRoll[number]
					local shown = if guarantee == nil then nil elseif number == 1 then guarantee.odds else guarantee.ifLegendarySooner or guarantee.odds
					expect.equal(result.pity, if shown then pityShown(shown) else nil)
				end
			end
		end
	end)

	t.test("a pack holds a free roll only when the popup warns of one", function()
		local random = seeded(11)
		local keys = {}
		for key in Brands.pool do
			table.insert(keys, key)
		end
		table.sort(keys)
		local checked = 0
		for _ = 1, 400 do
			local owned = {}
			for _, key in keys do
				local pick = random()
				if pick < 0.3 then
					owned[key] = MASTERED_XP
				elseif pick < 0.8 then
					owned[key] = math.floor(random() * MASTERED_XP)
				end
			end
			if not Rolls.mayGiveNothing(owned, 10) then
				checked += 1
				local results = Rolls.draw(Rolls.fresh(), owned, 10, random)
				for _, result in results do
					expect.falsy(result.returned)
				end
			end
		end
		expect.truthy(checked > 50) -- not vacuous
		expect.equal(Mastery.FULL_XP, MASTERED_XP)
		expect.truthy(Rolls.mayGiveNothing(ownAll(MASTERED_XP), 10))
	end)

	t.test("the worst luck still gets an Epic every tenth roll and a Legendary by the 50th", function()
		-- A random() of 0 picks the lowest rarity on offer, every time.
		local results, after = Rolls.draw(Rolls.fresh(), {}, 100, always(0))
		for number, result in results do
			local expected = if number % 50 == 0 then "Legendary" elseif number % 10 == 0 then "Epic" else "Common"
			expect.equal(result.rarity, expected)
		end
		expect.equal(results[50].pity, "Legendary")
		expect.equal(results[50].waited, 50)
		expect.equal(results[20].pity, "Epic")
		expect.equal(after.rolls, 100)
		expect.equal(after.sinceLegendary, 0)
	end)

	t.test("drawing changes nothing it was given", function()
		local state, owned = Rolls.fresh(), { Quickhand = 0 }
		Rolls.draw(state, owned, 10, seeded(7))
		expect.equal(state.rolls, 0)
		expect.equal(state.sinceLegendary, 0)
		expect.deepEqual(owned, { Quickhand = 0 })
	end)

	t.test("Brands not owned come first, then unmastered repeats, then nothing is charged", function()
		local commons = Rolls.brandsOf("Common")
		local owned = {}
		for index, key in commons do
			if index > 1 then
				owned[key] = 0
			end
		end
		local first = Rolls.draw(Rolls.fresh(), owned, 2, always(0))
		expect.equal(first[1].key, commons[1])
		expect.truthy(first[1].isNew)
		-- Owned now, so the next is a repeat that gives mastery.
		expect.falsy(first[2].isNew)
		expect.equal(first[2].mastery, Table.repeatMasteryXp)

		for _, key in commons do
			owned[key] = MASTERED_XP
		end
		owned[commons[3]] = 0
		local repeated = Rolls.draw(Rolls.fresh(), owned, 1, always(0))[1]
		expect.equal(repeated.key, commons[3])
		expect.equal(repeated.mastery, Table.repeatMasteryXp)

		local spent = Rolls.draw(Rolls.fresh(), ownAll(MASTERED_XP), 1, always(0))[1]
		expect.truthy(spent.returned)
		expect.falsy(spent.mastery)
	end)

	t.test("a free roll brings no guarantee closer, but uses up one it lands on", function()
		local full = ownAll(MASTERED_XP)
		local free, after = Rolls.draw({ rolls = 3, sinceLegendary = 3, tokens = 0 }, full, 5, always(0))
		expect.truthy(free[5].returned)
		expect.equal(after.rolls, 3)
		expect.equal(after.sinceLegendary, 3)
		local _, tenth = Rolls.draw({ rolls = 9, sinceLegendary = 9, tokens = 0 }, full, 1, always(0))
		expect.equal(tenth.rolls, 10)
		local _, fiftieth = Rolls.draw({ rolls = 49, sinceLegendary = 49, tokens = 0 }, full, 1, always(0))
		expect.equal(fiftieth.sinceLegendary, 0)
	end)

	t.test("saved counters survive a reload, and broken ones are repaired in the player's favour", function()
		local kept, fixes = Rolls.repair({ rolls = 37, sinceLegendary = 12, tokens = 2 })
		expect.equal(#fixes, 0)
		expect.deepEqual(kept, { rolls = 37, sinceLegendary = 12, tokens = 2 })

		local mended, problems = Rolls.repair({ rolls = -1, sinceLegendary = 400, tokens = 1.5 })
		expect.equal(mended.rolls, 0)
		expect.equal(mended.tokens, 1)
		expect.equal(Rolls.untilLegendary(mended), 1)
		expect.truthy(#problems >= 3)
		expect.deepEqual((Rolls.repair(nil)), Rolls.fresh())
	end)

	-- Statistics ---------------------------------------------------------------

	t.test("200,000 rolls match the odds, and pity never fails", function()
		-- Short batches from nothing owned, so no rarity is ever mastered and every roll counts.
		local BATCHES, BATCH = 2000, 100
		local random = seeded(1879)
		local state = Rolls.fresh()
		local ordinary, ordinaryCount = {}, 0
		local legendaries, waited, longest, number = 0, 0, 0, 0
		for _ = 1, BATCHES do
			local results, after = Rolls.draw(state, {}, BATCH, random)
			state = after
			for _, result in results do
				number += 1
				if result.pity == nil then
					ordinary[result.rarity] = (ordinary[result.rarity] or 0) + 1
					ordinaryCount += 1
				end
				if number % Table.epicEvery == 0 and not epicOrBetter(result.rarity) then
					error(`roll {number} should have been Epic or better, was {result.rarity}`)
				end
				if result.waited then
					legendaries += 1
					waited += result.waited
					longest = math.max(longest, result.waited)
				end
			end
		end
		expect.near(ordinary.Common / ordinaryCount * 100, 55, 0.5)
		expect.near(ordinary.Rare / ordinaryCount * 100, 33, 0.5)
		expect.near(ordinary.Epic / ordinaryCount * 100, 10, 0.3)
		expect.near(ordinary.Legendary / ordinaryCount * 100, 2, 0.15)
		expect.equal(longest, Table.legendaryBy)
		expect.near(waited / legendaries, 31.8, 0.6) -- p6's "31.8 rolls on average"
	end)

	t.test("what a roll gives matches the per-Brand odds shown for it", function()
		local SAMPLES = 100000
		local owned = { Quickhand = 0, Thunderclap = 0 }
		local state = Rolls.fresh()
		local random = seeded(42)
		local seen = {}
		for _ = 1, SAMPLES do
			local result = Rolls.draw(state, owned, 1, random)[1]
			seen[result.key] = (seen[result.key] or 0) + 1
		end
		for _, row in Rolls.brandOdds(state, owned) do
			expect.near((seen[row.key] or 0) / SAMPLES * 100, row.percent, 0.4)
		end
	end)

	-- Service ------------------------------------------------------------------

	local saves, restricted, screens, events, handlers, loadedHooks, sold, offers

	local function newPlayer(name: string, eagles: { earned: number?, bought: number? }?)
		local player = { Name = name, UserId = #name, Parent = game }
		local save = {
			eagles = EagleBalance.new(),
			brands = Owned.fresh(),
			rolls = Rolls.fresh(),
			shards = 0,
		}
		save.eagles.earned = eagles and eagles.earned or 0
		save.eagles.bought = eagles and eagles.bought or 0
		saves[player] = save
		return player, save
	end

	-- A fresh server with the switch opened the Studio way.
	local function server()
		saves, restricted, screens, events, handlers, loadedHooks, sold, offers = {}, {}, {}, {}, {}, {}, {}, {}
		local registry = {
			Saves = {
				get = function(player)
					return saves[player]
				end,
				dirty = function() end,
				section = function() end,
				onLoaded = function(fn)
					table.insert(loadedHooks, fn)
				end,
			},
			Eagles = {
				balance = function(player)
					return EagleBalance.total(saves[player].eagles)
				end,
				canAfford = function(player, amount, random)
					local split, err = EagleBalance.quote(saves[player].eagles, amount, random == true and restricted[player] == true)
					return split ~= nil, err
				end,
				charge = function(player, amount, _, random)
					return EagleBalance.spend(saves[player].eagles, amount, random == true and restricted[player] == true)
				end,
			},
			EagleShop = {
				opens = function(key)
					table.insert(sold, key)
				end,
				offer = function(player, label, eagles, take)
					offers[player] = { label = label, eagles = eagles, take = take }
				end,
			},
			OwnedBrands = {
				ownedXp = function(player)
					local save = saves[player]
					if save == nil then
						return nil
					end
					local xp = {}
					for key, entry in save.brands.owned do
						xp[key] = entry.xp
					end
					return xp
				end,
				current = function(player)
					return Owned.carried(saves[player].brands, 1)
				end,
				grant = function(player, key)
					return true, Owned.grant(saves[player].brands, key)
				end,
				addRepeatMastery = function(player, key, xp)
					return Owned.addXp(saves[player].brands, key, xp) ~= nil
				end,
			},
			Inventory = {
				bagCount = function(player)
					return saves[player].shards
				end,
				take = function(player, _, count)
					if saves[player].shards < count then
						return false, "not enough"
					end
					saves[player].shards -= count
					return true
				end,
			},
			UiBridge = {
				on = function(intent, handler)
					local info = Screens.intent(intent)
					assert(info and not info.clientOnly, `no screen button asks the server for '{intent}'`)
					handlers[intent] = handler
				end,
				open = function(_, id, data)
					screens[id] = data
				end,
				set = function(_, id, data)
					screens[id] = data
				end,
				toast = function(_, text)
					screens.toast = text
				end,
			},
			Metrics = {
				custom = function(_, name, value)
					events[name] = (events[name] or 0) + (value or 1)
				end,
			},
		}
		BrandRolls.init(registry)
		BrandRolls.start()
	end

	local function withOpenRolls(fn)
		Workspace:SetAttribute("DevBrandRolls", true)
		server()
		local ok, err = pcall(fn)
		Workspace:SetAttribute("DevBrandRolls", nil)
		if not ok then
			error(err, 0)
		end
	end

	local function ask(intent: string, player, payload)
		return handlers[intent](player, payload or {})
	end

	-- A press, saying yes to the shop's popup if it asks.
	local function press(intent: string, player, payload)
		local ok, why = ask(intent, player, payload)
		local offer = offers[player]
		if ok and offer then
			offers[player] = nil
			return offer.take()
		end
		return ok, why
	end

	local function ownedCount(save): number
		local count = 0
		for _ in save.brands.owned do
			count += 1
		end
		return count
	end

	local function masterEverything(save)
		for key in Brands.pool do
			save.brands.owned[key] = { xp = MASTERED_XP }
		end
	end

	t.test("shut: the screen shows the odds but nothing is rolled or charged", function()
		if Table.open then
			return
		end
		server()
		local player, save = newPlayer("Shut", { bought = 5000 })
		expect.truthy(press("Store.OpenBrandRoll", player))
		expect.equal(#screens.BrandRoll.odds, 4)
		for _, intent in { "BrandRoll.Roll", "BrandRoll.Roll10", "BrandRoll.UseToken", "BrandRoll.Reroll" } do
			expect.falsy(press(intent, player))
		end
		expect.falsy(press("BrandSeal.Buy", player, { brand = EPICS[1] }))
		expect.equal(save.eagles.bought, 5000)
		expect.equal(ownedCount(save), 0)
		expect.equal(#sold, 0)
	end)

	t.test("a roll charges, counts and grants in one step, and reports it", function()
		withOpenRolls(function()
			local player, save = newPlayer("Roller", { bought = 250 })
			expect.truthy(press("BrandRoll.Roll", player))
			expect.equal(save.eagles.bought, 150)
			expect.equal(save.rolls.rolls, 1)
			expect.equal(ownedCount(save), 1)
			expect.truthy(screens.BrandReveal.text)
			expect.equal(screens.BrandRoll.eagles, 150)
			local rarities = (events.BrandRollCommon or 0) + (events.BrandRollRare or 0) + (events.BrandRollEpic or 0) + (events.BrandRollLegendary or 0)
			expect.equal(rarities, 1)
		end)
	end)

	t.test("the screens get every value and button argument they show", function()
		withOpenRolls(function()
			local player = newPlayer("Screens", { bought = 1400 })
			expect.truthy(press("BrandSeal.Buy", player, { brand = EPICS[1] })) -- first, while it can't be owned
			expect.truthy(press("BrandRoll.Roll", player))
			for _, id in { "BrandRoll", "BrandSeal" } do
				local data = screens[id]
				for _, block in Screens.get(id).blocks do
					if block.kind == "stat" or block.kind == "list" then
						expect.truthy(data[block.key] ~= nil)
					end
					if block.kind ~= "list" then
						continue
					end
					expect.truthy(#data[block.key] > 0)
					for _, row in data[block.key] do
						for _, column in block.show do
							expect.truthy(row[column] ~= nil)
						end
						for _, action in block.actions or {} do
							for name in action.args or {} do
								expect.truthy(row[name] ~= nil)
							end
						end
					end
				end
			end
		end)
	end)

	t.test("a press sent twice pays once", function()
		withOpenRolls(function()
			local player, save = newPlayer("Twice", { bought = 1000 })
			expect.truthy(press("BrandRoll.Roll", player))
			local ok = press("BrandRoll.Roll", player)
			expect.falsy(ok)
			expect.equal(save.eagles.bought, 900)
			expect.equal(save.rolls.rolls, 1)
		end)
	end)

	t.test("ten rolls cost 1,000 and hold an Epic or better", function()
		withOpenRolls(function()
			local player, save = newPlayer("Ten", { earned = 1000 })
			expect.truthy(press("BrandRoll.Roll10", player))
			expect.equal(save.eagles.earned, 0)
			expect.equal(save.rolls.rolls, 10)
			local repeats = 0
			for _, entry in save.brands.owned do
				repeats += entry.xp / Table.repeatMasteryXp
			end
			expect.equal(ownedCount(save) + repeats, 10) -- every roll gave a Brand or mastery
			expect.truthy((events.BrandRollEpic or 0) + (events.BrandRollLegendary or 0) >= 1)
			expect.equal(events.BrandPityEpic, 1)
			expect.truthy(screens.toast)
		end)
	end)

	t.test("too few Eagles, tokens or shards: nothing happens", function()
		withOpenRolls(function()
			local player, save = newPlayer("Poor", { bought = 99 })
			for _, intent in { "BrandRoll.Roll", "BrandRoll.Roll10", "BrandRoll.UseToken", "BrandRoll.Reroll" } do
				local ok, why = press(intent, player)
				expect.falsy(ok)
				expect.truthy(why)
			end
			expect.equal(save.eagles.bought, 99)
			expect.equal(save.rolls.rolls, 0)
			expect.equal(ownedCount(save), 0)
		end)
	end)

	t.test("where paid random items are restricted, rolls take earned Eagles only", function()
		withOpenRolls(function()
			local bought, boughtSave = newPlayer("Restricted", { earned = 99, bought = 5000 })
			restricted[bought] = true
			expect.falsy(press("BrandRoll.Roll", bought))
			expect.equal(boughtSave.eagles.bought, 5000)

			local earned, earnedSave = newPlayer("RestrictedEarner", { earned = 100, bought = 5000 })
			restricted[earned] = true
			expect.truthy(press("BrandRoll.Roll", earned))
			expect.equal(earnedSave.eagles.earned, 0)
			expect.equal(earnedSave.eagles.bought, 5000)
		end)
	end)

	t.test("a token pays for a roll", function()
		withOpenRolls(function()
			local player, save = newPlayer("Token", { bought = 500 })
			expect.truthy(BrandRolls.grantTokens(player, 2))
			expect.truthy(press("BrandRoll.UseToken", player))
			expect.equal(save.rolls.tokens, 1)
			expect.equal(save.rolls.rolls, 1)
			expect.equal(save.eagles.bought, 500)
		end)
	end)

	t.test("a starsteel reroll takes five shards and counts toward pity", function()
		withOpenRolls(function()
			local player, save = newPlayer("Smith")
			save.shards = Table.rerollCost + 2
			save.rolls.sinceLegendary = 49
			expect.truthy(press("BrandRoll.Reroll", player))
			expect.equal(save.shards, 2)
			expect.equal(save.rolls.sinceLegendary, 0)
			expect.equal(events.BrandPityLegendary, 1)
			expect.equal(events.BrandLegendaryAfter, 50)
		end)
	end)

	t.test("a roll with nothing left to give is not paid for or counted as a token or reroll", function()
		withOpenRolls(function()
			local eagles, eaglesSave = newPlayer("Full", { bought = 100 })
			masterEverything(eaglesSave)
			expect.truthy(press("BrandRoll.Roll", eagles))
			expect.equal(eaglesSave.eagles.bought, 100)
			expect.equal(eaglesSave.rolls.rolls, 0)

			local token, tokenSave = newPlayer("FullToken")
			masterEverything(tokenSave)
			tokenSave.rolls.tokens = 1
			expect.truthy(press("BrandRoll.UseToken", token))
			expect.equal(tokenSave.rolls.tokens, 1)

			local smith, smithSave = newPlayer("FullSmith")
			masterEverything(smithSave)
			smithSave.shards = Table.rerollCost
			expect.truthy(press("BrandRoll.Reroll", smith))
			expect.equal(smithSave.shards, Table.rerollCost)
			expect.equal(events.BrandToken, nil)
			expect.equal(events.BrandReroll, nil)
		end)
	end)

	t.test("ten rolls are charged only for the ones that give something", function()
		withOpenRolls(function()
			local player, save = newPlayer("Partly", { bought = 1000 })
			masterEverything(save)
			-- Only Epics and Legendaries have mastery left, and the next roll is guaranteed one.
			for _, rarity in { "Epic", "Legendary" } do
				for _, key in Rolls.brandsOf(rarity) do
					save.brands.owned[key].xp = 0
				end
			end
			save.rolls.rolls = 9
			expect.truthy(press("BrandRoll.Roll10", player))
			local returned = events.BrandRollReturned or 0
			expect.truthy(returned > 0 and returned < 10)
			expect.equal(save.eagles.bought, 1000 - 100 * (10 - returned))
		end)
	end)

	t.test("an Eagle roll asks first, with that roll's own odds, and takes nothing until Yes", function()
		withOpenRolls(function()
			local player, save = newPlayer("Asker", { bought = 1000 })
			save.rolls.rolls = 9 -- the next one is guaranteed Epic or better
			expect.truthy(ask("BrandRoll.Roll", player))
			expect.equal(offers[player].label, "Brand Roll (Epic 98%, Legendary 2%)")
			expect.equal(offers[player].eagles, 100)
			expect.equal(save.eagles.bought, 1000)
			expect.equal(save.rolls.rolls, 9)
		end)
	end)

	t.test("the x10 popup shows each roll's true odds: its guarantees, then the rest", function()
		local OTHERS = "other rolls: Common 55%, Rare 33%, Epic 10%, Legendary 2%"
		withOpenRolls(function()
			local player, save = newPlayer("Pack", { bought = 1000 })
			save.rolls = { rolls = 6, sinceLegendary = 6, tokens = 0 }
			expect.truthy(ask("BrandRoll.Roll10", player))
			expect.equal(offers[player].label, `Brand Roll x10 (roll 4: Epic 98%, Legendary 2%; {OTHERS})`)

			save.rolls = { rolls = 0, sinceLegendary = 42, tokens = 0 }
			expect.truthy(ask("BrandRoll.Roll10", player))
			expect.equal(
				offers[player].label,
				`Brand Roll x10 (roll 8: Legendary 100%, or Common 55%, Rare 33%, Epic 10%, Legendary 2% if a Legendary comes sooner; roll 10: Epic 98%, Legendary 2%; {OTHERS})`
			)

			save.rolls = { rolls = 5, sinceLegendary = 45, tokens = 0 }
			expect.truthy(ask("BrandRoll.Roll10", player))
			expect.equal(
				offers[player].label,
				`Brand Roll x10 (roll 5: Legendary 100%, or Epic 98%, Legendary 2% if a Legendary comes sooner; {OTHERS})`
			)
			expect.equal(save.eagles.bought, 1000)

			-- Every Common owned: none can run out within ten yet, so no warning.
			local commons = Rolls.brandsOf("Common")
			for _, key in commons do
				save.brands.owned[key] = { xp = 0 }
			end
			save.rolls = { rolls = 6, sinceLegendary = 6, tokens = 0 }
			expect.truthy(ask("BrandRoll.Roll10", player))
			expect.equal(offers[player].label, `Brand Roll x10 (roll 4: Epic 98%, Legendary 2%; {OTHERS})`)

			-- One repeat from every Common mastered: a later Common roll could be free.
			for _, key in commons do
				save.brands.owned[key] = { xp = MASTERED_XP }
			end
			save.brands.owned[commons[1]] = { xp = MASTERED_XP - Table.repeatMasteryXp }
			expect.truthy(ask("BrandRoll.Roll10", player))
			expect.equal(
				offers[player].label,
				`Brand Roll x10 (roll 4: Epic 98%, Legendary 2%; {OTHERS}; a free roll (nothing to give) before a guarantee moves it one roll later)`
			)
		end)
	end)

	t.test("a popup is refused once a free Legendary has reset the count it showed", function()
		withOpenRolls(function()
			local player, save = newPlayer("Reset", { bought = 1000 })
			save.rolls = { rolls = 5, sinceLegendary = 45, tokens = 0 }
			expect.truthy(ask("BrandRoll.Roll10", player))
			local offer = offers[player]
			save.rolls.sinceLegendary = 0 -- a free roll gave a mastered Legendary: not counted, but it resets
			expect.falsy(offer.take())
			expect.equal(save.eagles.bought, 1000)
			expect.equal(save.rolls.rolls, 5)
		end)
	end)

	t.test("the screen rounds each Brand's chance the way Roblox allows, and says so", function()
		withOpenRolls(function()
			local player = newPlayer("Rounded")
			expect.truthy(press("Store.OpenBrandRoll", player))
			local usual = percentsBy(Table.odds)
			for _, row in screens.BrandRoll.brands do
				expect.equal(row.chance, Odds.percent(usual[row.rarity] / #Rolls.brandsOf(row.rarity)))
			end
			local notes = {}
			for _, block in (Screens.get("BrandRoll") :: any).blocks do
				if block.kind == "note" then
					notes[block.text] = true
				end
			end
			expect.truthy(notes[Odds.ROUNDED])
		end)
	end)

	t.test("a popup whose odds are out of date is refused", function()
		withOpenRolls(function()
			local player, save = newPlayer("Stale", { bought = 1000 })
			save.rolls = { rolls = 9, sinceLegendary = 9, tokens = 1 }
			expect.truthy(ask("BrandRoll.Roll", player))
			local offer = offers[player]
			expect.truthy(ask("BrandRoll.UseToken", player)) -- takes the guaranteed roll
			expect.falsy(offer.take())
			expect.equal(save.eagles.bought, 1000)
			expect.equal(save.rolls.rolls, 10)
		end)
	end)

	t.test("the Seal sells a chosen Epic once, for any Eagles", function()
		withOpenRolls(function()
			local player, save = newPlayer("Seal", { bought = 3000 })
			restricted[player] = true -- not a random item, so bought Eagles count
			expect.truthy(press("BrandSeal.Buy", player, { brand = EPICS[1] }))
			expect.equal(save.eagles.bought, 1700)
			expect.truthy(save.brands.owned[EPICS[1]])
			expect.equal(#screens.BrandSeal.epics, #EPICS - 1)
			expect.falsy(press("BrandSeal.Buy", player, { brand = EPICS[1] }))
			expect.falsy(press("BrandSeal.Buy", player, { brand = "DustDevil" }))
			expect.falsy(press("BrandSeal.Buy", player, { brand = "Nothing" }))
			expect.equal(save.eagles.bought, 1700)
			expect.equal(save.rolls.rolls, 0)
			expect.truthy(press("BrandSeal.Buy", player, { brand = EPICS[2] }))
			local ok, why = press("BrandSeal.Buy", player, { brand = EPICS[3] })
			expect.falsy(ok)
			expect.equal(why, "Not enough Eagles.")
		end)
	end)

	t.test("leaving keeps the whole roll or none of it, and pity carries to the next server", function()
		withOpenRolls(function()
			local player, save = newPlayer("Hopper", { bought = 1000 })
			save.rolls = { rolls = 8, sinceLegendary = 8, tokens = 0 }
			expect.truthy(press("BrandRoll.Roll", player))
			-- What a release writes: the one save, with the charge, the Brand and the counters.
			local written = {
				eagles = table.clone(save.eagles),
				brands = Owned.repair(save.brands),
				rolls = table.clone(save.rolls),
				shards = 0,
			}
			expect.equal(written.eagles.bought, 900)
			expect.equal(written.rolls.rolls, 9)
			expect.equal(ownedCount(written), 1)

			saves[player] = nil -- gone: a press arriving now does nothing
			expect.falsy(press("BrandRoll.Roll", player))
			expect.equal(save.eagles.bought, 900)

			server()
			local back = { Name = "Hopper", UserId = 6, Parent = game }
			saves[back] = written
			for _, hook in loadedHooks do
				hook(back, written)
			end
			expect.truthy(press("Store.OpenBrandRoll", back))
			expect.equal(screens.BrandRoll.untilEpic, 1)
			expect.equal(screens.BrandRoll.sinceLegendary, written.rolls.sinceLegendary) -- 9, or 0 if that was one
			expect.truthy(press("BrandRoll.Roll", back))
			expect.truthy((events.BrandRollEpic or 0) + (events.BrandRollLegendary or 0) == 1)
		end)
	end)
end
