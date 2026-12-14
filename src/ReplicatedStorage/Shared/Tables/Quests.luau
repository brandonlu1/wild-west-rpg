--!strict
--[[
	Quests: every open-world quest as data. Each is a checklist checked live
	against what is true for the player (the user's design, 2026-12-06):
	nothing is saved as progress except when it was taken and the kill tally
	then. Shared.Quests.Model holds the rules, Shared.Quests.Conditions the
	vocabulary, Services/Quests/Quests runs them. The key is the quest's id,
	which saves carry: never rename one; retire it instead.

	  name        what the player sees
	  kind        the Quests tab's kind: Story, Side, Bounty, Daily job, ...
	  giver       the townsperson who offers it (a Tables.Townsfolk.looks key); nil: nobody
	  turnIn      the townsperson it is handed in to; nil: it completes by itself the
	              moment its checklist holds
	  turnInText  the Quests tab's line once the checklist holds (with turnIn)
	  autoStart   taken by itself once it can be (the story's opening)
	  requires    conditions that unlock it (locked until all hold); checked when taken
	  tease       shown while locked, with the reasons, instead of hidden
	  checklist   conditions that hand it in; items marked `take` are handed over
	  repeats     nil (once), "always", "daily", "weekly", or { cooldown = seconds }
	  times       the most times it can be finished (with `repeats`)
	  rewards     xp (a Tables.Experience.sources key), dollars, items { { key, count } },
	              facts (Tables.Facts names it sets); paid once per completion
	  waitingOn   what the game doesn't have yet (enemies, items); a waiting quest is
	              never offered or started, and Quests_Test lets it name unknown things
	  retired     no longer offered; finished copies still count for `quest` conditions

	Daily and weekly quests come back at DAILY_RESET_HOUR_UTC (decision D08),
	weeks starting on Monday. Missions (the instanced story chapters) are not
	here: they run in the Missions place and set a fact when finished.

	Sample quests to build the system with; the story's own quests come from
	the design's Act 1.
]]

local C = require(script.Parent.Parent.Quests.Conditions)
local Items = require(script.Parent.Items)

export type Rewards = { xp: string?, dollars: number?, items: { { key: string, count: number } }?, facts: { string }? }
export type Quest = {
	name: string,
	kind: string,
	giver: string?,
	turnIn: string?,
	turnInText: string?,
	autoStart: boolean?,
	requires: { C.Condition }?,
	tease: boolean?,
	checklist: { C.Condition },
	repeats: (string | { cooldown: number })?,
	times: number?,
	rewards: Rewards,
	waitingOn: string?,
	retired: boolean?,
}

local Quests: { list: { [string]: Quest }, DAILY_RESET_HOUR_UTC: number } = {
	DAILY_RESET_HOUR_UTC = 8,
	list = {
		-- The user's first quest (2026-12-04: "stop bandits, gunslingers and
		-- gangsters"). The gunslingers exist (the Sundown Gang's camp); the
		-- bandits and gangsters follow once those enemies do.
		SundownGang = {
			name = "The Sundown Gang",
			kind = "Story",
			autoStart = true,
			checklist = { C.kills({ "Gunslinger" }, 5) },
			rewards = { xp = "storyQuest", dollars = 60, items = { { key = "GoldPan", count = 1 } }, facts = { "SundownGangBroken" } },
		},
		BanditsAndGangsters = {
			name = "Stop the Bandits and Gangsters",
			kind = "Story",
			giver = "sheriff",
			turnIn = "sheriff",
			turnInText = "Report to the sheriff",
			requires = { C.fact("SundownGangBroken") },
			checklist = { C.kills({ "Bandit" }, 6), C.kills({ "Gangster" }, 4) },
			rewards = { xp = "storyQuest", dollars = 120 },
			waitingOn = "bandit and gangster enemies",
		},

		-- A daily for anyone: bring hides from the open range.
		CoyoteHides = {
			name = "Hides for the Trapper",
			kind = "Daily job",
			giver = "trapper",
			turnIn = "trapper",
			turnInText = "Bring the hides to the trapper",
			checklist = { C.item("CoyoteHide", 5, true) },
			repeats = "daily",
			rewards = { xp = "dailyJob", dollars = 25 },
		},
		-- Unlocked by level and the hides; shown locked as a teaser.
		WolfHunt = {
			name = "Wolves in the Timber",
			kind = "Side",
			giver = "trapper",
			turnIn = "trapper",
			turnInText = "Tell the trapper",
			requires = { C.level(8), C.quest("CoyoteHides") },
			tease = true,
			checklist = { C.kills({ "Wolf" }, 6), C.item("WolfPelt", 3, true) },
			repeats = "weekly",
			rewards = { xp = "sideQuest", dollars = 60 },
		},
		-- A grind: as often as you like, for ore you mined yourself, once
		-- the pick a vein needs is for sale to you.
		CopperForTheAssayer = {
			name = "Copper for the Assayer",
			kind = "Side",
			giver = "assayer",
			turnIn = "assayer",
			turnInText = "Bring the copper to the assayer",
			requires = { C.level(Items.Pick.level :: number) },
			tease = true,
			checklist = { C.item("CopperOre", 10, true) },
			repeats = "always",
			rewards = { xp = "mining", dollars = 25 },
		},
	},
}

return Quests
