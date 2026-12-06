-- Tests for ReplicatedStorage.Shared.Progression.Levels and its tables: the
-- design p4 curve and pacing, the level-gap rule, the price table, levels
-- rolling into Renown past the cap, and repairing a broken save.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Levels = require(ReplicatedStorage.Shared.Progression.Levels)
	local Experience = require(ReplicatedStorage.Shared.Tables.Experience)
	local NpcTypes = require(ReplicatedStorage.Shared.Tables.NpcTypes)
	local Renown = require(ReplicatedStorage.Shared.Tables.Renown)
	local Screens = require(ReplicatedStorage.Shared.Screens)
	local expect = t.expect

	local CAP = Experience.CAP

	-- Hours of play from level 1 to `level` at the design's pace.
	local function hoursTo(level: number): number
		local kills = 0
		for l = 1, level - 1 do
			kills += Levels.toNext(l) / Levels.killWorth(l)
		end
		return kills / Experience.KILLS_PER_MINUTE / 60
	end

	t.test("an enemy is worth 10 + 3 x its level", function()
		expect.equal(Levels.killWorth(1), 13)
		expect.equal(Levels.killWorth(10), 40)
		expect.equal(Levels.killWorth(30), 100)
	end)

	t.test("level 1 takes 40 kills, each level 12 more", function()
		expect.equal(Levels.toNext(1), 40 * 13)
		expect.equal(Levels.toNext(2), 52 * 16)
		expect.equal(Levels.toNext(29), 376 * 97)
	end)

	t.test("the pacing matches design p4: 10 at 2.2 h, 20 at 7.8 h, the cap at 16.8 h", function()
		expect.near(hoursTo(10), 2.2, 0.05)
		expect.near(hoursTo(20), 7.8, 0.05)
		expect.near(hoursTo(CAP), 16.8, 0.05)
	end)

	t.test("full XP up to 4 levels below, a quarter at 5 to 7, none at 8+", function()
		expect.equal(Levels.gapShare(10, 15), 1) -- above you
		expect.equal(Levels.gapShare(10, 10), 1)
		expect.equal(Levels.gapShare(10, 6), 1)
		expect.equal(Levels.gapShare(10, 5), 0.25)
		expect.equal(Levels.gapShare(10, 3), 0.25)
		expect.equal(Levels.gapShare(10, 2), 0)
		expect.equal(Levels.gapShare(30, 1), 0)
	end)

	t.test("a creature pays its tier's kills at its level, cut by the gap", function()
		expect.equal(Levels.forCreature(5, 5, "grind"), 25)
		expect.equal(Levels.forCreature(5, 9, "elite"), 4 * 37)
		expect.equal(Levels.forCreature(18, 18, "miniboss"), 15 * 64)
		expect.equal(Levels.forCreature(25, 25, "boss"), 40 * 85)
		expect.equal(Levels.forCreature(10, 5, "grind"), math.round(25 * 0.25))
		expect.equal(Levels.forCreature(13, 5, "grind"), 0)
		expect.throws(function()
			Levels.forCreature(5, 5, "dragon" :: any)
		end)
	end)

	t.test("enemies far above you pay as if only OVER_GAP levels above", function()
		local over = Experience.OVER_GAP
		expect.equal(Levels.forCreature(25, 25 + over, "boss"), 40 * Levels.killWorth(25 + over))
		expect.equal(Levels.forCreature(1, 40, "boss"), 40 * Levels.killWorth(1 + over))
		expect.equal(Levels.forCreature(5, 14, "elite"), 4 * Levels.killWorth(5 + over))
	end)

	t.test("quests, events, discoveries and mining are priced in kills at your level", function()
		expect.equal(Levels.forSource(1, "storyQuest"), 25 * 13)
		expect.equal(Levels.forSource(10, "sideQuest"), 15 * 40)
		expect.equal(Levels.forSource(10, "dungeon"), 60 * 40)
		expect.equal(Levels.forSource(10, "worldEvent"), 20 * 40)
		expect.equal(Levels.forSource(10, "discovery"), 5 * 40)
		expect.equal(Levels.forSource(10, "mining"), 40)
		expect.throws(function()
			Levels.forSource(10, "killingPlayers")
		end)
	end)

	t.test("adding XP fills a level, then the next, keeping the rest", function()
		local p, levels, renown = Levels.add(Levels.fresh(), 519)
		expect.deepEqual(p, { level = 1, xp = 519, renown = 0 })
		expect.equal(levels, 0)
		p, levels = Levels.add(p, 1)
		expect.deepEqual(p, { level = 2, xp = 0, renown = 0 })
		expect.equal(levels, 1)
		p, levels, renown = Levels.add(Levels.fresh(), 520 + 832 + 7)
		expect.deepEqual(p, { level = 3, xp = 7, renown = 0 })
		expect.equal(levels, 2)
		expect.equal(renown, 0)
	end)

	t.test("past the cap XP fills Renown levels", function()
		local cost = Levels.toNext(CAP)
		expect.equal(cost, Experience.RENOWN_KILLS * 100)
		local start = { level = CAP - 1, xp = 0, renown = 0 }
		local p, levels, renown = Levels.add(start, Levels.toNext(CAP - 1) + cost * 2 + 5)
		expect.deepEqual(p, { level = CAP, xp = 5, renown = 2 })
		expect.equal(levels, 1)
		expect.equal(renown, 2)
		p, levels, renown = Levels.add(p, cost * 1000)
		expect.deepEqual(p, { level = CAP, xp = 5, renown = 1002 })
		expect.equal(levels, 0)
		expect.equal(renown, 1000)
	end)

	t.test("adding refuses negative, fractional and NaN XP", function()
		expect.throws(function()
			Levels.add(Levels.fresh(), -1)
		end)
		expect.throws(function()
			Levels.add(Levels.fresh(), 1.5)
		end)
		expect.throws(function()
			Levels.add(Levels.fresh(), 0 / 0)
		end)
		expect.throws(function()
			Levels.add(Levels.fresh(), math.huge)
		end)
	end)

	t.test("repair turns any saved value into valid progress", function()
		expect.deepEqual(Levels.repair(nil), Levels.fresh())
		expect.deepEqual(Levels.repair("level 9"), Levels.fresh())
		expect.deepEqual(Levels.repair({ level = "x", xp = 0 / 0, renown = -3 }), Levels.fresh())
		expect.deepEqual(Levels.repair({ level = 99, xp = 12.7, renown = 4 }), { level = CAP, xp = 12, renown = 4 })
		expect.deepEqual(Levels.repair({ level = 1, xp = 525 }), { level = 2, xp = 5, renown = 0 })
		local huge = Levels.repair({ level = 1, xp = math.huge })
		expect.equal(huge.level, CAP)
		expect.truthy(huge.xp < Levels.toNext(CAP))
	end)

	t.test("the HUD gets the shape the Level bit's sample has", function()
		local data = Levels.hud({ level = 12, xp = 340, renown = 0 })
		expect.deepEqual(data, { level = 12, xp = 340, xpMax = Levels.toNext(12), renown = 0 })
		local sample = Screens.get("Level").sample
		for key in sample do
			expect.truthy(data[key] ~= nil)
		end
	end)

	t.test("every creature has a reward tier; practice targets pay nothing", function()
		for key, row in NpcTypes do
			local ok = row.reward == "none" or Experience.creatures[row.reward] ~= nil
			if not ok then
				error(`{key} has reward '{tostring(row.reward)}'`)
			end
		end
		expect.equal(NpcTypes.TrainingDummy.reward, "none")
		expect.equal(NpcTypes.StrawBandit.reward, "none")
		expect.equal(NpcTypes.BountyTarget.reward, "none")
	end)

	t.test("Renown rewards climb, one per Renown level, titles and cosmetics only", function()
		local last = 0
		for _, reward in Renown.rewards do
			expect.truthy(reward.renown > last)
			expect.truthy(reward.kind == "title" or reward.kind == "cosmetic")
			expect.truthy(#reward.name > 0)
			last = reward.renown
		end
	end)

	t.test("Renown.between lists the rewards crossed, in order, none twice", function()
		local first, second = Renown.rewards[1], Renown.rewards[2]
		local crossed = Renown.between(first.renown - 1, second.renown)
		expect.equal(#crossed, 2)
		expect.equal(crossed[1], first)
		expect.equal(crossed[2], second)
		expect.equal(#Renown.between(second.renown, second.renown), 0)
		expect.equal(#Renown.between(1000, 2000), 0)
	end)
end
