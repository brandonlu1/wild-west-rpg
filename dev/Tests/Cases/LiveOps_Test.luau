-- Tests for the analytics and live-ops rules: Shared.Economy.Flows (the dollar
-- reasons and how each reads on the Economy dashboard), Shared.Tables.LiveSettings
-- (live values fall back to today's defaults) and Shared.Progression.OnboardingSteps
-- (each funnel step counts once per player; veterans are marked done).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Flows = require(ReplicatedStorage.Shared.Economy.Flows)
	local LiveSettings = require(ReplicatedStorage.Shared.Tables.LiveSettings)
	local OnboardingSteps = require(ReplicatedStorage.Shared.Progression.OnboardingSteps)
	local expect = t.expect

	local function described(why: string, delta: number)
		local event = Flows.describe(why, delta, Flows.DOLLARS)
		assert(event, `no event for {why}`)
		expect.equal(event.currency, Flows.DOLLARS)
		return { event.flow, event.amount, event.transactionType, event.sku }
	end

	t.test("every reason Flows builds names its flow, type and sku", function()
		expect.deepEqual(described(Flows.KILL, 12), { "Source", 12, "Gameplay", "Kill" })
		expect.deepEqual(described(Flows.quest("act1_train"), 40), { "Source", 40, "Quest", "act1_train" })
		expect.deepEqual(described(Flows.buy("GoldPan"), -15), { "Sink", 15, "Shop", "GoldPan" })
		expect.deepEqual(described(Flows.sell("CopperOre"), 6), { "Source", 6, "Sell", "CopperOre" })
		expect.deepEqual(described(Flows.REFUND, 15), { "Source", 15, "Shop", "Refund" })
	end)

	t.test("the flow follows the sign and the amount is always positive", function()
		expect.deepEqual(described(Flows.buy("GoldPan"), 15), { "Source", 15, "Shop", "GoldPan" })
		expect.equal(Flows.describe(Flows.KILL, 0, Flows.DOLLARS), nil)
	end)

	t.test("an unknown reason still goes out, as Other, under its own name", function()
		expect.deepEqual(described("respec", -120), { "Sink", 120, Flows.OTHER, "respec" })
		expect.deepEqual(described("bribe:sheriff", -5), { "Sink", 5, Flows.OTHER, "bribe:sheriff" })
	end)

	t.test("a live value is used only when it is the right kind and in range", function()
		expect.equal(LiveSettings.pick("XpScale", nil), 1)
		expect.equal(LiveSettings.pick("XpScale", 2), 2)
		local value, problem = LiveSettings.pick("XpScale", "2")
		expect.equal(value, 1)
		expect.truthy(problem)
		value, problem = LiveSettings.pick("XpScale", 50)
		expect.equal(value, 1)
		expect.truthy(problem)
		expect.equal((LiveSettings.pick("KillDollarsScale", 0 / 0)), 1) -- NaN
		expect.equal(LiveSettings.pick("VendorsOpen", false), false)
		expect.equal((LiveSettings.pick("VendorsOpen", 0)), true)
	end)

	t.test("every default is today's behaviour and fits its own rules", function()
		for key, setting in LiveSettings.settings do
			local value, problem = LiveSettings.pick(key, setting.default)
			expect.equal(value, setting.default)
			expect.equal(problem, nil)
		end
		expect.equal(LiveSettings.settings.XpScale.default, 1)
		expect.equal(LiveSettings.settings.KillDollarsScale.default, 1)
		expect.equal(LiveSettings.settings.VendorsOpen.default, true)
	end)

	t.test("an unknown live key is refused", function()
		expect.throws(function()
			LiveSettings.pick("NoSuchKey", 1)
		end)
	end)

	t.test("each onboarding step counts once, with its funnel number", function()
		local data = OnboardingSteps.fresh()
		expect.equal(OnboardingSteps.mark(data, "Joined"), 1)
		expect.equal(OnboardingSteps.mark(data, "Joined"), nil)
		expect.equal(OnboardingSteps.mark(data, "FirstPurchase"), #OnboardingSteps.STEPS)
		expect.equal(OnboardingSteps.mark(data, "FirstKill"), 2)
		expect.throws(function()
			OnboardingSteps.mark(data, "FirstDuel")
		end)
	end)

	t.test("a damaged onboarding save is repaired, and the repair says what it dropped", function()
		local data, fixes = OnboardingSteps.repair(nil)
		expect.deepEqual(data, OnboardingSteps.fresh())
		expect.equal(#fixes, 0)
		data, fixes = OnboardingSteps.repair({ reached = "yes" })
		expect.deepEqual(data, OnboardingSteps.fresh())
		expect.equal(#fixes, 1)
		data, fixes = OnboardingSteps.repair({ reached = { Joined = true, FirstDuel = true, FirstKill = 1 } })
		expect.deepEqual(data, { reached = { Joined = true } })
		expect.equal(#fixes, 2)
	end)

	t.test("a player from before the funnel is marked done; a new one is not", function()
		local veteran = OnboardingSteps.fresh()
		expect.equal(OnboardingSteps.backfill(veteran, 12), true)
		expect.equal(OnboardingSteps.mark(veteran, "FirstKill"), nil) -- nothing left to send
		local newcomer = OnboardingSteps.fresh()
		expect.equal(OnboardingSteps.backfill(newcomer, 1), false)
		expect.equal(OnboardingSteps.mark(newcomer, "Joined"), 1)
		expect.equal(OnboardingSteps.backfill(newcomer, 5), false) -- already on the funnel
	end)
end
