-- Tests for the analytics and live-ops rules: Shared.Economy.Flows (how each
-- dollar change reads on the Economy dashboard), Shared.Tables.LiveSettings
-- (live values fall back to today's defaults) and Shared.Progression.OnboardingSteps
-- (each funnel step counts once per player).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Flows = require(ReplicatedStorage.Shared.Economy.Flows)
	local LiveSettings = require(ReplicatedStorage.Shared.Tables.LiveSettings)
	local OnboardingSteps = require(ReplicatedStorage.Shared.Progression.OnboardingSteps)
	local expect = t.expect

	local function described(why: string, delta: number)
		local event = Flows.describe(why, delta)
		assert(event, `no event for {why}`)
		return { event.flow, event.amount, event.transactionType, event.sku, event.unknown }
	end

	t.test("every Wallet reason in the game names its flow, type and sku", function()
		expect.deepEqual(described("kill", 12), { "Source", 12, "Gameplay", "Kill", false })
		expect.deepEqual(described("quest:act1_train", 40), { "Source", 40, "Quest", "act1_train", false })
		expect.deepEqual(described("buy:GoldPan", -15), { "Sink", 15, "Shop", "GoldPan", false })
		expect.deepEqual(described("sell:CopperOre", 6), { "Source", 6, "Sell", "CopperOre", false })
		expect.deepEqual(described("refund", 15), { "Source", 15, "Shop", "Refund", false })
	end)

	t.test("the flow follows the sign and the amount is always positive", function()
		expect.deepEqual(described("buy:GoldPan", 15), { "Source", 15, "Shop", "GoldPan", false })
		expect.equal(Flows.describe("kill", 0), nil)
	end)

	t.test("an unknown reason still goes out, as Other, and is flagged", function()
		expect.deepEqual(described("respec", -120), { "Sink", 120, "Other", "respec", true })
		expect.deepEqual(described("bribe:sheriff", -5), { "Sink", 5, "Other", "bribe:sheriff", true })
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

	t.test("a damaged onboarding save is repaired to what can be trusted", function()
		expect.deepEqual(OnboardingSteps.repair(nil), OnboardingSteps.fresh())
		expect.deepEqual(OnboardingSteps.repair({ reached = "yes" }), OnboardingSteps.fresh())
		expect.deepEqual(OnboardingSteps.repair({ reached = { Joined = true, FirstDuel = true, FirstKill = 1 } }), { reached = { Joined = true } })
	end)
end
