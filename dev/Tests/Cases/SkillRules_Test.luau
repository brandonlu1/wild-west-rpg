-- Tests for ReplicatedStorage.Shared.Progression.SkillRules over Tables.SkillTrees:
-- the trees add up as the design says, points come from levels, every gate
-- (level, the stat below) holds, skills unlock by their stat's rank and a
-- level and are never bought, new unlocks are worn once, slots open by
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

	t.test("the tab's columns: Quick 15 to fill, Tough 15, Sharp 5, Blade waits for melee; skills are free", function()
		for tree, cost in { quick = 15, tough = 15, sharp = 5, blade = 0 } do
			expect.equal(tree .. " " .. maxPoints(function(n)
				return n.tree == tree
			end), tree .. " " .. cost)
		end
		expect.deepEqual(SkillTrees.TAB_TREES, { "quick", "tough", "sharp", "blade" })
	end)

	t.test("in each column a stat needs the one below; a skill sits on one stat of its column, on its track", function()
		for _, tree in SkillTrees.TAB_TREES do
			local below = nil
			for _, id in SkillTrees.trees[tree].order do
				local node = nodes[id]
				expect.equal(SkillTrees.trees[tree].pool, "skill")
				if node.kind == "stat" then
					expect.deepEqual(node.needs, if below then { [below] = 1 } else nil)
					below = id
				else
					expect.equal(node.kind, "augment")
					expect.equal(node.maxRank, 0)
					expect.equal(node.cost, 0)
					local offs = 0
					for need, rank in node.needs do
						offs += 1
						expect.equal(nodes[need].tree, tree)
						expect.equal(nodes[need].kind, "stat")
						expect.truthy(rank >= 1 and rank <= nodes[need].maxRank)
					end
					expect.equal(offs, 1)
				end
			end
		end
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

	t.test("the tab's trees share the skill pool", function()
		local b = build({ Focus = 3, Toughness = 2 })
		expect.deepEqual({ SkillRules.points(b, "skill", at(6)) }, { 5, 5, 0 })
		expect.equal(SkillRules.addRank(b, "Speed", at(6)), "not enough points")
		expect.equal(b.ranks.Speed, nil)
	end)

	t.test("a stat needs a rank in the one below; top rank and unknown skills are refused", function()
		expect.equal(SkillRules.addRank(build(), "Jump", at(30)), "needs a skill")
		local ready = build({ Speed = 1 })
		expect.equal(SkillRules.addRank(ready, "Jump", at(3)), nil) -- no level gate on the stats
		expect.equal(ready.ranks.Jump, 1)
		expect.equal(SkillRules.addRank(build({ Speed = 5 }), "Speed", at(30)), "top rank")
		expect.equal(SkillRules.addRank(build(), "NoSuchSkill", at(30)), "no such skill")
	end)

	t.test("a skill unlocks by its stat's rank and a level, and is never bought; professions need their own level", function()
		expect.equal(SkillRules.lockProblem(build({ Jump = 2 }), "DoubleJump", at(30)), "needs a skill")
		expect.equal(SkillRules.lockProblem(build({ Jump = 3 }), "DoubleJump", at(7)), "level too low")
		expect.equal(SkillRules.lockProblem(build({ Jump = 3 }), "DoubleJump", at(8)), nil)
		expect.equal(SkillRules.lockProblem(build({ Footwork = 3 }), "DoubleRoll", at(11)), "level too low")
		expect.equal(SkillRules.lockProblem(build({ Footwork = 3 }), "DoubleRoll", at(12)), nil)
		expect.equal(SkillRules.lockProblem(build({ Focus = 2 }), "SteadyAim", at(30)), "needs a skill")
		expect.deepEqual(SkillRules.unlocked(build({ Jump = 3, Focus = 3 }), at(8)), { DoubleJump = true, SteadyAim = true })
		local b = build({ Speed = 1, Jump = 3 })
		expect.equal(SkillRules.addRank(b, "DoubleJump", at(30)), "unlocks by itself")
		expect.equal(b.ranks.DoubleJump, nil)
		expect.equal(SkillRules.addRank(build(), "SureSwing", at(30, 1)), "level too low")
		expect.equal(SkillRules.addRank(build(), "SureSwing", at(30, 2)), nil)
	end)

	t.test("a rank another stat needs can't be taken back; one a worn skill needs takes the skill off", function()
		local b = build({ Speed = 1, Jump = 3 })
		b.slots["1"] = "DoubleJump"
		expect.equal(SkillRules.removeRank(b, "Speed", at(30)), "needed by another")
		expect.equal(SkillRules.removeRank(b, "Jump", at(30)), nil)
		expect.equal(b.ranks.Jump, 2)
		expect.equal(b.slots["1"], nil) -- Double Jump locked again
		expect.equal(SkillRules.removeRank(b, "Stamina", at(30)), "no rank")
		expect.equal(SkillRules.removeRank(build({ Speed = 1, Jump = 1 }), "Speed", at(30)), "needed by another")
	end)

	t.test("new unlocks are worn in free slots in tab order, once; one taken off stays off", function()
		local b = build({ Speed = 1, Jump = 3, Footwork = 3, Focus = 3 })
		expect.deepEqual(SkillRules.wearNew(b, {}, at(12), 1), {
			{ id = "Roll", byHand = true }, -- it swaps the dodge, so only the player wears it
			{ id = "DoubleJump", slot = 1 },
			{ id = "DoubleRoll", byHand = true }, -- an upgrade of Roll, which isn't worn
			{ id = "SteadyAim" }, -- no free slot
		})
		local seen = SkillRules.unlocked(b, at(12))
		expect.deepEqual(SkillRules.wearNew(b, seen, at(12), 1), {})
		expect.equal(SkillRules.clearSlot(b, 1), nil)
		expect.deepEqual(SkillRules.wearNew(b, seen, at(12), 1), {})
		expect.equal(b.slots["1"], nil)
		-- a level up unlocks it too
		local waiting = build({ Speed = 1, Jump = 3 })
		expect.deepEqual(SkillRules.wearNew(waiting, SkillRules.unlocked(waiting, at(7)), at(8), 4), { { id = "DoubleJump", slot = 1 } })
	end)

	t.test("Roll unlocks at Speed rank 1 and is worn by hand; Double Roll wears itself only beside it", function()
		expect.equal(SkillRules.lockProblem(build(), "Roll", at(1)), "needs a skill")
		local b = build({ Speed = 1, Jump = 1, Footwork = 2 })
		expect.deepEqual(SkillRules.wearNew(b, {}, at(12), 4), { { id = "Roll", byHand = true } })
		expect.deepEqual(b.slots, {})
		expect.equal(SkillRules.assign(b, "Roll", 1, 4, at(12)), nil)
		local seen = SkillRules.unlocked(b, at(12))
		b.ranks.Footwork = 3
		expect.deepEqual(SkillRules.wearNew(b, seen, at(12), 4), { { id = "DoubleRoll", slot = 2 } })
	end)

	t.test("slots open at levels 1, 1, 5, 10; the pass adds one", function()
		expect.equal(SkillRules.slotCount(1, false), 2)
		expect.equal(SkillRules.slotCount(5, false), 3)
		expect.equal(SkillRules.slotCount(10, false), 4)
		expect.equal(SkillRules.slotCount(10, true), 5)
	end)

	t.test("slots take unlocked augments; assigning moves", function()
		local b = build({ Speed = 1, Jump = 3, Stamina = 1 })
		expect.equal(SkillRules.assign(b, "DoubleJump", 1, 4, at(30)), nil)
		expect.equal(SkillRules.assign(b, "DoubleJump", 2, 4, at(30)), nil)
		expect.deepEqual(b.slots, { ["2"] = "DoubleJump" })
		expect.equal(SkillRules.assign(b, "Stamina", 1, 4, at(30)), "not slottable")
		expect.equal(SkillRules.assign(b, "DoubleRoll", 1, 4, at(30)), "locked")
		expect.equal(SkillRules.assign(b, "DoubleJump", 1, 4, at(7)), "locked") -- below its level
		expect.equal(SkillRules.assign(b, "DoubleJump", 5, 4, at(30)), "slot closed")
		expect.equal(SkillRules.clearSlot(b, 2), nil)
		expect.equal(SkillRules.clearSlot(b, 2), "slot empty")
	end)

	t.test("only open slots count: a skill left in slot 5 after the pass lapses does nothing", function()
		local b = build({ Jump = 3, Footwork = 3 })
		b.slots["2"] = "DoubleRoll"
		b.slots["1"] = "DoubleJump"
		b.slots["5"] = "DoubleJump"
		expect.deepEqual(SkillRules.slotted(b, "augment", 1), { "DoubleJump" })
		expect.deepEqual(SkillRules.slotted(b, "augment", 4), { "DoubleJump", "DoubleRoll" })
	end)

	t.test("respec: first free, then a token, then Robux; it refunds one tree and pays", function()
		local b = build({ Speed = 1, Jump = 3, Focus = 2, SureSwing = 1 })
		b.slots["1"] = "DoubleJump"
		expect.equal(SkillRules.respec(b, "apothecary"), "nothing to refund")
		expect.equal(SkillRules.respec(b, "nope"), "no such tree")
		expect.equal(b.freeRespecUsed, false)
		expect.equal(SkillRules.respec(b, "quick"), nil)
		expect.equal(b.freeRespecUsed, true)
		expect.equal(b.ranks.Jump, nil)
		expect.equal(b.slots["1"], nil)
		expect.equal(b.ranks.Focus, 2)
		expect.equal(SkillRules.respec(b, "sharp"), "respec costs robux")
		expect.equal(b.ranks.Focus, 2)
		b.respecTokens = 1
		expect.equal(SkillRules.respecPrice(b), "token")
		expect.equal(SkillRules.respec(b, "sharp"), nil)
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
		local b = build({ Toughness = 5, Speed = 2, SureSwing = 1 })
		expect.equal(SkillRules.statBonus(b, "maxHealth"), 30)
		expect.near(SkillRules.statBonus(b, "runSpeed"), 0.04)
		expect.near(SkillRules.statBonus(b, "swingWindow"), 0.15)
		expect.equal(SkillRules.statBonus(b, "nothing"), 0)
	end)

	t.test("repair keeps what is valid, drops the rest (bought skills are refunded) and says what it fixed", function()
		local empty, none = SkillRules.repair(nil, at(30))
		expect.deepEqual(empty, SkillRules.fresh())
		expect.equal(#none, 0)
		local fixed, fixes = SkillRules.repair({
			ranks = { Jump = 9, Gone = 2, Speed = 1.7, DoubleJump = 1, Focus = 3, SteadyAim = 1 },
			milestones = { act1_end = true, bad = "yes", act9 = true },
			slots = { ["1"] = "DoubleJump", ["2"] = "Speed", ["3"] = "SteadyAim", ["4"] = 7, ["5"] = "Gone" },
			freeRespecUsed = true,
			respecTokens = 0 / 0,
		}, at(30))
		expect.deepEqual(fixed.ranks, { Jump = 5, Speed = 1, Focus = 3 })
		expect.deepEqual(fixed.milestones, { act1_end = true }) -- only SkillTrees.MILESTONES
		expect.deepEqual(fixed.slots, { ["1"] = "DoubleJump", ["3"] = "SteadyAim" }) -- still unlocked, so still worn
		expect.equal(fixed.freeRespecUsed, true)
		expect.equal(fixed.respecTokens, 0)
		expect.equal(#fixes, 10) -- Jump, Gone, Speed, DoubleJump, SteadyAim, slots 2, 4, 5, milestones bad and act9
	end)

	t.test("repair refunds a tree that breaks its gates, and a pool spent past its points", function()
		local broken = SkillRules.repair({ ranks = { Jump = 1, Toughness = 2 } }, at(30)) -- Jump without Speed
		expect.equal(broken.ranks.Jump, nil)
		expect.equal(broken.ranks.Toughness, 2)
		local over, fixes = SkillRules.repair({ ranks = { Toughness = 3, Speed = 3, Focus = 3, SureSwing = 1 } }, at(5, 2))
		expect.equal(over.ranks.Toughness, nil)
		expect.equal(over.ranks.Focus, nil)
		expect.equal(over.ranks.SureSwing, 1) -- the mining pool was fine
		expect.truthy(#fixes >= 1)
	end)

	local CAPS = { skill = 30, mining = 20, gunsmithing = 20, leatherworking = 20, apothecary = 20 }

	t.test("maxOut at the caps buys every rank; tester points cover only what a pool can't earn", function()
		local b = SkillRules.fresh()
		local fellShort = SkillRules.maxOut(b, CAPS)
		expect.deepEqual(fellShort, {})
		for id, node in nodes do
			expect.equal(b.ranks[id] or 0, node.maxRank) -- skills have none
		end
		local skillCost = maxPoints(function(node)
			return SkillTrees.trees[node.tree].pool == "skill"
		end)
		local short = skillCost - (CAPS.skill - 1)
		expect.equal(b.testerPoints.skill, if short > 0 then short else nil)
		expect.equal(b.testerPoints.mining, nil) -- level 20 earns more than the Mining tree costs
		local _, _, free = SkillRules.points(b, "skill", CAPS)
		expect.equal(free, math.max(0, -short))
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
