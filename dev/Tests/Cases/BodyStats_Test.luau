-- Tests for ReplicatedStorage.Shared.Progression.BodyStats and the movement that
-- obeys it through Movement.CharacterScales: +2 max health a level past the
-- first, the Body stats from the skill tree design (through the real SkillRules
-- and SkillTrees), the attributes the server writes, and Energy, Momentum and
-- the cooldowns using them.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local BodyStats = require(ReplicatedStorage.Shared.Progression.BodyStats)
	local SkillRules = require(ReplicatedStorage.Shared.Progression.SkillRules)
	local Movement = require(ReplicatedStorage.Shared.Movement)
	local CharacterScales = require(ReplicatedStorage.Shared.Movement.CharacterScales)
	local Config = Movement.Config
	local expect = t.expect

	local NONE = function(_stat: string): number
		return 0
	end

	-- Every Body stat at its top rank, summed by the real rules from the design's table.
	local maxed = SkillRules.fresh()
	maxed.ranks = { Stamina = 5, Recovery = 5, Speed = 5, Jump = 5, Toughness = 5, Footwork = 5, Focus = 5 }
	local function maxedBonus(stat: string): number
		return SkillRules.statBonus(maxed, stat)
	end

	t.test("a fresh level 1 character without gear or ranks is unchanged", function()
		local stats = BodyStats.compute(1, 0, NONE)
		expect.equal(stats.maxHealth, 100)
		expect.equal(stats.jumpScale, 1)
		for _, scale in CharacterScales.ALL do
			expect.equal(stats.scales[scale], 1)
		end
	end)

	t.test("each level past the first adds 2 max health, on top of gear", function()
		expect.equal(BodyStats.compute(2, 0, NONE).maxHealth, 102)
		expect.equal(BodyStats.compute(30, 0, NONE).maxHealth, 158)
		expect.equal(BodyStats.compute(30, 25, NONE).maxHealth, 183)
	end)

	t.test("every Body stat at its top rank (5) gives the design's numbers", function()
		local stats = BodyStats.compute(1, 0, maxedBonus)
		expect.equal(stats.maxHealth, 130) -- Toughness: +6 a rank
		expect.near(stats.jumpScale, 1.25, 1e-9) -- Jump: +5% a rank
		expect.near(stats.scales.EnergyScale, 1.45, 1e-9) -- Stamina: +9% a rank
		expect.near(stats.scales.RefillScale, 0.55, 1e-9) -- Recovery: 9% sooner a rank
		expect.near(stats.scales.RunScale, 1.1, 1e-9) -- Speed: +2% a rank
		expect.near(stats.scales.CooldownScale, 0.75, 1e-9) -- Footwork: 5% shorter a rank
		expect.near(stats.scales.SpreadScale, 0.7, 1e-9) -- Focus: 6% less a rank
	end)

	t.test("times never drop below a quarter, whatever a retune sums to", function()
		local stats = BodyStats.compute(1, 0, function(stat)
			return if stat == "energyRecovery" then 2 elseif stat == "moveCooldown" then -2 else 0
		end)
		expect.equal(stats.scales.RefillScale, 0.25)
		expect.equal(stats.scales.CooldownScale, 0.25)
	end)

	t.test("a level below 1 is refused", function()
		expect.throws(function()
			BodyStats.compute(0, 0, NONE)
		end)
	end)

	t.test("write sets only what changes something, and the scales read 1 when unset", function()
		local character = Instance.new("Model")
		expect.equal(CharacterScales.get(character, "RunScale"), 1)
		BodyStats.write(character, BodyStats.compute(1, 0, maxedBonus))
		expect.near(CharacterScales.get(character, "RunScale"), 1.1, 1e-9)
		expect.near(CharacterScales.get(character, "CooldownScale"), 0.75, 1e-9)
		BodyStats.write(character, BodyStats.compute(1, 0, NONE)) -- a respec back to nothing
		expect.equal(character:GetAttribute("RunScale"), nil)
		expect.equal(CharacterScales.get(character, "EnergyScale"), 1)
	end)

	t.test("Stamina raises the most energy and a fresh character starts full", function()
		local character = Instance.new("Model")
		character:SetAttribute("EnergyScale", 1.45)
		expect.near(Movement.Energy.max(character), Config.Energy.max * 1.45, 1e-9)
		expect.near(Movement.Energy.get(character), Config.Energy.max * 1.45, 1e-9)
	end)

	t.test("Recovery starts the refill sooner and fills faster", function()
		local E = Config.Energy
		local plain, quick = Instance.new("Model"), Instance.new("Model")
		quick:SetAttribute("RefillScale", 0.5)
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
		character:SetAttribute("CooldownScale", 0.76)
		expect.near(Movement.Dash.cooldown(character), Config.Dash.cooldown * 0.76, 1e-9)
		expect.near(Movement.Roll.cooldown(character), Config.Roll.cooldown * 0.76, 1e-9)
		character:SetAttribute("CooldownScale", 0.25) -- a retune gone too far
		expect.equal(Movement.Roll.cooldown(character), math.max(Config.Roll.cooldown * 0.25, Config.Roll.animSeconds))
	end)

	t.test("Focus narrows the spread, and no character leaves it as is", function()
		local character = Instance.new("Model")
		character:SetAttribute("SpreadScale", 0.7)
		expect.near(CharacterScales.spread(character, 2), 1.4, 1e-9)
		expect.equal(CharacterScales.spread(nil, 2), 2)
	end)

	t.test("Speed quickens the run but not the walk", function()
		local character = Instance.new("Model")
		character:SetAttribute("RunScale", 1.09)
		expect.equal(Movement.Momentum.wishSpeed(character), Config.Speed.walk)
		character:SetAttribute("Sprinting", true)
		expect.near(Movement.Momentum.wishSpeed(character), Config.Speed.run * 1.09, 1e-9)
	end)
end
