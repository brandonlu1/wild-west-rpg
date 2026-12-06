-- Tests for WeaponService's Ledger: the server's own count of a magazine.
-- Shots spend it, it refuses an empty magazine and a reload under way, and
-- it refills only when the server's simulation ran a reload its full time.
return function(t)
	local ServerScriptService = game:GetService("ServerScriptService")
	local Ledger = require(ServerScriptService.Server.Services.Combat.WeaponService.Ledger)
	local expect = t.expect

	local HOLDS = 6
	local SECONDS = 1.2 -- the reload's length
	local LATE = Ledger.LATE

	t.test("shots spend the magazine and an empty one refuses", function()
		local mag = Ledger.new(HOLDS)
		for _ = 1, HOLDS do
			expect.truthy((Ledger.spend(mag, 1, 1, SECONDS, HOLDS)))
		end
		local ok, why = Ledger.spend(mag, 1, 1, SECONDS, HOLDS)
		expect.falsy(ok)
		expect.equal(why, "empty")
	end)

	t.test("a shot that costs more than is left is refused (Both Barrels)", function()
		local mag = Ledger.new(2)
		expect.truthy((Ledger.spend(mag, 1, 1, SECONDS, 2)))
		expect.falsy((Ledger.spend(mag, 1, 2, SECONDS, 2)))
		expect.equal(mag.rounds, 1)
	end)

	t.test("no shots during a reload, except one already on its way", function()
		local mag = Ledger.new(HOLDS)
		Ledger.reloadStarted(mag, 10)
		expect.truthy((Ledger.spend(mag, 10 + LATE / 2, 1, SECONDS, HOLDS)))
		local ok, why = Ledger.spend(mag, 10 + LATE + 0.05, 1, SECONDS, HOLDS)
		expect.falsy(ok)
		expect.equal(why, "reloading")
	end)

	t.test("a reload that ran its time fills the magazine", function()
		local mag = Ledger.new(HOLDS)
		mag.rounds = 0
		Ledger.reloadStarted(mag, 10)
		Ledger.reloadStopped(mag, 10 + SECONDS, SECONDS, HOLDS)
		expect.equal(mag.rounds, HOLDS)
		expect.equal(mag.reloadStart, nil)
	end)

	t.test("a reload cut short (a swap, a stun) leaves the magazine as it was", function()
		local mag = Ledger.new(HOLDS)
		mag.rounds = 2
		Ledger.reloadStarted(mag, 10)
		Ledger.reloadStopped(mag, 10 + SECONDS / 2, SECONDS, HOLDS)
		expect.equal(mag.rounds, 2)
		expect.truthy((Ledger.spend(mag, 10 + SECONDS / 2 + 0.01, 1, SECONDS, HOLDS)))
	end)

	t.test("a shot racing the server's step at a reload's end counts the full magazine", function()
		local mag = Ledger.new(HOLDS)
		mag.rounds = 0
		Ledger.reloadStarted(mag, 10)
		local justDone = 10 + SECONDS - LATE + 0.01
		expect.truthy((Ledger.spend(mag, justDone, 1, SECONDS, HOLDS)))
		expect.equal(mag.rounds, HOLDS - 1)
		expect.equal(mag.reloadStart, nil)
	end)
end
