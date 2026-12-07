-- Tests for ReplicatedStorage.Shared.Progression.MiningSkills: what the Mining
-- tree's ranks do (the approved skill tree page; numbers through the real
-- SkillRules and SkillTrees): Hard Rock's good swings, Sure Swing's window and
-- Rich Seams' extra ore.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local MiningSkills = require(ReplicatedStorage.Shared.Progression.MiningSkills)
	local SkillRules = require(ReplicatedStorage.Shared.Progression.SkillRules)
	local expect = t.expect

	local function bonus(ranks: { [string]: number }, stat: string): number
		local build = SkillRules.fresh()
		build.ranks = ranks
		return SkillRules.statBonus(build, stat)
	end

	t.test("without ranks every vein takes three good swings", function()
		for _, ore in { "CopperOre", "SilverOre", "GoldOre" } do
			expect.equal(MiningSkills.goodHits(ore, 0), MiningSkills.GOOD_HITS)
		end
	end)

	t.test("Hard Rock's first rank covers copper and silver, its second every vein", function()
		local one = bonus({ HardRock = 1 }, "fewerSwings")
		expect.equal(MiningSkills.goodHits("CopperOre", one), 2)
		expect.equal(MiningSkills.goodHits("SilverOre", one), 2)
		expect.equal(MiningSkills.goodHits("GoldOre", one), 3)
		local two = bonus({ HardRock = 2 }, "fewerSwings")
		expect.equal(MiningSkills.goodHits("GoldOre", two), 2)
		expect.equal(MiningSkills.goodHits("CopperOre", two), 2) -- one fewer, not two
	end)

	t.test("a vein never needs fewer than one good swing", function()
		expect.equal(MiningSkills.goodHits("CopperOre", 99), 2)
		expect.truthy(MiningSkills.goodHits("GoldOre", 99) >= 1)
	end)

	t.test("Sure Swing widens the window 15% a rank, within half the bar", function()
		expect.near(MiningSkills.window(0.2, bonus({}, "swingWindow")), 0.2, 1e-9)
		expect.near(MiningSkills.window(0.2, bonus({ SureSwing = 3 }, "swingWindow")), 0.29, 1e-9)
		expect.equal(MiningSkills.window(0.2, 10), 0.5)
	end)

	t.test("Rich Seams adds one ore 20% of the time a rank", function()
		local chance = bonus({ RichSeams = 2 }, "extraOreChance")
		expect.near(chance, 0.4, 1e-9)
		expect.equal(MiningSkills.extraOre(chance, 0.39), true)
		expect.equal(MiningSkills.extraOre(chance, 0.4), false)
		expect.equal(MiningSkills.extraOre(0, 0), false) -- no ranks, never
	end)
end
