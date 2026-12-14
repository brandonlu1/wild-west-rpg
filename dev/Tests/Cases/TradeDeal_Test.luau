-- Tests for ReplicatedStorage.Shared.Trading.Deal: two offers, two
-- confirmations and the 3-second lock; any change resets both (design p9).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Deal = require(ReplicatedStorage.Shared.Trading.Deal)
	local Rules = require(ReplicatedStorage.Shared.Trading.Rules)
	local expect = t.expect

	local function line(serial, count)
		return { serial = serial, key = "LuckyHorseshoe", count = count or 1 }
	end

	-- A deal with one item on each side.
	local function offered()
		local deal = Deal.new("d1", 0)
		Deal.add(deal, 1, line("a1"), 0)
		Deal.add(deal, 2, line("b1"), 0)
		return deal
	end

	t.test("both confirming starts the lock; it runs out after LOCK_SECONDS", function()
		local deal = offered()
		expect.truthy(Deal.confirm(deal, 1, deal.rev, 10))
		expect.equal(deal.lockEnds, nil)
		expect.truthy(Deal.confirm(deal, 2, deal.rev, 11))
		expect.equal(deal.lockEnds, 11 + Rules.LOCK_SECONDS)
		expect.falsy(Deal.due(deal, 11 + Rules.LOCK_SECONDS - 0.1))
		expect.truthy(Deal.due(deal, 11 + Rules.LOCK_SECONDS))
	end)

	-- Any change to either offer clears both confirmations and the lock.
	t.test("a change resets both confirmations and the lock", function()
		for _, change in {
			function(deal)
				return Deal.add(deal, 2, line("b2"), 12)
			end,
			function(deal)
				return Deal.remove(deal, 1, "a1", 12)
			end,
			function(deal)
				return Deal.refresh(deal, 2, { b1 = { key = "LuckyHorseshoe", count = 4 } }, 12)
			end,
		} do
			local deal = offered()
			Deal.confirm(deal, 1, deal.rev, 10)
			Deal.confirm(deal, 2, deal.rev, 10)
			local rev = deal.rev
			expect.truthy(change(deal))
			expect.equal(deal.rev, rev + 1)
			expect.falsy(deal.confirmed[1])
			expect.falsy(deal.confirmed[2])
			expect.equal(deal.lockEnds, nil)
			expect.falsy(Deal.due(deal, 100))
		end
	end)

	-- A confirm pressed on a screen drawn before a change can't count.
	t.test("a confirm for older offers is refused", function()
		local deal = offered()
		local seen = deal.rev
		Deal.add(deal, 2, line("b2"), 1)
		local ok, code = Deal.confirm(deal, 1, seen, 2)
		expect.falsy(ok)
		expect.equal(code, "changed")
		expect.falsy(deal.confirmed[1])
	end)

	t.test("an empty trade can't be confirmed", function()
		local deal = Deal.new("d", 0)
		local ok, code = Deal.confirm(deal, 1, deal.rev, 0)
		expect.falsy(ok)
		expect.equal(code, "empty")
	end)

	-- One side may give and the other give nothing (a gift).
	t.test("a one-sided trade can be confirmed", function()
		local deal = Deal.new("d", 0)
		Deal.add(deal, 1, line("a1"), 0)
		expect.truthy(Deal.confirm(deal, 1, deal.rev, 0))
		expect.truthy(Deal.confirm(deal, 2, deal.rev, 0))
	end)

	t.test("offers are bounded and a serial goes in once", function()
		local deal = Deal.new("d", 0)
		for i = 1, Rules.MOST_PER_SIDE do
			expect.truthy(Deal.add(deal, 1, line("s" .. i), 0))
		end
		expect.equal(select(2, Deal.add(deal, 1, line("more"), 0)), "full")
		expect.equal(select(2, Deal.add(deal, 1, line("s1"), 0)), "offered")
		expect.equal(select(2, Deal.remove(deal, 2, "s1", 0)), "not offered")
	end)

	-- Refresh drops what left the bag and follows a stack's new count.
	t.test("refresh follows the bag", function()
		local deal = Deal.new("d", 0)
		Deal.add(deal, 1, line("a1", 3), 0)
		Deal.add(deal, 1, line("a2"), 0)
		local rev = deal.rev
		expect.falsy(Deal.refresh(deal, 1, { a1 = { key = "LuckyHorseshoe", count = 3 }, a2 = { key = "LuckyHorseshoe", count = 1 } }, 1))
		expect.equal(deal.rev, rev)
		expect.truthy(Deal.refresh(deal, 1, { a1 = { key = "LuckyHorseshoe", count = 2 } }, 1))
		expect.equal(#deal.offers[1], 1)
		expect.equal(deal.offers[1][1].count, 2)
	end)

	-- Once the swap starts, nothing in the deal can change.
	t.test("nothing changes during the swap", function()
		local deal = offered()
		Deal.confirm(deal, 1, deal.rev, 0)
		Deal.confirm(deal, 2, deal.rev, 0)
		expect.truthy(Deal.begin(deal))
		expect.equal(select(2, Deal.add(deal, 1, line("a2"), 0)), "busy")
		expect.equal(select(2, Deal.remove(deal, 1, "a1", 0)), "busy")
		expect.equal(select(2, Deal.confirm(deal, 1, deal.rev, 0)), "busy")
		expect.falsy(Deal.refresh(deal, 1, {}, 0))
		expect.equal(#deal.offers[1], 1)
		expect.falsy(Deal.begin(deal))
		expect.falsy(Deal.idle(deal, 10 ^ 6))
	end)

	t.test("a swap refused before anything moved reopens the deal, unconfirmed", function()
		local deal = offered()
		Deal.confirm(deal, 1, deal.rev, 0)
		Deal.confirm(deal, 2, deal.rev, 0)
		Deal.begin(deal)
		Deal.reopen(deal, 5)
		expect.falsy(deal.swapping)
		expect.falsy(deal.confirmed[1])
		expect.truthy(Deal.add(deal, 1, line("a2"), 5))
	end)

	t.test("a swap can't begin unless both confirmed", function()
		local deal = offered()
		Deal.confirm(deal, 1, deal.rev, 0)
		expect.equal(select(2, Deal.begin(deal)), "changed")
	end)

	t.test("a deal with no change for IDLE_SECONDS is idle", function()
		local deal = offered()
		expect.falsy(Deal.idle(deal, Rules.IDLE_SECONDS - 1))
		expect.truthy(Deal.idle(deal, Rules.IDLE_SECONDS))
	end)
end
