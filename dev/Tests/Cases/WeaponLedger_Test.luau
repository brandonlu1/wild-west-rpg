-- Tests for WeaponService's Ledger: the server's own count of a magazine.
-- Shots spend it, it refuses an empty magazine and a reload under way, and
-- it refills only when the server's simulation ran a reload its full time;
-- a shot racing either end of a reload by up to RACE seconds still counts.
return function(t)
	local ServerScriptService = game:GetService("ServerScriptService")
	local Ledger = require(ServerScriptService.Server.Services.Combat.WeaponService.Ledger)
	local expect = t.expect

	local HOLDS = 6
	local SECONDS = 1.15 -- the reload's length (the pistol's)
	local RACE = Ledger.RACE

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

	t.test("most of a reload refuses shots; one fired just before it began still counts", function()
		local mag = Ledger.new(HOLDS)
		Ledger.reloadStarted(mag, 10)
		expect.truthy((Ledger.spend(mag, 10 + RACE / 2, 1, SECONDS, HOLDS)))
		expect.equal(mag.rounds, HOLDS - 1)
		for _, at in { 10 + RACE + 0.01, 10 + SECONDS / 2, 10 + SECONDS - RACE - 0.01 } do
			local ok, why = Ledger.spend(mag, at, 1, SECONDS, HOLDS)
			expect.falsy(ok)
			expect.equal(why, "reloading")
		end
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

	t.test("a shot racing a reload's end is taken on credit against the refill", function()
		local mag = Ledger.new(HOLDS)
		mag.rounds = 0
		Ledger.reloadStarted(mag, 10)
		expect.truthy((Ledger.spend(mag, 10 + SECONDS - RACE + 0.01, 1, SECONDS, HOLDS)))
		expect.equal(mag.rounds, 0) -- not refilled until the server's simulation says so
		Ledger.reloadStopped(mag, 10 + SECONDS, SECONDS, HOLDS)
		expect.equal(mag.rounds, HOLDS - 1)
	end)

	t.test("credit can't outrun a full magazine", function()
		local mag = Ledger.new(2)
		mag.rounds = 0
		Ledger.reloadStarted(mag, 10)
		local late = 10 + SECONDS - RACE / 2
		expect.truthy((Ledger.spend(mag, late, 2, SECONDS, 2)))
		expect.falsy((Ledger.spend(mag, late, 1, SECONDS, 2)))
	end)

	t.test("a reload cut short after shots on credit keeps them spent", function()
		-- The worst a modified client can do: one round left, reload, shoot
		-- through the start and end slack, then have the reload cut short.
		local mag = Ledger.new(HOLDS)
		mag.rounds = 1
		Ledger.reloadStarted(mag, 10)
		expect.truthy((Ledger.spend(mag, 10 + RACE / 2, 1, SECONDS, HOLDS)))
		expect.falsy((Ledger.spend(mag, 10 + 0.5, 1, SECONDS, HOLDS)))
		expect.truthy((Ledger.spend(mag, 10 + SECONDS - RACE + 0.01, 1, SECONDS, HOLDS)))
		Ledger.reloadStopped(mag, 10 + SECONDS - 0.15, SECONDS, HOLDS) -- cut short
		expect.equal(mag.rounds, 0)
		expect.falsy((Ledger.spend(mag, 10 + SECONDS, 1, SECONDS, HOLDS)))
	end)
end
