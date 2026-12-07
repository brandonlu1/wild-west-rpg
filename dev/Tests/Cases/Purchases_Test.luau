-- Tests for ReplicatedStorage.Shared.Economy.Receipts (each Robux receipt
-- granted exactly once, what waits and what's refused for good, the
-- remembered pass answers, repair) and the real Tables.Purchases.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Receipts = require(ReplicatedStorage.Shared.Economy.Receipts)
	local PurchasesTable = require(ReplicatedStorage.Shared.Tables.Purchases)
	local expect = t.expect

	-- A grant that counts its calls and answers with `answer`.
	local function granter(ok: boolean, err: string?)
		local calls = {}
		return calls, function(product)
			table.insert(calls, product)
			return ok, err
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
		local _, notLoaded = granter(false, "not loaded")
		expect.equal(Receipts.process(book, "p1", "Respec", 100, notLoaded), "retry")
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

	t.test("the history keeps the newest receipts", function()
		local book = Receipts.new()
		local _, grant = granter(true)
		for i = 1, Receipts.RECEIPTS_KEPT + 3 do
			Receipts.process(book, "p" .. i, "Respec", i, grant)
		end
		expect.equal(#book.order, Receipts.RECEIPTS_KEPT)
		expect.equal(book.receipts.p1, nil)
		expect.equal(book.order[1], "p4")
		expect.truthy(book.receipts["p" .. Receipts.RECEIPTS_KEPT + 3])
	end)

	t.test("pass answers are remembered for when Roblox can't be asked", function()
		local book = Receipts.new()
		expect.falsy(Receipts.lastKnownPass(book, "VaultUnlock"))
		Receipts.rememberPass(book, "VaultUnlock", true)
		expect.truthy(Receipts.lastKnownPass(book, "VaultUnlock"))
		Receipts.rememberPass(book, "VaultUnlock", false) -- a refund
		expect.falsy(Receipts.lastKnownPass(book, "VaultUnlock"))
	end)

	t.test("repair keeps every good receipt and puts the order right", function()
		local raw = {
			receipts = {
				a = { product = "Respec", at = 30 },
				b = { product = "VaultExpansion", at = 10, refused = "maxed" },
				c = { product = "Respec", at = 20 },
				bad = { at = 5 },
				[7] = { product = "Respec", at = 1 },
			},
			order = { "a", "ghost", "a" }, -- b and c missing, a twice, one unknown
			passes = { VaultUnlock = true, FifthSlot = "yes" },
		}
		local book, fixes = Receipts.repair(raw)
		expect.deepEqual(book.order, { "b", "c", "a" })
		expect.equal(book.receipts.b.refused, "maxed")
		expect.equal(book.receipts.bad, nil)
		expect.equal(#fixes, 2)
		expect.deepEqual(book.passes, { VaultUnlock = true })
		expect.deepEqual(Receipts.repair(nil), Receipts.new())
		expect.equal(#select(2, Receipts.repair("junk")), 1)
	end)

	t.test("every pass and product has a whole id, none used twice", function()
		local seen = {}
		for _, group in { PurchasesTable.passes, PurchasesTable.products } do
			for key, entry in group do
				expect.truthy(type(entry.id) == "number" and entry.id >= 0 and entry.id == math.floor(entry.id))
				if entry.id > 0 then
					expect.equal(seen[entry.id], nil)
					seen[entry.id] = key
				end
			end
		end
		for _, key in { "VaultUnlock", "FifthSlot" } do
			expect.truthy(PurchasesTable.passes[key])
		end
		for _, key in { "VaultExpansion", "Respec" } do
			expect.truthy(PurchasesTable.products[key])
		end
	end)
end
