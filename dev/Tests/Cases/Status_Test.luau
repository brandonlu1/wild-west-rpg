-- Tests for ReplicatedStorage.Shared.Combat.Status: applying, stacking,
-- renewing, ticking, holding and wearing off status effects (numbers from
-- Shared.Tables.StatusEffects, so tuning them doesn't break these).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Status = require(ReplicatedStorage.Shared.Combat.Status)
	local Effects = require(ReplicatedStorage.Shared.Tables.StatusEffects)
	local expect = t.expect

	local P, B, S, L = Effects.Poison, Effects.Burning, Effects.Stun, Effects.Slow

	-- Steps the state from `from` to `to` in `dt` steps; the total damage by effect.
	local function run(state, from: number, to: number, dt: number): { [string]: number }
		local total = {}
		local steps = math.ceil((to - from) / dt - 1e-9)
		for i = 1, steps do
			local now = if i == steps then to else from + i * dt -- the last step lands exactly on `to`
			local ticks = Status.step(state, now)
			for kind, damage in ticks or {} do
				total[kind] = (total[kind] or 0) + damage
			end
		end
		return total
	end

	t.test("poison ticks its whole duration once, then wears off", function()
		local state = Status.new()
		expect.truthy(Status.apply(state, "Poison", 0))
		local total = run(state, 0, P.duration + 1, 0.1)
		expect.equal(total.Poison, P.damage * math.floor(P.duration / P.tick))
		expect.falsy(Status.isOn(state, "Poison", P.duration + 1))
		expect.truthy(Status.isIdle(state))
	end)

	t.test("the first tick waits one tick after the effect starts", function()
		local state = Status.new()
		Status.apply(state, "Poison", 10)
		expect.equal(Status.step(state, 10 + P.tick * 0.9), nil)
		local ticks = Status.step(state, 10 + P.tick)
		expect.equal(ticks and ticks.Poison, P.damage)
	end)

	t.test("poison stacks add up to maxStacks and multiply the tick", function()
		local state = Status.new()
		for _ = 1, P.maxStacks + 3 do
			Status.apply(state, "Poison", 0)
		end
		local lines = Status.lines(state, 0)
		expect.equal(#lines, 1)
		expect.equal(lines[1].name, P.label)
		expect.equal(lines[1].stacks, P.maxStacks)
		local ticks = Status.step(state, P.tick)
		expect.equal(ticks and ticks.Poison, P.damage * P.maxStacks)
	end)

	t.test("a new application renews the timer; stacks start over once it ran out", function()
		local state = Status.new()
		Status.apply(state, "Poison", 0, { stacks = 2 })
		Status.apply(state, "Poison", P.duration - 1)
		expect.truthy(Status.isOn(state, "Poison", P.duration + 0.5))
		expect.equal(Status.lines(state, P.duration)[1].stacks, 3)

		local later = Status.new()
		Status.apply(later, "Poison", 0, { stacks = 2 })
		run(later, 0, P.duration + 0.5, 0.25)
		Status.apply(later, "Poison", P.duration + 0.5)
		expect.equal(Status.lines(later, P.duration + 0.5)[1].stacks, 1)
	end)

	t.test("burning doesn't stack: a second one only renews the timer", function()
		local state = Status.new()
		Status.apply(state, "Burning", 0)
		Status.apply(state, "Burning", 1)
		expect.equal(Status.lines(state, 1)[1].stacks, 1)
		local total = run(state, 0, 1 + B.duration + 1, 0.1)
		expect.equal(total.Burning, B.damage * math.floor((1 + B.duration) / B.tick))
	end)

	t.test("a stun roots and stops, can't be renewed, and is immune for a while after", function()
		local state = Status.new()
		expect.truthy(Status.apply(state, "Stun", 0))
		expect.truthy(Status.stunned(state, 0.5))
		expect.equal(Status.speedScale(state, 0.5), 0)
		expect.falsy(Status.apply(state, "Stun", 0.5))
		expect.equal(Status.lines(state, 0.5)[1].seconds, math.ceil(S.duration - 0.5))

		run(state, 0, S.duration + 0.1, 0.1)
		expect.falsy(Status.stunned(state, S.duration + 0.1))
		expect.equal(Status.speedScale(state, S.duration + 0.1), 1)
		expect.falsy(Status.apply(state, "Stun", S.duration + S.immunity - 0.1))
		expect.falsy(Status.isIdle(state)) -- immunity still running, so the state is kept
		expect.truthy(Status.apply(state, "Stun", S.duration + S.immunity + 0.1))
	end)

	t.test("slows don't add up: the strongest one counts", function()
		local state = Status.new()
		Status.apply(state, "Slow", 0)
		expect.near(Status.speedScale(state, 0), L.speed)
		Status.apply(state, "Slow", 0, { speed = 0.3 })
		expect.near(Status.speedScale(state, 0), 0.3)
		Status.apply(state, "Slow", 0, { speed = 0.9 })
		expect.near(Status.speedScale(state, 0), 0.3)
	end)

	t.test("a hold lasts until released, and the strongest hold or timer counts", function()
		local state = Status.new()
		expect.truthy(Status.hold(state, "Slow", "Wolves", 0, 0.4))
		expect.falsy(Status.hold(state, "Slow", "Wolves", 0, 0.4)) -- same again: no change
		expect.truthy(Status.hold(state, "Slow", "Tarantula7", 0, 0.35))
		run(state, 0, 30, 0.5)
		expect.near(Status.speedScale(state, 30), 0.35)
		expect.equal(Status.lines(state, 30)[1].seconds, nil) -- held: no timer to show

		Status.release(state, "Slow", "Tarantula7", 30)
		expect.near(Status.speedScale(state, 30), 0.4)
		Status.release(state, "Slow", "Wolves", 30)
		expect.equal(Status.speedScale(state, 30), 1)
		expect.falsy(Status.isOn(state, "Slow", 30))
		expect.falsy(Status.release(state, "Slow", "Wolves", 30))
	end)

	t.test("a timed slow outlives a hold released before it", function()
		local state = Status.new()
		Status.hold(state, "Slow", "Wolves", 0, 0.4)
		Status.apply(state, "Slow", 1)
		Status.release(state, "Slow", "Wolves", 2)
		expect.near(Status.speedScale(state, 2), L.speed)
		expect.truthy(Status.isOn(state, "Slow", 2))
		run(state, 2, 1 + L.duration + 0.1, 0.1)
		expect.falsy(Status.isOn(state, "Slow", 1 + L.duration + 0.1))
	end)

	t.test("a held damage effect ticks at 1 stack for as long as it is held", function()
		local state = Status.new()
		Status.hold(state, "Burning", "Puddle", 0)
		local total = run(state, 0, 20, 0.2)
		expect.equal(total.Burning, B.damage * math.floor(20 / B.tick))
	end)

	t.test("holds ignore immunity", function()
		local state = Status.new()
		Status.apply(state, "Stun", 0)
		expect.falsy(Status.apply(state, "Stun", 0.1))
		expect.truthy(Status.hold(state, "Stun", "Lasso", 0.1))
		run(state, 0.1, 10, 0.5)
		expect.truthy(Status.stunned(state, 10))
	end)

	t.test("a long gap between steps catches up every tick due", function()
		local state = Status.new()
		Status.apply(state, "Poison", 0)
		local ticks = Status.step(state, 100)
		expect.equal(ticks and ticks.Poison, P.damage * math.floor(P.duration / P.tick))
		expect.truthy(Status.isIdle(state))
	end)

	t.test("remove cures one effect; clear takes everything and the immunity", function()
		local state = Status.new()
		Status.apply(state, "Poison", 0)
		Status.apply(state, "Stun", 0)
		expect.truthy(Status.remove(state, "Poison", 0))
		expect.falsy(Status.remove(state, "Poison", 0))
		expect.truthy(Status.isOn(state, "Stun", 0))
		Status.clear(state)
		expect.truthy(Status.isIdle(state))
		expect.truthy(Status.apply(state, "Stun", 0.1))
	end)

	t.test("a short strong slow ends on its own timer under a longer weak one", function()
		local state = Status.new()
		Status.apply(state, "Slow", 0, { speed = 0.3, duration = 1 })
		Status.apply(state, "Slow", 0.5)
		expect.near(Status.speedScale(state, 0.9), 0.3)
		expect.near(Status.speedScale(state, 1.1), L.speed)
		Status.step(state, 1.1)
		expect.near(Status.speedScale(state, 0.5 + L.duration - 0.1), L.speed)
		run(state, 1.1, 0.5 + L.duration + 0.1, 0.1)
		expect.equal(Status.speedScale(state, 0.5 + L.duration + 0.1), 1)
		expect.falsy(Status.isOn(state, "Slow", 0.5 + L.duration + 0.1))
	end)

	t.test("a tick due before a new stack counts at the stacks it had", function()
		local state = Status.new()
		Status.apply(state, "Poison", 0)
		Status.apply(state, "Poison", P.tick + 0.03) -- between steps, just after the first tick came due
		local first = Status.step(state, P.tick + 0.05)
		expect.equal(first and first.Poison, P.damage)
		local second = Status.step(state, 2 * P.tick)
		expect.equal(second and second.Poison, 2 * P.damage)
	end)

	t.test("the last tick lands when poison is renewed just after it ran out", function()
		local state = Status.new()
		Status.apply(state, "Poison", 0)
		local total = run(state, 0, P.duration - 0.05, 0.1)
		Status.apply(state, "Poison", P.duration + 0.05) -- no step at the end of the first timer
		local ticks = Status.step(state, P.duration + 0.08)
		local dealt = (total.Poison or 0) + (ticks and ticks.Poison or 0)
		expect.equal(dealt, P.damage * math.floor(P.duration / P.tick))
		expect.truthy(Status.isOn(state, "Poison", P.duration + 0.08))
	end)

	t.test("a cure still deals the ticks already due", function()
		local state = Status.new()
		Status.apply(state, "Poison", 0)
		Status.remove(state, "Poison", P.tick + 0.02)
		expect.falsy(Status.isIdle(state)) -- the due tick is waiting for the step
		local ticks = Status.step(state, P.tick + 0.05)
		expect.equal(ticks and ticks.Poison, P.damage)
		expect.equal(Status.step(state, 10), nil)
		expect.truthy(Status.isIdle(state))
	end)

	t.test("lines come in the table's order", function()
		local state = Status.new()
		Status.apply(state, "Slow", 0)
		Status.apply(state, "Poison", 0)
		Status.apply(state, "Stun", 0)
		Status.apply(state, "Burning", 0)
		local names = {}
		for _, line in Status.lines(state, 0) do
			table.insert(names, line.name)
		end
		expect.deepEqual(names, { S.label, B.label, P.label, L.label })
	end)

	t.test("unknown effects and bad options fail loudly", function()
		local state = Status.new()
		expect.throws(function()
			Status.apply(state, "Bleeding", 0)
		end)
		expect.throws(function()
			Status.apply(state, "Poison", 0, { stacks = 0 })
		end)
		expect.throws(function()
			Status.apply(state, "Slow", 0, { speed = 1.5 })
		end)
		expect.throws(function()
			Status.hold(state, "Slow", "Wolves", 0, -0.1)
		end)
	end)
end
