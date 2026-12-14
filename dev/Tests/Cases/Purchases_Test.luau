-- Tests for ReplicatedStorage.Shared.Economy.Receipts (each Robux receipt
-- granted exactly once, what waits, what's refused for good, a grant that
-- throws, unsent gifts, repair), Economy.Gifting (the regional price rule) and
-- the real Tables.Purchases.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Gifting = require(ReplicatedStorage.Shared.Economy.Gifting)
	local Receipts = require(ReplicatedStorage.Shared.Economy.Receipts)
	local PurchasesTable = require(ReplicatedStorage.Shared.Tables.Purchases)
	local expect = t.expect

	-- A grant that counts its calls and returns ok, err, retry.
	local function granter(ok: boolean, err: string?, retry: boolean?)
		local calls = {}
		return calls, function(product)
			table.insert(calls, product)
			return ok, err, retry
		end
	end

	t.test("a receipt is granted once, however often Roblox sends it", function()
		local book = Receipts.new()
		local calls, grant = granter(true)
		expect.equal(Receipts.process(book, "p1", "Respec", 100, grant), "granted")
		expect.equal(Receipts.process(book, "p1", "Respec", 200, grant), "duplicate")
		expect.equal(Receipts.process(book, "p1", "Respec", 300, grant), "duplicate")
		expect.equal(#calls, 1)
		expect.deepEqual(book.receipts.p1, { product = "Respec", at = 100 })
		expect.equal(Receipts.process(book, "p2", "Respec", 400, grant), "granted")
		expect.equal(#calls, 2)
	end)

	t.test("an unknown product or a passing refusal waits, recording nothing", function()
		local book = Receipts.new()
		local calls, grant = granter(true)
		local outcome, why = Receipts.process(book, "p1", nil, 100, grant)
		expect.equal(outcome, "retry")
		expect.equal(why, "unknown product")
		expect.equal(#calls, 0)
		local _, notYet = granter(false, "not loaded", true)
		expect.equal(Receipts.process(book, "p1", "Respec", 100, notYet), "retry")
		expect.equal(book.receipts.p1, nil)
		expect.equal(Receipts.process(book, "p1", "Respec", 200, grant), "granted") -- the next try goes through
	end)

	t.test("a refusal for good is recorded so it never repeats", function()
		local book = Receipts.new()
		local calls, maxed = granter(false, "maxed")
		local outcome, why = Receipts.process(book, "p1", "VaultExpansion", 100, maxed)
		expect.equal(outcome, "refused")
		expect.equal(why, "maxed")
		expect.equal(book.receipts.p1.refused, "maxed")
		expect.equal(Receipts.process(book, "p1", "VaultExpansion", 200, maxed), "duplicate")
		expect.equal(#calls, 1)
	end)

	t.test("a grant that throws is recorded, so a retry can't give it twice", function()
		local book = Receipts.new()
		local tries = 0
		local function throws()
			tries += 1
			error("the screen push broke")
		end
		local outcome, why = Receipts.process(book, "p1", "Respec", 100, throws :: any)
		expect.equal(outcome, "failed")
		expect.truthy(string.find(why :: string, "screen push", 1, true))
		expect.truthy(book.receipts.p1.failed)
		expect.equal(Receipts.process(book, "p1", "Respec", 200, throws :: any), "duplicate")
		expect.equal(tries, 1)
	end)

	t.test("the history keeps the newest receipts", function()
		local book = Receipts.new()
		local _, grant = granter(true)
		for i = 1, Receipts.RECEIPTS_KEPT + 3 do
			Receipts.process(book, "p" .. i, "Respec", i, grant)
		end
		local count = 0
		for _ in book.receipts do
			count += 1
		end
		expect.equal(count, Receipts.RECEIPTS_KEPT)
		expect.equal(book.receipts.p3, nil)
		expect.truthy(book.receipts.p4)
		expect.truthy(book.receipts["p" .. Receipts.RECEIPTS_KEPT + 3])
	end)

	local function saved()
		return true
	end

	-- What the next server loads: the same book, through repair.
	local function reloaded(book)
		return (Receipts.repair(book))
	end

	-- T47's vault edge: the grant and its record die with a failed save and a
	-- crash, so the save alone says there is still room.
	t.test("a purchase that may still arrive keeps its place through a crash or a hop", function()
		local book = Receipts.new()
		expect.truthy(Receipts.reserve(book, "VaultExpansion", 1, 100, saved))
		local nextServer = reloaded(book)
		local mark, why = Receipts.reserve(nextServer, "VaultExpansion", 1, 200, saved)
		expect.equal(mark, nil)
		expect.equal(why, "busy")
		local _, grant = granter(true)
		expect.equal(Receipts.process(nextServer, "late", "VaultExpansion", 300, grant), "granted")
		expect.equal(nextServer.awaited.VaultExpansion, nil) -- settled in the same save as the grant
	end)

	t.test("only as many are offered at once as would fit", function()
		local book = Receipts.new()
		local first = Receipts.reserve(book, "VaultExpansion", 3, 1, saved)
		local second = Receipts.reserve(book, "VaultExpansion", 3, 2, saved)
		expect.truthy(Receipts.reserve(book, "VaultExpansion", 3, 3, saved))
		expect.equal(select(2, Receipts.reserve(book, "VaultExpansion", 3, 4, saved)), "busy")
		Receipts.unreserve(book, "VaultExpansion", second) -- closed without buying
		expect.deepEqual(book.awaited.VaultExpansion, { first, { at = 3 } })
		local _, grant = granter(true)
		Receipts.process(book, "p1", "VaultExpansion", 5, grant) -- the oldest goes with a receipt
		expect.deepEqual(book.awaited.VaultExpansion, { { at = 3 } })
		Receipts.process(book, "p1", "VaultExpansion", 6, grant) -- a repeat takes nothing
		expect.equal(#book.awaited.VaultExpansion, 1)
	end)

	t.test("a receipt for this visit's prompt takes its mark, not an older unpaid one", function()
		local book = Receipts.new()
		local unpaid = Receipts.reserve(book, "VaultExpansion", 2, 1, saved)
		local open = Receipts.reserve(book, "VaultExpansion", 2, 2, saved)
		local _, grant = granter(true)
		Receipts.process(book, "p1", "VaultExpansion", 3, grant, open)
		expect.equal(#book.awaited.VaultExpansion, 1)
		expect.equal(book.awaited.VaultExpansion[1], unpaid) -- what the grace period clears
	end)

	t.test("nothing is offered if the mark can't be saved", function()
		local book = Receipts.new()
		local mark, why = Receipts.reserve(book, "VaultExpansion", 2, 1, function()
			return false
		end)
		expect.equal(mark, nil)
		expect.equal(why, "couldn't save, try again")
		expect.equal(book.awaited.VaultExpansion, nil)
	end)

	t.test("a save from before gifts in transit and marks loses nothing", function()
		local old = {
			receipts = { a = { product = "Respec", at = 30 } },
			passes = { VaultUnlock = true },
			gifted = { DoubleXp = true },
			credits = { FifthSlot = { count = 2, level = 500 } },
		}
		local book, fixes = Receipts.repair(old)
		expect.equal(#fixes, 0)
		expect.deepEqual(book.receipts, old.receipts)
		expect.deepEqual(book.passes, old.passes)
		expect.deepEqual(book.gifted, old.gifted)
		expect.deepEqual(book.credits, old.credits)
		expect.deepEqual(book.outbox, {})
		expect.deepEqual(book.awaited, {})
	end)

	t.test("repair keeps gifts on their way and marks, dropping what can't be read", function()
		local book, fixes = Receipts.repair({
			outbox = {
				g1 = { pass = "DoubleXp", to = 55, level = 800 },
				g2 = { pass = "FifthSlot", to = -2 }, -- Studio's test players
				g3 = { pass = "FifthSlot", to = "55" },
			},
			awaited = { VaultExpansion = { { at = 9 }, "junk" }, Respec = {} },
		})
		expect.deepEqual(book.outbox, { g1 = { pass = "DoubleXp", to = 55, level = 800 }, g2 = { pass = "FifthSlot", to = -2 } })
		expect.deepEqual(book.awaited, { VaultExpansion = { { at = 9 } } })
		expect.equal(#fixes, 2) -- the parcel and the mark
	end)

	t.test("repair keeps every good receipt and the remembered passes", function()
		local raw = {
			receipts = {
				a = { product = "Respec", at = 30 },
				b = { product = "VaultExpansion", at = 0 / 0, refused = "maxed" },
				bad = { at = 5 },
				[7] = { product = "Respec", at = 1 },
			},
			order = { "a" }, -- an older shape: ignored
			passes = { VaultUnlock = true, FifthSlot = "yes" },
		}
		local book, fixes = Receipts.repair(raw)
		expect.equal(book.receipts.a.at, 30)
		expect.equal(book.receipts.b.at, 0) -- a broken time can't upset the history's order
		expect.equal(book.receipts.b.refused, "maxed")
		expect.equal(book.receipts.bad, nil)
		expect.equal(#fixes, 2)
		expect.deepEqual(book.passes, { VaultUnlock = true })
		expect.equal((book :: any).order, nil)
		expect.deepEqual(Receipts.repair(nil), Receipts.new())
		expect.equal(#select(2, Receipts.repair("junk")), 1)
	end)

	t.test("unsent gifts are counted, keeping the lowest price level paid", function()
		local book = Receipts.new()
		expect.equal(Receipts.credit(book, "DoubleXp"), 0)
		expect.equal(Receipts.takeCredit(book, "DoubleXp"), false)
		Receipts.addCredit(book, "DoubleXp", nil)
		Receipts.addCredit(book, "DoubleXp", 1000)
		Receipts.addCredit(book, "DoubleXp", 600)
		Receipts.addCredit(book, "DoubleXp", 900)
		local count, level = Receipts.credit(book, "DoubleXp")
		expect.equal(count, 4)
		expect.equal(level, 600)
		for _ = 1, 4 do
			expect.truthy(Receipts.takeCredit(book, "DoubleXp"))
		end
		expect.equal(Receipts.takeCredit(book, "DoubleXp"), false)
		expect.equal(book.credits.DoubleXp, nil)
	end)

	t.test("repair keeps gifted passes and unsent gifts", function()
		local book, fixes = Receipts.repair({
			gifted = { DoubleXp = true, StarterPack = 1 },
			credits = {
				DoubleXp = { count = 2, level = 700 },
				StarterPack = { count = 1 },
				FifthSlot = { count = 0 },
				VaultUnlock = "one",
			},
		})
		expect.deepEqual(book.gifted, { DoubleXp = true })
		expect.deepEqual(book.credits, { DoubleXp = { count = 2, level = 700 }, StarterPack = { count = 1 } })
		expect.equal(#fixes, 2)
	end)

	t.test("a gift only goes to someone who'd pay no more than its buyer did", function()
		expect.truthy(Gifting.priceAllows(1000, 1000, 1000))
		expect.truthy(Gifting.priceAllows(1000, nil, 600))
		expect.equal(Gifting.priceAllows(600, nil, 1000), false)
		expect.equal(Gifting.priceAllows(1000, 600, 1000), false) -- bought cheap, sent from a dearer region
		expect.equal(Gifting.priceAllows(600, 1000, 1000), false)
		expect.equal(Gifting.priceAllows(nil, 1000, 1000), false)
		expect.equal(Gifting.priceAllows(1000, 1000, nil), false)
		expect.deepEqual(Gifting.priceLevels({ { UserId = 1, PriceLevel = 600 }, { UserId = "2", PriceLevel = "1000" }, { UserId = 3 } }), { [1] = 600, [2] = 1000 })
		expect.deepEqual(Gifting.priceLevels(nil), {})
	end)

	-- The service asserts the same at boot; this catches it without starting the game.
	t.test("every pass, gift and product has a name and a whole id, none used twice", function()
		local seen = {}
		local function claim(id, key)
			expect.truthy(type(id) == "number" and id >= 0 and id == math.floor(id))
			if id > 0 then
				expect.equal(seen[id], nil)
				seen[id] = key
			end
		end
		-- Passes and developer products are numbered apart on Roblox; gifts are products.
		for key, entry in PurchasesTable.passes do
			expect.truthy(type(entry.name) == "string" and entry.name ~= "")
			claim(entry.id, key)
		end
		table.clear(seen)
		for key, entry in PurchasesTable.products do
			expect.truthy(type(entry.name) == "string" and entry.name ~= "")
			expect.equal(string.find(key, "gift:", 1, true), nil) -- that prefix is the gifts'
			claim(entry.id, key)
		end
		for pass, entry in PurchasesTable.passes do
			claim(entry.giftId, PurchasesTable.giftProduct(pass))
		end
		for _, key in { "VaultUnlock", "FifthSlot", "DoubleXp", "DoubleMastery", "SecondBrandSlot", "StarterPack" } do
			expect.truthy(PurchasesTable.passes[key])
		end
		for _, key in { "VaultExpansion", "Respec" } do
			expect.truthy(PurchasesTable.products[key])
		end
	end)
end
