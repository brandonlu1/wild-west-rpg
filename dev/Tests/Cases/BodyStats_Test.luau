-- Tests for ReplicatedStorage.Shared.Progression.BodyStats and the movement that
-- reads it: +2 max health a level past the first, the Body stats from the skill
-- tree design (through the real SkillRules and SkillTrees), the attributes the
-- server writes, and Energy, Momentum and the cooldowns using them.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local BodyStats = require(ReplicatedStorage.Shared.Progression.BodyStats)
	local SkillRules = require(ReplicatedStorage.Shared.Progression.SkillRules)
	local Movement = require(ReplicatedStorage.Shared.Movement)
	local Config = Movement.Config
	local expect = t.expect

	local NONE = function(_stat: string): number
		return 0
	end

	-- Every Body stat at its top rank, summed by the real rules from the design's table.
	local maxed = { ranks = { Stamina = 3, Recovery = 3, Speed = 3, Jump = 3, Toughness = 3, Footwork = 3, Focus = 3 } }
	local function maxedBonus(stat: string): number
		return SkillRules.statBonus(maxed :: any, stat)
	end

	t.test("a fresh level 1 character without gear or ranks is unchanged", function()
		local stats = BodyStats.compute(1, 0, NONE)
		expect.equal(stats.maxHealth, 100)
		for _, key in { "jumpScale", "runScale", "energyScale", "refillScale", "cooldownScale", "spreadScale" } do
			expect.equal((stats :: any)[key], 1)
		end
	end)

	t.test("each level past the first adds 2 max health, on top of gear", function()
		expect.equal(BodyStats.compute(2, 0, NONE).maxHealth, 102)
		expect.equal(BodyStats.compute(30, 0, NONE).maxHealth, 158)
		expect.equal(BodyStats.compute(30, 25, NONE).maxHealth, 183)
	end)

	t.test("every Body stat at rank 3 gives the design's numbers", function()
		local stats = BodyStats.compute(1, 0, maxedBonus)
		expect.equal(stats.maxHealth, 130) -- Toughness: +10 a rank
		expect.near(stats.energyScale, 1.45, 1e-9) -- Stamina: +15% a rank
		expect.near(stats.refillScale, 0.55, 1e-9) -- Recovery: 15% sooner a rank
		expect.near(stats.runScale, 1.09, 1e-9) -- Speed: +3% a rank
		expect.near(stats.jumpScale, 1.24, 1e-9) -- Jump: +8% a rank
		expect.near(stats.cooldownScale, 0.76, 1e-9) -- Footwork: 8% shorter a rank
		expect.near(stats.spreadScale, 0.7, 1e-9) -- Focus: 10% less a rank
	end)

	t.test("times never drop below a quarter, whatever a retune sums to", function()
		local stats = BodyStats.compute(1, 0, function(stat)
			return if stat == "energyRecovery" then 2 elseif stat == "moveCooldown" then -2 else 0
		end)
		expect.equal(stats.refillScale, 0.25)
		expect.equal(stats.cooldownScale, 0.25)
	end)

	t.test("a level below 1 is refused", function()
		expect.throws(function()
			BodyStats.compute(0, 0, NONE)
		end)
	end)

	t.test("write sets only what changes something, and the readers default to 1", function()
		local character = Instance.new("Model")
		expect.equal(BodyStats.runScale(character), 1)
		BodyStats.write(character, BodyStats.compute(1, 0, maxedBonus))
		expect.near(BodyStats.runScale(character), 1.09, 1e-9)
		expect.near(BodyStats.cooldownScale(character), 0.76, 1e-9)
		BodyStats.write(character, BodyStats.compute(1, 0, NONE)) -- a respec back to nothing
		expect.equal(character:GetAttribute("BodyRun"), nil)
		expect.equal(BodyStats.energyScale(character), 1)
	end)

	t.test("Stamina raises the most energy and a fresh character starts full", function()
		local character = Instance.new("Model")
		character:SetAttribute("BodyEnergy", 1.45)
		expect.near(Movement.Energy.max(character), Config.Energy.max * 1.45, 1e-9)
		expect.near(Movement.Energy.get(character), Config.Energy.max * 1.45, 1e-9)
	end)

	t.test("Recovery starts the refill sooner and fills faster", function()
		local E = Config.Energy
		local plain, quick = Instance.new("Model"), Instance.new("Model")
		quick:SetAttribute("BodyRefill", 0.5)
		local wait = E.delay * 0.75 -- past the quick wait, short of the usual one
		for _, c in { plain, quick } do
			c:SetAttribute("Energy", 0)
			c:SetAttribute("EnergyAt", 0)
			Movement.Energy.step(c, wait, 0.1, false)
		end
		expect.equal(Movement.Energy.get(plain), 0)
		expect.near(Movement.Energy.get(quick), E.regain / 0.5 * 0.1, 1e-9)
	end)

	t.test("energy above a lowered most comes down to it", function()
		local character = Instance.new("Model")
		character:SetAttribute("Energy", Config.Energy.max * 1.4) -- left from Stamina ranks just refunded
		Movement.Energy.step(character, 100, 0.1, false)
		expect.equal(Movement.Energy.get(character), Config.Energy.max)
	end)

	t.test("Footwork shortens dash and roll cooldowns, never below the move's own clip", function()
		local character = Instance.new("Model")
		expect.equal(Movement.Dash.cooldown(character), Config.Dash.cooldown)
		character:SetAttribute("BodyCooldown", 0.76)
		expect.near(Movement.Dash.cooldown(character), Config.Dash.cooldown * 0.76, 1e-9)
		expect.near(Movement.Roll.cooldown(character), Config.Roll.cooldown * 0.76, 1e-9)
		character:SetAttribute("BodyCooldown", 0.25) -- a retune gone too far
		expect.equal(Movement.Roll.cooldown(character), math.max(Config.Roll.cooldown * 0.25, Config.Roll.animSeconds))
		expect.truthy(Movement.Roll.cooldown(character) >= Config.Roll.animSeconds)
	end)

	t.test("Speed quickens the run but not the walk", function()
		local character = Instance.new("Model")
		character:SetAttribute("BodyRun", 1.09)
		expect.equal(Movement.Momentum.wishSpeed(character), Config.Speed.walk)
		character:SetAttribute("Sprinting", true)
		expect.near(Movement.Momentum.wishSpeed(character), Config.Speed.run * 1.09, 1e-9)
	end)
end
