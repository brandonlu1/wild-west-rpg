-- Tests for ReplicatedStorage.Shared.Quests (Conditions and Model) on a test
-- catalog, then checks of the real Tables.Quests against the game's other
-- tables: every name exists, no quest needs itself, every fact is declared
-- and set, and no repeatable quest pays more than buying its inputs costs.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Shared = ReplicatedStorage.Shared
	local C = require(Shared.Quests.Conditions)
	local Model = require(Shared.Quests.Model)
	local QuestTable = require(Shared.Tables.Quests)
	local Items = require(Shared.Tables.Items)
	local NpcTypes = require(Shared.Tables.NpcTypes)
	local FactTable = require(Shared.Tables.Facts)
	local Experience = require(Shared.Tables.Experience)
	local Townsfolk = require(Shared.Tables.Townsfolk)
	local Vendors = require(Shared.Tables.Vendors)
	local Screens = require(Shared.Screens)
	local Eagles = require(Shared.Tables.Eagles)
	local Places = require(Shared.Tables.Places)
	local Story = require(Shared.Tables.Story)
	local expect = t.expect

	local HOUR, DAY = 3600, 86400
	-- Monday 1 December 2025, 12:00 UTC.
	local MONDAY_NOON = 1764590400

	local CATALOG = {
		Story = { name = "Story", kind = "Story", autoStart = true, checklist = { C.kills({ "Gunslinger" }, 2) }, rewards = { dollars = 60, facts = { "Broke" } } },
		Hides = { name = "Hides", kind = "Daily job", giver = "trapper", turnIn = "trapper", turnInText = "Bring them", checklist = { C.item("Hide", 3, true) }, repeats = "daily", rewards = { dollars = 10 } },
		Wolves = { name = "Wolves", kind = "Side", giver = "trapper", turnIn = "trapper", requires = { C.level(8), C.quest("Hides") }, tease = true, checklist = { C.kills({ "Wolf" }, 2), C.item("Pelt", 1, true) }, repeats = "weekly", rewards = { dollars = 50 } },
		Grind = { name = "Grind", kind = "Side", giver = "assayer", turnIn = "assayer", checklist = { C.item("Ore", 5, true) }, repeats = "always", times = 2, rewards = { dollars = 5 } },
		Slow = { name = "Slow", kind = "Side", checklist = { C.fact("Broke") }, repeats = { cooldown = HOUR }, rewards = {} },
		Hidden = { name = "Hidden", kind = "Side", giver = "trapper", requires = { C.level(50) }, checklist = {}, rewards = {} },
		Later = { name = "Later", kind = "Story", checklist = { C.kills({ "Bandit" }, 1) }, rewards = {}, waitingOn = "bandits" },
		Old = { name = "Old", kind = "Side", checklist = {}, rewards = {}, retired = true },
		Veteran = { name = "Veteran", kind = "Side", requires = { C.kills({ "Bear" }, 3) }, checklist = {}, rewards = {} },
	}
	local M = Model.make(CATALOG, 8)

	-- A world the checklist reads: change its fields to change what holds.
	local function world(data)
		local w = { level = 1, bag = {}, facts = {}, tallies = {}, horses = 0, unloaded = false }
		w.facts_ = {
			level = 0,
			bagCount = function(key)
				return w.bag[key] or 0
			end,
			doneCount = function(id)
				local done = data.done[id]
				return if done then done.n else 0
			end,
			fact = function(name)
				return w.facts[name] == true
			end,
			tally = function(npcType)
				if w.unloaded then
					return nil
				end
				return w.tallies[npcType] or 0
			end,
			horses = function()
				return w.horses
			end,
		}
		w.get = function()
			w.facts_.level = w.level
			return w.facts_
		end
		return w
	end

	-- Conditions ---------------------------------------------------------------------

	t.test("each condition kind checks what it says", function()
		local data = M.new()
		local w = world(data)
		w.level, w.bag.Hide, w.facts.Broke, w.horses = 9, 2, true, 1
		data.done.Hides = { n = 2, last = 0 }
		local f = w.get()
		expect.falsy(C.holds(C.item("Hide", 3), f))
		expect.truthy(C.holds(C.item("Hide", 2), f))
		expect.truthy(C.holds(C.level(9), f))
		expect.falsy(C.holds(C.level(10), f))
		expect.truthy(C.holds(C.quest("Hides", 2), f))
		expect.falsy(C.holds(C.quest("Hides", 3), f))
		expect.truthy(C.holds(C.fact("Broke"), f))
		expect.falsy(C.holds(C.fact("Other"), f))
		expect.truthy(C.holds(C.horses(), f))
		expect.truthy(C.holds(C.any(C.level(50), C.fact("Broke")), f))
		expect.falsy(C.holds(C.never(C.fact("Broke")), f))
	end)

	t.test("kills count from the baseline in a checklist, lifetime elsewhere", function()
		local w = world(M.new())
		w.tallies.Wolf, w.tallies.Coyote = 10, 4
		local f = w.get()
		local have, need = C.check(C.kills({ "Wolf", "Coyote" }, 5), f, { Wolf = 8, Coyote = 1 })
		expect.equal(have, 5)
		expect.equal(need, 5)
		expect.equal((C.check(C.kills({ "Wolf" }, 5), f, {})), 0) -- a target the baseline lacks counts from now
		expect.equal((C.check(C.kills({ "Wolf" }, 5), f, nil)), 10) -- no baseline (requires): lifetime
	end)

	t.test("a quest isn't taken while the kill tally hasn't loaded", function()
		local data = M.new()
		local w = world(data)
		w.unloaded = true
		local ok, err = M.take(data, "Story", w.get(), MONDAY_NOON)
		expect.falsy(ok)
		expect.equal(err, "not loaded")
		expect.equal(data.taken.Story, nil)
		w.unloaded = false
		expect.truthy(M.take(data, "Story", w.get(), MONDAY_NOON))
	end)

	t.test("killTargets finds creatures inside any and never", function()
		local targets = C.killTargets({ C.kills({ "Wolf" }, 1), C.any(C.kills({ "Coyote" }, 1), C.never(C.kills({ "Bear" }, 1))) })
		expect.deepEqual(targets, { "Wolf", "Coyote", "Bear" })
	end)

	-- Taking and statuses -------------------------------------------------------------

	t.test("taking notes the kill baseline and tracks it", function()
		local data = M.new()
		local w = world(data)
		w.tallies.Gunslinger = 7
		expect.equal(M.status(data, "Story", w.get(), MONDAY_NOON), "available")
		expect.truthy(M.take(data, "Story", w.get(), MONDAY_NOON))
		expect.equal(data.taken.Story.baseline.Gunslinger, 7)
		expect.equal(data.tracked[1], "Story")
		local ok, err = M.take(data, "Story", w.get(), MONDAY_NOON)
		expect.falsy(ok)
		expect.equal(err, "taken")
	end)

	t.test("requires lock a quest until they hold", function()
		local data = M.new()
		local w = world(data)
		expect.equal(M.status(data, "Wolves", w.get(), MONDAY_NOON), "locked")
		w.level = 8
		expect.equal(M.status(data, "Wolves", w.get(), MONDAY_NOON), "locked")
		data.done.Hides = { n = 1, last = 0 }
		expect.equal(M.status(data, "Wolves", w.get(), MONDAY_NOON), "available")
		expect.equal(#M.reasons("Wolves", world(M.new()).get()), 2)
	end)

	t.test("waiting and retired quests are never offered", function()
		local data = M.new()
		local w = world(data)
		expect.equal(M.status(data, "Later", w.get(), MONDAY_NOON), "waiting")
		expect.equal(M.status(data, "Old", w.get(), MONDAY_NOON), "retired")
		expect.falsy(M.take(data, "Later", w.get(), MONDAY_NOON))
		expect.equal(M.status(data, "Nope", w.get(), MONDAY_NOON), "unknown")
	end)

	-- Handing in ------------------------------------------------------------------------

	t.test("the checklist ticks live and hands in exactly once", function()
		local data = M.new()
		local w = world(data)
		w.level = 8
		data.done.Hides = { n = 1, last = 0 }
		w.tallies.Wolf = 3
		M.take(data, "Wolves", w.get(), MONDAY_NOON)
		expect.equal(M.status(data, "Wolves", w.get(), MONDAY_NOON), "taken")
		expect.equal(M.line(data, "Wolves", w.get()), "Wolf 0/2 · Pelt")
		w.tallies.Wolf = 5
		w.bag.Pelt = 1
		expect.equal(M.status(data, "Wolves", w.get(), MONDAY_NOON), "ready")
		local plan = M.plan(data, "Wolves", w.get())
		expect.equal(#plan.takes, 1)
		expect.equal(plan.takes[1].key, "Pelt")
		local rewards = M.finish(data, "Wolves", MONDAY_NOON)
		expect.equal(rewards.dollars, 50)
		expect.equal(M.finish(data, "Wolves", MONDAY_NOON), nil)
		expect.equal(data.done.Wolves.n, 1)
		expect.equal(data.taken.Wolves, nil)
		expect.equal(table.find(data.tracked, "Wolves"), nil)
	end)

	t.test("a plan is refused until the checklist holds", function()
		local data = M.new()
		local w = world(data)
		M.take(data, "Hides", w.get(), MONDAY_NOON)
		w.bag.Hide = 2
		local plan, err = M.plan(data, "Hides", w.get())
		expect.equal(plan, nil)
		expect.equal(err, "not ready")
		local _, err2 = M.plan(data, "Grind", w.get())
		expect.equal(err2, "not taken")
	end)

	-- Repeat rules ----------------------------------------------------------------------

	local function finishAt(data, _w, id, now)
		data.taken[id] = { at = now, baseline = {} }
		return M.finish(data, id, now)
	end

	t.test("once-only quests stay done", function()
		local data = M.new()
		local w = world(data)
		finishAt(data, w, "Story", MONDAY_NOON)
		expect.equal(M.status(data, "Story", w.get(), MONDAY_NOON + 30 * DAY), "done")
	end)

	t.test("daily quests come back at the reset hour, not before", function()
		local data = M.new()
		local w = world(data)
		finishAt(data, w, "Hides", MONDAY_NOON)
		local tuesdayEarly = MONDAY_NOON + DAY - 5 * HOUR -- Tuesday 07:00 UTC
		expect.equal(M.status(data, "Hides", w.get(), tuesdayEarly), "cooldown")
		expect.equal(M.status(data, "Hides", w.get(), tuesdayEarly + HOUR), "available") -- 08:00
	end)

	t.test("weekly quests come back on Monday at the reset hour", function()
		local data = M.new()
		local w = world(data)
		w.level = 8
		data.done.Hides = { n = 1, last = 0 }
		finishAt(data, w, "Wolves", MONDAY_NOON)
		local nextMondayEarly = MONDAY_NOON + 7 * DAY - 5 * HOUR
		expect.equal(M.status(data, "Wolves", w.get(), MONDAY_NOON + 3 * DAY), "cooldown")
		expect.equal(M.status(data, "Wolves", w.get(), nextMondayEarly), "cooldown")
		expect.equal(M.status(data, "Wolves", w.get(), nextMondayEarly + HOUR), "available")
	end)

	t.test("always repeats at once, up to its times; cooldowns wait", function()
		local data = M.new()
		local w = world(data)
		finishAt(data, w, "Grind", MONDAY_NOON)
		expect.equal(M.status(data, "Grind", w.get(), MONDAY_NOON), "available")
		finishAt(data, w, "Grind", MONDAY_NOON)
		expect.equal(M.status(data, "Grind", w.get(), MONDAY_NOON + DAY), "maxed")
		finishAt(data, w, "Slow", MONDAY_NOON)
		expect.equal(M.status(data, "Slow", w.get(), MONDAY_NOON + HOUR - 1), "cooldown")
		expect.equal(M.status(data, "Slow", w.get(), MONDAY_NOON + HOUR), "available")
	end)

	-- Dropping, tracking, lists ----------------------------------------------------------

	t.test("story quests can't be dropped; others can", function()
		local data = M.new()
		local w = world(data)
		M.take(data, "Story", w.get(), MONDAY_NOON)
		M.take(data, "Hides", w.get(), MONDAY_NOON)
		local ok, err = M.abandon(data, "Story")
		expect.falsy(ok)
		expect.equal(err, "story")
		expect.truthy(M.abandon(data, "Hides"))
		expect.equal(table.find(data.tracked, "Hides"), nil)
	end)

	t.test("tracking keeps the newest three", function()
		local data = M.new()
		local w = world(data)
		w.level, data.done.Hides = 8, { n = 1, last = 0 }
		for _, id in { "Story", "Grind", "Slow", "Wolves" } do
			M.take(data, id, w.get(), MONDAY_NOON + 2 * DAY)
		end
		expect.deepEqual(data.tracked, { "Wolves", "Slow", "Grind" }) -- the newest pushed the oldest off
		local _, err = M.track(data, "Wolves")
		expect.equal(err, "tracked")
		expect.truthy(M.track(data, "Story"))
		expect.deepEqual(data.tracked, { "Story", "Wolves", "Slow" })
		expect.truthy(M.untrack(data, "Story"))
		local _, err2 = M.untrack(data, "Story")
		expect.equal(err2, "not tracked")
	end)

	t.test("lines count only what you gather or kill", function()
		local w = world(M.new())
		w.level = 5
		local f = w.get()
		expect.truthy(C.counted(C.item("Hide", 3)))
		expect.truthy(C.counted(C.kills({ "Wolf" }, 2)))
		expect.falsy(C.counted(C.level(10)))
		expect.falsy(C.counted(C.fact("Broke")))
		expect.falsy(C.counted(C.horses()))
		expect.truthy(C.counted(C.horses(3)))
		expect.equal(C.label(C.horses(3)), "Horses of your own")
		expect.equal(C.label(C.level(10)), "Level 10")
		expect.equal(C.label(C.fact("SundownGangBroken")), "Broke the Sundown Gang's camp") -- named from Tables.Facts
		expect.equal(C.label(C.item("CoyoteHide", 1)), "Coyote Hide") -- named from Tables.Items
		local have, need = C.check(C.level(10), f)
		expect.equal(have, 5)
		expect.equal(need, 10)
	end)

	t.test("auto-starts, auto-completes, hand-ins and offers", function()
		local data = M.new()
		local w = world(data)
		expect.deepEqual(M.autoStarts(data, w.get(), MONDAY_NOON), { "Story" })
		M.take(data, "Story", w.get(), MONDAY_NOON)
		w.tallies.Gunslinger = 2
		expect.deepEqual(M.autoCompletes(data, w.get()), { "Story" })
		M.take(data, "Hides", w.get(), MONDAY_NOON)
		w.bag.Hide = 3
		expect.deepEqual(M.turnIns(data, "trapper", w.get()), { "Hides" })
		local offers = M.offers(M.new(), "trapper", world(M.new()).get(), MONDAY_NOON)
		expect.equal(#offers, 2) -- Hides to take, Wolves as a locked teaser; Hidden stays hidden
		expect.equal(offers[1].quest, "Hides")
		expect.equal(offers[2].quest, "Wolves")
		expect.truthy(offers[2].locked)
		expect.equal(#offers[2].reasons, 2)
	end)

	t.test("the next reset is the next 08:00 UTC", function()
		expect.equal(M.nextReset(MONDAY_NOON), MONDAY_NOON + DAY - 4 * HOUR) -- Tuesday 08:00
		expect.equal(M.nextReset(MONDAY_NOON - 5 * HOUR), MONDAY_NOON - 4 * HOUR) -- Monday 07:00 -> 08:00
	end)

	t.test("the story never waits on a full quest log", function()
		local data = M.new()
		local w = world(data)
		for i = 1, 25 do
			data.taken["x" .. i] = { at = 0, baseline = {} }
		end
		expect.equal(M.status(data, "Hides", w.get(), MONDAY_NOON), "full")
		expect.equal(M.status(data, "Story", w.get(), MONDAY_NOON), "available")
		-- nor on one a townsperson offers
		local given = Model.make({ Given = { name = "Given", kind = "Story", giver = "sheriff", checklist = {}, rewards = {} } }, 8)
		expect.equal(given.status(data, "Given", w.get(), MONDAY_NOON), "available")
	end)

	t.test("kills that unlock a quest also trigger a re-check", function()
		expect.truthy(M.countsKillsOf("Bear")) -- only in Veteran's requires
		expect.truthy(M.countsKillsOf("Wolf"))
		expect.falsy(M.countsKillsOf("Rabbit"))
	end)

	t.test("fillBaselines gives a new kill target a baseline from now", function()
		local data = M.new()
		local w = world(data)
		data.taken.Story = { at = 0, baseline = {} }
		w.tallies.Gunslinger = 4
		expect.truthy(M.fillBaselines(data, w.get()))
		expect.equal(data.taken.Story.baseline.Gunslinger, 4)
		expect.falsy(M.fillBaselines(data, w.get()))
	end)

	local PRICES = {
		xp = function()
			return 40
		end,
		eagles = function()
			return 15
		end,
	}

	t.test("the tracker and the Quests tab", function()
		local data = M.new()
		local w = world(data)
		expect.deepEqual(M.tracker(data, w.get()), {})
		M.take(data, "Hides", w.get(), MONDAY_NOON)
		w.bag.Hide = 1
		expect.equal(M.tracker(data, w.get()).line, "Hide 1/3")
		w.bag.Hide = 3
		expect.equal(M.tracker(data, w.get()).line, "Bring them")
		M.take(data, "Story", w.get(), MONDAY_NOON)
		local view = M.view(data, w.get(), PRICES, MONDAY_NOON + HOUR)
		expect.equal(#view.story, 1)
		expect.equal(#view.jobs, 1)
		expect.equal(view.jobs[1].quest, "Hides")
		expect.truthy(view.jobs[1].ready)
		expect.truthy(view.jobs[1].tracked)
		expect.truthy(view.jobs[1].canAbandon)
		expect.falsy(view.story[1].canAbandon)
		expect.deepEqual(view.jobs[1].goals, { { label = "Hide", have = 3, need = 3 } })
		expect.deepEqual(view.jobs[1].rewards, { { icon = "coin", text = "$10" } })
		expect.equal(view.resetAt, M.nextReset(MONDAY_NOON + HOUR))
		expect.deepEqual(M.rewardList({ xp = "x", eagles = "y", dollars = 5, items = { { key = "GoldPan", count = 2 } } }, PRICES), {
			{ icon = "bolt", text = "40 XP" },
			{ icon = "eagle", text = "15 Eagles" },
			{ icon = "coin", text = "$5" },
			{ icon = "tool", text = "2 Gold Pan" },
		})
	end)

	t.test("a quest card shows what an offer asks and pays, counted once taken", function()
		local data = M.new()
		local w = world(data)
		w.bag.Hide = 2
		local card = M.card(data, "Hides", w.get(), PRICES) :: any
		expect.equal(card.quest, "Hides")
		expect.equal(card.name, "Hides")
		expect.equal(card.kind, "Daily job")
		expect.deepEqual(card.goals, { { label = "Hide", have = 0, need = 3 } })
		expect.deepEqual(card.rewards, { { icon = "coin", text = "$10" } })
		M.take(data, "Hides", w.get(), MONDAY_NOON)
		expect.deepEqual((M.card(data, "Hides", w.get(), PRICES) :: any).goals, { { label = "Hide", have = 2, need = 3 } })
		expect.equal(M.card(data, "Nope", w.get(), PRICES), nil)
	end)

	-- Daily jobs and the job board ------------------------------------------------------

	local TOWN = Model.make({
		Den = { name = "Den", kind = "Daily job", about = "", daily = true, autoStart = true, turnIn = "tab", turnInText = "Claim it", checklist = { C.kills({ "Rattlesnake" }, 2) }, repeats = "daily", rewards = { eagles = "dailyJob" } },
		Hunt = { name = "Hunt", kind = "Bounty", about = "", board = { tag = "BOUNTY", order = 1, wanted = true }, turnIn = "board", turnInText = "Collect", checklist = { C.kills({ "Gunslinger" }, 2) }, repeats = "weekly", rewards = { dollars = 9 } },
		Deep = { name = "Deep", kind = "Side", about = "", board = { tag = "JOB", order = 2 }, turnIn = "board", turnInText = "Collect", requires = { C.level(12) }, tease = true, checklist = {}, rewards = {} },
		Secret = { name = "Secret", kind = "Side", about = "", board = { tag = "JOB", order = 3 }, turnIn = "board", turnInText = "Collect", requires = { C.level(50) }, checklist = {}, rewards = {} },
	}, 8)

	t.test("daily jobs arrive untracked and start afresh each day", function()
		local data = TOWN.new()
		local w = world(data)
		expect.deepEqual(TOWN.autoStarts(data, w.get(), MONDAY_NOON), { "Den" })
		TOWN.take(data, "Den", w.get(), MONDAY_NOON)
		expect.equal(#data.tracked, 0)
		TOWN.track(data, "Den")
		expect.falsy(TOWN.expireDailies(data, MONDAY_NOON + HOUR))
		expect.truthy(TOWN.expireDailies(data, MONDAY_NOON + DAY))
		expect.equal(data.taken.Den, nil)
		expect.equal(#data.tracked, 0)
	end)

	t.test("today's cards go from open to ready to claimed", function()
		local data = TOWN.new()
		local w = world(data)
		TOWN.take(data, "Den", w.get(), MONDAY_NOON)
		local function card()
			return TOWN.view(data, w.get(), PRICES, MONDAY_NOON).daily[1]
		end
		expect.equal(card().status, "open")
		expect.falsy(card().canAbandon)
		w.tallies.Rattlesnake = 2
		expect.equal(card().status, "ready")
		TOWN.finish(data, "Den", MONDAY_NOON)
		expect.equal(card().status, "claimed")
		expect.equal(card().goals[1].have, 2)
		expect.equal(TOWN.view(data, w.get(), PRICES, MONDAY_NOON).dailyDone, 1)
		expect.equal(#TOWN.view(data, w.get(), PRICES, MONDAY_NOON).jobs, 0)
	end)

	t.test("the board shows each job's state, in order", function()
		local data = TOWN.new()
		local w = world(data)
		local function board()
			return TOWN.board(data, w.get(), PRICES, MONDAY_NOON)
		end
		local posters = board()
		expect.equal(#posters, 2) -- Secret isn't teased
		expect.equal(posters[1].quest, "Hunt")
		expect.equal(posters[1].status, "open")
		expect.truthy(posters[1].wanted)
		expect.equal(posters[2].status, "locked")
		expect.equal(posters[2].lock, "Level 12")
		TOWN.take(data, "Hunt", w.get(), MONDAY_NOON)
		expect.equal(board()[1].status, "taken")
		w.tallies.Gunslinger = 2
		expect.equal(board()[1].status, "collect")
		TOWN.finish(data, "Hunt", MONDAY_NOON)
		expect.equal(board()[1].status, "done")
		expect.equal(board()[1].goals[1].have, board()[1].goals[1].need)
		expect.equal((TOWN.finished(data)), 1)
	end)

	t.test("chapters show what is done, under way, next and ahead", function()
		local data = M.new()
		data.done.Story = { n = 1, last = 0 }
		data.taken.Grind = { at = 0, baseline = {} }
		expect.deepEqual(M.chapters(data, { { quest = "Story" }, { quest = "Grind" }, {}, {} }), { "done", "now", "ahead", "ahead" })
		expect.deepEqual(M.chapters(M.new(), { {}, {} }), { "next", "ahead" })
	end)

	t.test("repair keeps history and drops the unknown", function()
		local fresh = M.repair(nil)
		expect.equal(next(fresh.taken), nil)
		local data, fixes = M.repair({
			taken = { Hides = { at = 5, baseline = { Wolf = 3.7, Bad = "x" } }, Gone = { at = 1 } },
			done = { Story = { n = 2, last = 9 }, Gone = { n = 1, last = 1 }, Broken = "x" },
			tracked = { "Gone", "Hides", "Hides" },
		})
		expect.truthy(data.taken.Hides ~= nil)
		expect.equal(data.taken.Gone, nil)
		expect.equal(data.taken.Hides.baseline.Wolf, 3)
		expect.equal(data.taken.Hides.baseline.Bad, nil)
		expect.equal(data.done.Gone.n, 1) -- history of a removed quest is kept
		expect.equal(data.done.Broken, nil)
		expect.deepEqual(data.tracked, { "Hides" })
		expect.truthy(#fixes >= 2)
	end)

	-- The real tables ---------------------------------------------------------------------

	local QUESTS = QuestTable.list

	local function eachCondition(list, fn)
		if list then
			C.each(list, fn)
		end
	end

	t.test("every quest names things that exist", function()
		for id, quest in QUESTS do
			local waiting = quest.waitingOn ~= nil
			local function check(cond)
				if cond.kind == "item" and Items[cond.item] == nil then
					error(`{id}: unknown item {cond.item}`)
				elseif cond.kind == "kills" and not waiting then
					for _, target in cond.targets do
						if type(NpcTypes[target]) ~= "table" then
							error(`{id}: unknown creature {target}`)
						end
					end
				elseif cond.kind == "quest" and QUESTS[cond.quest] == nil then
					error(`{id}: unknown quest {cond.quest}`)
				elseif cond.kind == "fact" and FactTable[cond.fact] == nil then
					error(`{id}: undeclared fact {cond.fact}`)
				end
			end
			eachCondition(quest.requires, check)
			eachCondition(quest.checklist, check)
			for _, npc in { quest.giver, quest.turnIn } do
				local atBoardOrTab = npc == QuestTable.BOARD or npc == QuestTable.TAB
				if npc and not atBoardOrTab and Townsfolk.looks[npc] == nil then
					error(`{id}: unknown townsperson {npc}`)
				end
			end
			if quest.turnIn and not quest.turnInText then
				error(`{id}: a hand-in needs turnInText`)
			end
			if quest.where and Places.byId[quest.where] == nil then
				error(`{id}: unknown place {quest.where}`)
			end
			if (quest.board ~= nil) ~= (quest.turnIn == QuestTable.BOARD) then
				error(`{id}: board quests, and only they, are collected at the board`)
			end
			local dailyRules = quest.autoStart == true and quest.repeats == "daily" and quest.turnIn == QuestTable.TAB
			if (quest.daily and not dailyRules) or (not quest.daily and quest.turnIn == QuestTable.TAB) then
				error(`{id}: daily jobs, and only they, arrive by themselves and are claimed in the tab`)
			end
			local rewards = quest.rewards
			if rewards.eagles and Eagles.earnings[rewards.eagles] == nil then
				error(`{id}: unknown Eagles source {rewards.eagles}`)
			end
			if rewards.xp and Experience.sources[rewards.xp] == nil then
				error(`{id}: unknown XP source {rewards.xp}`)
			end
			for _, item in rewards.items or {} do
				if Items[item.key] == nil then
					error(`{id}: unknown reward item {item.key}`)
				end
			end
			for _, fact in rewards.facts or {} do
				if FactTable[fact] == nil then
					error(`{id}: undeclared reward fact {fact}`)
				end
			end
			local repeats = quest.repeats
			if repeats ~= nil and repeats ~= "always" and repeats ~= "daily" and repeats ~= "weekly" and not (type(repeats) == "table" and type(repeats.cooldown) == "number" and repeats.cooldown > 0) then
				error(`{id}: bad repeats`)
			end
			if quest.times and (quest.repeats == nil or quest.times < 1 or math.floor(quest.times) ~= quest.times) then
				error(`{id}: bad times`)
			end
		end
	end)

	-- Each item line is checked against the whole bag, so one checklist can't
	-- ask for the same item twice (it would pass the check and fail the hand-in).
	t.test("no checklist asks for the same item twice", function()
		for id, quest in QUESTS do
			local seen = {}
			for _, cond in quest.checklist do
				if cond.kind == "item" then
					if seen[cond.item] then
						error(`{id} asks for {cond.item} twice`)
					end
					seen[cond.item] = true
				end
			end
		end
	end)

	t.test("no quest requires itself, directly or round a loop", function()
		local function needs(id)
			local out = {}
			eachCondition(QUESTS[id].requires, function(cond)
				if cond.kind == "quest" then
					table.insert(out, cond.quest)
				end
			end)
			return out
		end
		local state = {}
		local function visit(id, path)
			if state[id] == "done" then
				return
			end
			if state[id] == "open" then
				error("quests require each other: " .. table.concat(path, " -> "))
			end
			state[id] = "open"
			for _, next in needs(id) do
				local p = table.clone(path)
				table.insert(p, next)
				visit(next, p)
			end
			state[id] = "done"
		end
		for id in QUESTS do
			visit(id, { id })
		end
	end)

	t.test("every fact is set by a quest or names who sets it", function()
		local set = {}
		for _, quest in QUESTS do
			for _, fact in quest.rewards.facts or {} do
				set[fact] = true
			end
		end
		for name, fact in FactTable do
			if not set[name] and fact.setBy == nil then
				error(`fact {name} is never set`)
			end
		end
	end)

	-- Decision D10: a repeatable quest whose items can all be bought must pay
	-- less than buying them, or it prints money.
	t.test("no repeatable quest pays more than buying its inputs", function()
		local cheapest = {}
		for _, vendor in Vendors do
			for _, row in vendor.sells or {} do
				cheapest[row.item] = math.min(cheapest[row.item] or math.huge, row.price)
			end
		end
		for id, quest in QUESTS do
			if quest.repeats == nil then
				continue
			end
			local cost, buyable = 0, true
			for _, cond in quest.checklist do
				if cond.kind == "item" and cond.take then
					local price = cheapest[cond.item]
					if price == nil then
						buyable = false
					else
						cost += price * cond.count
					end
				end
			end
			if buyable and cost > 0 and (quest.rewards.dollars or 0) >= cost then
				error(`{id} pays {quest.rewards.dollars} for inputs that cost {cost}`)
			end
		end
	end)

	t.test("there are three daily jobs and six posters, and chapters name real quests", function()
		local daily, board = 0, {}
		for _, quest in QUESTS do
			if quest.daily then
				daily += 1
			end
			if quest.board then
				expect.equal(board[quest.board.order], nil)
				board[quest.board.order] = true
			end
		end
		expect.equal(daily, 3)
		expect.equal(#board, 6)
		expect.equal(#Story.chapters, 12)
		for _, chapter in Story.chapters do
			expect.truthy(chapter.quest == nil or QUESTS[chapter.quest] ~= nil)
		end
	end)

	t.test("the screens it feeds exist", function()
		for _, intent in { "Quests.Open", "Quests.Track", "Quests.Untrack", "Quests.Abandon", "Quests.Claim", "Quests.ClaimFeat", "JobBoard.Take", "JobBoard.GiveUp", "JobBoard.Collect" } do
			local info = Screens.intent(intent)
			expect.truthy(info ~= nil and not info.clientOnly)
		end
		expect.truthy(Screens.get("TrackedQuest") ~= nil)
		expect.truthy(Screens.get("Quests") ~= nil)
	end)
end
