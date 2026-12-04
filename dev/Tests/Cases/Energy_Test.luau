-- Tests for ReplicatedStorage.Shared.Movement.Energy: running drains it,
-- spending takes a chunk, empty leaves the character winded until it is
-- back to `recover`, and it only refills `delay` seconds after the last spend.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Movement = require(ReplicatedStorage.Shared.Movement)
	local Energy = Movement.Energy
	local E = Movement.Config.Energy
	local expect = t.expect

	local function fresh(): Model
		return Instance.new("Model")
	end

	t.test("a fresh character is full and not winded", function()
		local c = fresh()
		expect.equal(Energy.get(c), E.max)
		expect.equal(Energy.isWinded(c), false)
	end)

	t.test("spending takes the cost and refuses when short", function()
		local c = fresh()
		Energy.spend(c, E.dash, 10)
		expect.equal(Energy.get(c), E.max - E.dash)
		c:SetAttribute("Energy", E.dash - 1)
		expect.equal(Energy.canSpend(c, E.dash), false)
		expect.equal(Energy.canSpend(c, E.dash - 1), true)
	end)

	t.test("running to empty winds, and it recovers only at `recover`", function()
		local c = fresh()
		local now = 0
		for _ = 1, 2000 do
			now += 0.05
			Energy.step(c, now, 0.05, true)
		end
		expect.equal(Energy.get(c), 0)
		expect.equal(Energy.isWinded(c), true)

		-- resting: nothing for `delay` seconds, then it climbs
		Energy.step(c, now + E.delay * 0.5, 0.05, false)
		expect.equal(Energy.get(c), 0)
		local t2 = now + E.delay
		-- up to one step short of `recover`: still winded
		while Energy.get(c) + E.regain * 0.05 < E.recover do
			t2 += 0.05
			Energy.step(c, t2, 0.05, false)
		end
		expect.equal(Energy.isWinded(c), true)
		for _ = 1, 40 do
			t2 += 0.05
			Energy.step(c, t2, 0.05, false)
		end
		expect.equal(Energy.isWinded(c), false)
	end)

	t.test("it never refills past max", function()
		local c = fresh()
		c:SetAttribute("Energy", E.max - 1)
		for i = 1, 200 do
			Energy.step(c, 100 + i, 1, false)
		end
		expect.equal(Energy.get(c), E.max)
	end)
end
