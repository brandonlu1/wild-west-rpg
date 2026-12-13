-- Tests for ReplicatedStorage.Shared.Progression.SkillRules over Tables.SkillTrees:
-- the trees add up as the design says, points come from levels, every gate
-- (level, branch points, the skill above, stat ranks) holds, slots open by
-- level, respecs refund one tree and pay for it, and broken saves are repaired.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local SkillRules = require(ReplicatedStorage.Shared.Progression.SkillRules)
	local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)
	local expect = t.expect
	local nodes = SkillTrees.nodes

	local function at(level, mining, gunsmithing)
		return { skill = level, mining = mining or 1, gunsmithing = gunsmithing or 1, leatherworking = 1, apothecary = 1 }
	end

	local function build(ranks)
		local b = SkillRules.fresh()
		for id, rank in ranks or {} do
			b.ranks[id] = rank
		end
		return b
	end

	local function maxPoints(keep)
		local sum = 0
		for _, node in nodes do
			if keep(node) then
				sum += node.maxRank * node.cost
			end
		end
		return sum
	end

	t.test("each combat branch takes 21 to fill; Body takes 33", function()
		for _, branch in { "Gunslinger", "Desperado", "Frontier" } do
			expect.equal(maxPoints(function(n)
				return n.branch == branch
			end), 21)
		end
		expect.equal(maxPoints(function(n)
			return n.tree == "body"
		end), 33)
		expect.equal(nodes.LastLight.cost, 3)
		expect.deepEqual(nodes.LastLight.needsAny, { "TwoGunStyle", "DeadeyeFocus" })
	end)

	t.test("skill points: one a level from 2, plus up to 3 milestones: 32 at 30", function()
		local b = build()
		expect.equal(select(1, SkillRules.points(b, "skill", at(1))), 0)
		expect.equal(select(1, SkillRules.points(b, "skill", at(30))), 29)
		for i = 1, 5 do
			b.milestones["m" .. i] = true
		end
		expect.equal(select(1, SkillRules.points(b, "skill", at(30))), 32)
		expect.equal(select(1, SkillRules.points(b, "mining", at(30, 6))), 5)
		expect.equal(select(1, SkillRules.points(b, "gunsmithing", at(30, 1, 9))), 8)
		expect.equal(select(1, SkillRules.points(b, "apothecary", at(30))), 0)
	end)

	t.test("combat and body share the skill pool", function()
		local b = build({ SteadyHand = 3, Stamina = 2 })
		expect.deepEqual({ SkillRules.points(b, "skill", at(6)) }, { 5, 5, 0 })
		expect.equal(SkillRules.addRank(b, "Jump", at(6)), "not enough points")
		expect.equal(b.ranks.Jump, nil)
	end)

	t.test("a tier needs lower points in the branch and a level; a skill needs the one above", function()
		expect.equal(SkillRules.addRank(build(), "MarkForDeath", at(30)), "branch points")
		expect.equal(SkillRules.addRank(build({ FastHands = 3 }), "MarkForDeath", at(30)), "needs a skill")
		local early = build({ SteadyHand = 3 })
		early.milestones = { a = true, b = true, c = true } -- points to spare, so the level is what stops it
		expect.equal(SkillRules.addRank(early, "MarkForDeath", at(4)), "level too low")
		local ready = build({ SteadyHand = 3 })
		expect.equal(SkillRules.addRank(ready, "MarkForDeath", at(5)), nil)
		expect.equal(ready.ranks.MarkForDeath, 1)
		expect.equal(SkillRules.addRank(build({ SteadyHand = 3 }), "SteadyHand", at(30)), "top rank")
		expect.equal(SkillRules.addRank(build(), "NoSuchSkill", at(30)), "no such skill")
	end)

	t.test("an ultimate needs 15 lower points, level 25, a tier-4 skill, and 3 points", function()
		local ranks = { SteadyHand = 3, FastHands = 3, MarkForDeath = 2, CalledShot = 2, TrickShot = 2, QuickDraw = 2, DeadeyeFocus = 1 }
		expect.equal(SkillRules.addRank(build(ranks), "LastLight", at(24)), "level too low")
		expect.equal(SkillRules.addRank(build(ranks), "LastLight", at(30)), nil)
		local noTop = build(ranks)
		noTop.ranks.DeadeyeFocus = nil
		expect.equal(SkillRules.addRank(noTop, "LastLight", at(30)), "branch points")
		local short = build(ranks)
		short.ranks.DeadeyeFocus = 3
		for id, rank in { Stamina = 3, Jump = 2, Toughness = 3, Speed = 2 } do
			short.ranks[id] = rank
		end
		-- 17 combat + 10 body = 27 of 29 spent: 2 free, an ultimate costs 3
		expect.equal(SkillRules.addRank(short, "LastLight", at(30)), "not enough points")
	end)

	t.test("an augment needs its stat ranks and a level; professions need their own level", function()
		expect.equal(SkillRules.addRank(build({ Jump = 1 }), "DoubleJump", at(30)), "needs a skill")
		expect.equal(SkillRules.addRank(build({ Jump = 2 }), "DoubleJump", at(7)), "level too low")
		expect.equal(SkillRules.addRank(build({ Jump = 2 }), "DoubleJump", at(8)), nil)
		expect.equal(SkillRules.addRank(build({ Footwork = 3 }), "FlashStep", at(30)), "needs a skill")
		expect.equal(SkillRules.addRank(build({ Footwork = 3, Speed = 2 }), "FlashStep", at(30)), nil)
		expect.equal(SkillRules.addRank(build(), "SureSwing", at(30, 1)), "level too low")
		expect.equal(SkillRules.addRank(build(), "SureSwing", at(30, 2)), nil)
	end)

	t.test("a rank another skill depends on can't be taken back; the last rank leaves its slot", function()
		local b = build({ Jump = 2, DoubleJump = 1 })
		b.slots["1"] = "DoubleJump"
		expect.equal(SkillRules.removeRank(b, "Jump", at(30)), "needed by another")
		expect.equal(b.ranks.Jump, 2)
		expect.equal(SkillRules.removeRank(b, "DoubleJump", at(30)), nil)
		expect.equal(b.ranks.DoubleJump, nil)
		expect.equal(b.slots["1"], nil)
		expect.equal(SkillRules.removeRank(b, "Stamina", at(30)), "no rank")
		expect.equal(SkillRules.removeRank(build({ SteadyHand = 3, MarkForDeath = 1 }), "SteadyHand", at(30)), "needed by another")
	end)

	t.test("slots open at levels 1, 1, 5, 10; the pass adds one", function()
		expect.equal(SkillRules.slotCount(1, false), 2)
		expect.equal(SkillRules.slotCount(5, false), 3)
		expect.equal(SkillRules.slotCount(10, false), 4)
		expect.equal(SkillRules.slotCount(10, true), 5)
	end)

	t.test("slots take owned actives, augments and one ultimate; assigning moves", function()
		local b = build({ Jump = 2, DoubleJump = 1, Stamina = 1, QuickDraw = 1, LastLight = 1, PowderKeg = 1 })
		expect.equal(SkillRules.assign(b, "DoubleJump", 1, 4), nil)
		expect.equal(SkillRules.assign(b, "DoubleJump", 2, 4), nil)
		expect.deepEqual(b.slots, { ["2"] = "DoubleJump" })
		expect.equal(SkillRules.assign(b, "Stamina", 1, 4), "not slottable")
		expect.equal(SkillRules.assign(b, "FlashStep", 1, 4), "not learned")
		expect.equal(SkillRules.assign(b, "QuickDraw", 5, 4), "slot closed")
		expect.equal(SkillRules.assign(b, "LastLight", 1, 4), nil)
		expect.equal(SkillRules.assign(b, "PowderKeg", 3, 4), "one ultimate")
		expect.equal(SkillRules.assign(b, "PowderKeg", 1, 4), nil) -- replaces it in the same slot
		expect.equal(SkillRules.clearSlot(b, 1), nil)
		expect.equal(SkillRules.clearSlot(b, 1), "slot empty")
	end)

	t.test("only open slots count: a skill left in slot 5 after the pass lapses does nothing", function()
		local b = build({ Jump = 2, DoubleJump = 1, Footwork = 2, DoubleRoll = 1 })
		b.slots["2"] = "DoubleRoll"
		b.slots["1"] = "DoubleJump"
		b.slots["5"] = "DoubleJump"
		expect.deepEqual(SkillRules.slotted(b, "augment", 1), { "DoubleJump" })
		expect.deepEqual(SkillRules.slotted(b, "augment", 4), { "DoubleJump", "DoubleRoll" })
	end)

	t.test("respec: first free, then a token, then Robux; it refunds one tree and pays", function()
		local b = build({ Jump = 2, DoubleJump = 1, SteadyHand = 2, SureSwing = 1 })
		b.slots["1"] = "DoubleJump"
		expect.equal(SkillRules.respec(b, "apothecary"), "nothing to refund")
		expect.equal(SkillRules.respec(b, "nope"), "no such tree")
		expect.equal(b.freeRespecUsed, false)
		expect.equal(SkillRules.respec(b, "body"), nil)
		expect.equal(b.freeRespecUsed, true)
		expect.equal(b.ranks.Jump, nil)
		expect.equal(b.slots["1"], nil)
		expect.equal(b.ranks.SteadyHand, 2)
		expect.equal(SkillRules.respec(b, "combat"), "respec costs robux")
		expect.equal(b.ranks.SteadyHand, 2)
		b.respecTokens = 1
		expect.equal(SkillRules.respecPrice(b), "token")
		expect.equal(SkillRules.respec(b, "combat"), nil)
		expect.equal(b.respecTokens, 0)
		expect.equal(b.ranks.SureSwing, 1)
	end)

	t.test("the three trades: their own trees, pools and gates", function()
		for _, trade in { "gunsmithing", "leatherworking", "apothecary" } do
			expect.equal(SkillTrees.trees[trade].pool, trade)
			expect.equal(#SkillTrees.trees[trade].order, 7)
		end
		expect.equal(SkillRules.addRank(build(), "GunPartsI", at(30, 1, 1)), "level too low")
		expect.equal(SkillRules.addRank(build(), "GunPartsI", at(30, 1, 2)), nil)
		expect.equal(SkillRules.addRank(build({ GunPartsI = 1 }), "GunPartsII", at(30, 1, 7)), "level too low")
		expect.equal(SkillRules.addRank(build(), "GunPartsII", at(30, 1, 9)), "needs a skill")
		-- leatherworking points are its own: its one point is spent, while gunsmithing has 7 free
		local b = build({ GunPartsI = 1, PatternsI = 1 })
		local levels = { skill = 30, mining = 1, gunsmithing = 9, leatherworking = 3, apothecary = 1 }
		expect.equal(SkillRules.addRank(b, "ThriftyHides", levels), nil)
		expect.equal(SkillRules.addRank(b, "ThriftyHides", levels), "not enough points")
	end)

	t.test("each trade's bonuses stay its own", function()
		local b = build({ ThriftyBench = 1, ThriftyHides = 3, ThriftyHerbs = 2 })
		expect.near(SkillRules.statBonus(b, "gunKeepMaterial"), 0.1)
		expect.near(SkillRules.statBonus(b, "hideKeepMaterial"), 0.3)
		expect.near(SkillRules.statBonus(b, "herbKeepMaterial"), 0.2)
		expect.equal(SkillRules.statBonus(b, "keepMaterial"), 0)
		local stats = {}
		for _, node in nodes do
			if node.effect and SkillTrees.trees[node.tree].pool ~= "skill" then
				local owner = stats[node.effect.stat]
				expect.truthy(owner == nil or owner == node.tree) -- no stat shared by two professions
				stats[node.effect.stat] = node.tree
			end
		end
	end)

	t.test("addProblem says why one more rank can't be bought, and changes nothing", function()
		local b = build({ SureSwing = 3 })
		expect.equal(SkillRules.addProblem(b, "SureSwing", at(1, 5)), "top rank")
		expect.equal(SkillRules.addProblem(b, "HardRock", at(1, 5)), "level too low")
		expect.equal(SkillRules.addProblem(b, "RichSeams", at(1, 4)), "not enough points") -- 3 points, all on Sure Swing
		expect.equal(SkillRules.addProblem(b, "RichSeams", at(1, 5)), nil)
		expect.equal(SkillRules.addProblem(b, "GunPartsII", at(1, 1, 9)), "needs a skill")
		expect.equal(SkillRules.addProblem(b, "Nope", at(1)), "no such skill")
		-- with no points left a gated skill still reads as gated (the screen shows a lock)
		expect.equal(SkillRules.addProblem(build({ SureSwing = 3, RichSeams = 1 }), "Blasting", at(1, 5)), "level too low")
		expect.equal(b.ranks.RichSeams, nil)
	end)

	t.test("stat bonuses sum owned stats and passives", function()
		local b = build({ Toughness = 3, Speed = 2, SureSwing = 1 })
		expect.equal(SkillRules.statBonus(b, "maxHealth"), 30)
		expect.near(SkillRules.statBonus(b, "runSpeed"), 0.06)
		expect.near(SkillRules.statBonus(b, "swingWindow"), 0.15)
		expect.equal(SkillRules.statBonus(b, "nothing"), 0)
	end)

	t.test("repair keeps what is valid, drops the rest and says what it fixed", function()
		local empty, none = SkillRules.repair(nil, at(30))
		expect.deepEqual(empty, SkillRules.fresh())
		expect.equal(#none, 0)
		local fixed, fixes = SkillRules.repair({
			ranks = { Jump = 9, Gone = 2, Speed = 1.7, DoubleJump = 1, SteadyHand = 3, FastHands = 3, MarkForDeath = 2, CalledShot = 2, TrickShot = 2, QuickDraw = 2, TwoGunStyle = 1, LastLight = 1 },
			milestones = { act1_end = true, bad = "yes", act9 = true },
			slots = { ["1"] = "DoubleJump", ["2"] = "Speed", ["3"] = "LastLight", ["4"] = 7, ["5"] = "Gone" },
			freeRespecUsed = true,
			respecTokens = 0 / 0,
		}, at(30))
		expect.deepEqual(fixed.ranks, { Jump = 3, Speed = 1, DoubleJump = 1, SteadyHand = 3, FastHands = 3, MarkForDeath = 2, CalledShot = 2, TrickShot = 2, QuickDraw = 2, TwoGunStyle = 1, LastLight = 1 })
		expect.deepEqual(fixed.milestones, { act1_end = true }) -- only SkillTrees.MILESTONES
		expect.deepEqual(fixed.slots, { ["1"] = "DoubleJump", ["3"] = "LastLight" })
		expect.equal(fixed.freeRespecUsed, true)
		expect.equal(fixed.respecTokens, 0)
		expect.equal(#fixes, 8) -- Jump, Gone, Speed, slots 2, 4, 5, milestones bad and act9
	end)

	t.test("repair refunds a tree that breaks its gates, and a pool spent past its points", function()
		local broken = SkillRules.repair({ ranks = { MarkForDeath = 1, Stamina = 2 } }, at(30))
		expect.equal(broken.ranks.MarkForDeath, nil)
		expect.equal(broken.ranks.Stamina, 2)
		local over, fixes = SkillRules.repair({ ranks = { Stamina = 3, Jump = 3, SteadyHand = 3, FastHands = 3, SureSwing = 1 } }, at(5, 2))
		expect.equal(over.ranks.Stamina, nil)
		expect.equal(over.ranks.SteadyHand, nil)
		expect.equal(over.ranks.SureSwing, 1) -- the mining pool was fine
		expect.truthy(#fixes >= 1)
	end)

	local CAPS = { skill = 30, mining = 20, gunsmithing = 20, leatherworking = 20, apothecary = 20 }

	t.test("maxOut at the caps buys every rank; tester points cover only what a pool can't earn", function()
		local b = SkillRules.fresh()
		local fellShort = SkillRules.maxOut(b, CAPS)
		expect.deepEqual(fellShort, {})
		for id, node in nodes do
			expect.equal(b.ranks[id], node.maxRank)
		end
		local skillCost = maxPoints(function(node)
			return SkillTrees.trees[node.tree].pool == "skill"
		end)
		expect.equal(b.testerPoints.skill, skillCost - (CAPS.skill - 1))
		expect.equal(b.testerPoints.mining, nil) -- level 20 earns more than the Mining tree costs
		local _, _, free = SkillRules.points(b, "skill", CAPS)
		expect.equal(free, 0)
	end)

	t.test("a maxed build survives repair, its tester points kept", function()
		local b = SkillRules.fresh()
		SkillRules.maxOut(b, CAPS)
		local repaired, fixes = SkillRules.repair(b, CAPS)
		expect.deepEqual(fixes, {})
		expect.deepEqual(repaired.ranks, b.ranks)
		expect.deepEqual(repaired.testerPoints, b.testerPoints)
	end)

	t.test("maxOut below the gates' levels says what fell short and why", function()
		local b = SkillRules.fresh()
		local fellShort = SkillRules.maxOut(b, at(10))
		expect.truthy(#fellShort > 0)
		for _, line in fellShort do
			expect.truthy(string.find(line, ": ", 1, true) ~= nil)
		end
	end)

	t.test("repair drops tester points for unknown pools and bad amounts", function()
		local fixed, fixes = SkillRules.repair({ testerPoints = { skill = 5, nope = 3, mining = -2, gunsmithing = 1.5 } }, at(30))
		expect.deepEqual(fixed.testerPoints, { skill = 5, gunsmithing = 1 }) -- a fraction is cut to a whole number
		expect.equal(#fixes, 3) -- nope, mining, gunsmithing
	end)
end
