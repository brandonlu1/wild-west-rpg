-- Tests for ReplicatedStorage.Shared.Progression.SkillRules over Tables.SkillTrees:
-- the trees add up as the design says, points come from levels, every gate
-- (level, branch points, the skill above, stat ranks) holds, slots open by
-- level, respecs refund one tree, and broken saves are repaired.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local SkillRules = require(ReplicatedStorage.Shared.Progression.SkillRules)
	local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)
	local expect = t.expect
	local nodes = SkillTrees.nodes

	local function build(ranks)
		local b = SkillRules.fresh()
		for id, rank in ranks or {} do
			b.ranks[id] = rank
		end
		return b
	end

	local function treePoints(filter)
		local sum = 0
		for _, node in nodes do
			if filter(node) then
				sum += node.maxRank * node.cost
			end
		end
		return sum
	end

	t.test("each combat branch takes 21 to fill; Body takes 33", function()
		for _, branch in { "Gunslinger", "Desperado", "Frontier" } do
			expect.equal(treePoints(function(n)
				return n.branch == branch
			end), 21)
		end
		expect.equal(treePoints(function(n)
			return n.tree == "body"
		end), 33)
		expect.equal(nodes.LastLight.cost, 3)
		expect.equal(nodes.PowderKeg.kind, "ultimate")
	end)

	t.test("skill points: one a level from 2, plus up to 3 milestones: 32 at 30", function()
		local b = build()
		expect.equal(select(1, SkillRules.points(b, "skill", 1)), 0)
		expect.equal(select(1, SkillRules.points(b, "skill", 30)), 29)
		for i = 1, 5 do
			b.milestones["m" .. i] = true
		end
		expect.equal(select(1, SkillRules.points(b, "skill", 30)), 32)
		b.professions.mining.level = 6
		expect.equal(select(1, SkillRules.points(b, "mining", 30)), 5)
		expect.equal(select(1, SkillRules.points(b, "crafting", 30)), 0)
	end)

	t.test("combat and body share the skill pool", function()
		local b = build({ SteadyHand = 3, Stamina = 2 })
		local total, spent, free = SkillRules.points(b, "skill", 6)
		expect.equal(total, 5)
		expect.equal(spent, 5)
		expect.equal(free, 0)
		expect.equal(SkillRules.addProblem(b, "Jump", 6), "points")
	end)

	t.test("a tier needs points in the branch's lower tiers and a level; a skill needs the one above", function()
		expect.equal(SkillRules.addProblem(build(), "MarkForDeath", 30), "branch")
		expect.equal(SkillRules.addProblem(build({ FastHands = 3 }), "MarkForDeath", 30), "needs")
		local early = build({ SteadyHand = 3 })
		early.milestones = { a = true, b = true, c = true } -- points to spare, so the level is what stops it
		expect.equal(SkillRules.addProblem(early, "MarkForDeath", 4), "level")
		expect.equal(SkillRules.addProblem(build({ SteadyHand = 3 }), "MarkForDeath", 5), nil)
		expect.equal(SkillRules.addProblem(build({ SteadyHand = 3 }), "SteadyHand", 30), "max")
		expect.equal(SkillRules.addProblem(build(), "NoSuchSkill", 30), "unknown")
	end)

	t.test("an ultimate needs 15 lower points, level 25, a tier-4 skill, and 3 points", function()
		local b = build({ SteadyHand = 3, FastHands = 3, MarkForDeath = 2, CalledShot = 2, TrickShot = 2, QuickDraw = 2, DeadeyeFocus = 1 })
		expect.equal(SkillRules.addProblem(b, "LastLight", 24), "level")
		expect.equal(SkillRules.addProblem(b, "LastLight", 30), nil) -- 15 lower points, 29 total, 15 spent
		b.ranks.DeadeyeFocus = nil
		expect.equal(SkillRules.addProblem(b, "LastLight", 30), "branch")
		local short = build({ SteadyHand = 3, FastHands = 3, MarkForDeath = 2, CalledShot = 2, TrickShot = 2, QuickDraw = 2, DeadeyeFocus = 3 })
		short.ranks.Stamina = 3
		short.ranks.Jump = 2
		short.ranks.Toughness = 3
		short.ranks.Speed = 2
		-- 17 combat + 10 body = 27 of 29 spent: 2 free, an ultimate costs 3
		expect.equal(SkillRules.addProblem(short, "LastLight", 30), "points")
	end)

	t.test("an augment needs its stat ranks and a level", function()
		expect.equal(SkillRules.addProblem(build({ Jump = 1 }), "DoubleJump", 30), "needs")
		expect.equal(SkillRules.addProblem(build({ Jump = 2 }), "DoubleJump", 7), "level")
		expect.equal(SkillRules.addProblem(build({ Jump = 2 }), "DoubleJump", 8), nil)
		expect.equal(SkillRules.addProblem(build({ Footwork = 3 }), "FlashStep", 30), "needs")
		expect.equal(SkillRules.addProblem(build({ Footwork = 3, Speed = 2 }), "FlashStep", 30), nil)
	end)

	t.test("a rank another skill depends on can't be taken back", function()
		local b = build({ Jump = 2, DoubleJump = 1 })
		expect.equal(SkillRules.removeProblem(b, "Jump", 30), "depends")
		expect.equal(SkillRules.removeProblem(b, "DoubleJump", 30), nil)
		expect.equal(b.ranks.Jump, 2) -- the check leaves the build as it was
		expect.equal(SkillRules.removeProblem(b, "Stamina", 30), "rank")
		local tier = build({ SteadyHand = 3, MarkForDeath = 1 })
		expect.equal(SkillRules.removeProblem(tier, "SteadyHand", 30), "depends")
	end)

	t.test("slots open at levels 1, 1, 5, 10; the pass adds one", function()
		expect.equal(SkillRules.slotCount(1, false), 2)
		expect.equal(SkillRules.slotCount(5, false), 3)
		expect.equal(SkillRules.slotCount(10, false), 4)
		expect.equal(SkillRules.slotCount(10, true), 5)
	end)

	t.test("slots take owned actives, augments and one ultimate", function()
		local b = build({ Jump = 2, DoubleJump = 1, Stamina = 1, QuickDraw = 1, LastLight = 1, PowderKeg = 1 })
		expect.equal(SkillRules.slotProblem(b, "DoubleJump", 1, 30, false), nil)
		expect.equal(SkillRules.slotProblem(b, "QuickDraw", 2, 30, false), nil)
		expect.equal(SkillRules.slotProblem(b, "Stamina", 1, 30, false), "kind")
		expect.equal(SkillRules.slotProblem(b, "FlashStep", 1, 30, false), "owned")
		expect.equal(SkillRules.slotProblem(b, "DoubleJump", 5, 30, false), "slot")
		expect.equal(SkillRules.slotProblem(b, "DoubleJump", 3, 1, false), "slot")
		b.slots["1"] = "LastLight"
		expect.equal(SkillRules.slotProblem(b, "PowderKeg", 2, 30, false), "ultimate")
		expect.equal(SkillRules.slotProblem(b, "PowderKeg", 1, 30, false), nil) -- replaces it in the same slot
	end)

	t.test("respec: first free, then a token, then Robux; it refunds one tree", function()
		local b = build({ Jump = 2, DoubleJump = 1, SteadyHand = 2, SureSwing = 1 })
		b.slots["1"] = "DoubleJump"
		expect.equal(SkillRules.respecCost(b), "free")
		b.freeRespecUsed = true
		expect.equal(SkillRules.respecCost(b), "robux")
		b.respecTokens = 1
		expect.equal(SkillRules.respecCost(b), "token")
		expect.equal(SkillRules.respec(b, "body"), 4)
		expect.equal(b.ranks.Jump, nil)
		expect.equal(b.slots["1"], nil)
		expect.equal(b.ranks.SteadyHand, 2)
		expect.equal(b.ranks.SureSwing, 1)
	end)

	t.test("profession XP climbs levels to the cap", function()
		local b = build()
		expect.equal(SkillRules.addProfessionXp(b, "mining", 99), 0)
		expect.equal(SkillRules.addProfessionXp(b, "mining", 1 + 200), 2)
		expect.deepEqual(b.professions.mining, { level = 3, xp = 0 })
		SkillRules.addProfessionXp(b, "mining", 10 ^ 6)
		expect.deepEqual(b.professions.mining, { level = SkillTrees.PROFESSION_CAP, xp = 0 })
		expect.throws(function()
			SkillRules.addProfessionXp(b, "mining", -5)
		end)
	end)

	t.test("stat bonuses sum owned stats and passives", function()
		local b = build({ Toughness = 3, Speed = 2, SureSwing = 1 })
		expect.equal(SkillRules.statBonus(b, "maxHealth"), 30)
		expect.near(SkillRules.statBonus(b, "runSpeed"), 0.06)
		expect.near(SkillRules.statBonus(b, "swingWindow"), 0.15)
		expect.equal(SkillRules.statBonus(b, "nothing"), 0)
	end)

	t.test("slotted lists slotted nodes of a kind in slot order", function()
		local b = build({ Jump = 2, DoubleJump = 1, Footwork = 2, DoubleRoll = 1, QuickDraw = 1 })
		b.slots["2"] = "DoubleRoll"
		b.slots["1"] = "DoubleJump"
		b.slots["3"] = "QuickDraw"
		expect.deepEqual(SkillRules.slotted(b, "augment", 4), { "DoubleJump", "DoubleRoll" })
		expect.deepEqual(SkillRules.slotted(b, "augment", 1), { "DoubleJump" })
	end)

	t.test("a skill left in slot 5 after the pass lapses does nothing", function()
		local b = build({ Jump = 2, DoubleJump = 1 })
		b.slots["5"] = "DoubleJump"
		expect.deepEqual(SkillRules.slotted(b, "augment", SkillRules.slotCount(30, false)), {})
		expect.deepEqual(SkillRules.slotted(b, "augment", SkillRules.slotCount(30, true)), { "DoubleJump" })
	end)

	t.test("tree totals and the profession gate at level 2", function()
		local b = build({ Jump = 2, DoubleJump = 1, SteadyHand = 1 })
		expect.equal(SkillRules.treeRanks(b, "body"), 4)
		expect.equal(SkillRules.treeRanks(b, "crafting"), 0)
		b.professions.mining.level = 1
		expect.equal(SkillRules.addProblem(b, "SureSwing", 30), "points")
		b.professions.mining.level = 2
		expect.equal(SkillRules.addProblem(b, "SureSwing", 30), nil)
		expect.throws(function()
			SkillRules.addProfessionXp(b, "Mining", 10)
		end)
	end)

	t.test("repair keeps what is valid and drops the rest", function()
		expect.deepEqual(SkillRules.repair(nil), SkillRules.fresh())
		expect.deepEqual(SkillRules.repair("x"), SkillRules.fresh())
		local fixed = SkillRules.repair({
			ranks = { Jump = 9, Gone = 2, Stamina = -1, Speed = 1.7, DoubleJump = 1, LastLight = 1, PowderKeg = 1 },
			milestones = { act1 = true, bad = "yes" },
			slots = { [1] = "DoubleJump", ["2"] = "Stamina", ["3"] = "LastLight", ["4"] = "PowderKeg", ["5"] = "Gone" },
			freeRespecUsed = true,
			respecTokens = 0 / 0,
			professions = { mining = { level = 50, xp = -3 } },
		})
		expect.deepEqual(fixed.ranks, { Jump = 3, Speed = 1, DoubleJump = 1, LastLight = 1, PowderKeg = 1 })
		expect.deepEqual(fixed.milestones, { act1 = true })
		expect.deepEqual(fixed.slots, { ["1"] = "DoubleJump", ["3"] = "LastLight" })
		expect.equal(fixed.freeRespecUsed, true)
		expect.equal(fixed.respecTokens, 0)
		expect.deepEqual(fixed.professions.mining, { level = SkillTrees.PROFESSION_CAP, xp = 0 })
	end)

	t.test("a build that no longer fits its gates is found", function()
		local b = build({ MarkForDeath = 1 })
		expect.equal(SkillRules.brokenTree(b, "combat", 30), "MarkForDeath")
		expect.equal(SkillRules.brokenTree(build({ SteadyHand = 3, MarkForDeath = 1 }), "combat", 30), nil)
	end)
end
