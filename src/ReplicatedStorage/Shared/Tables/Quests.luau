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
	  about       a sentence or two for the Quests tab and the job board
	  where       the Tables.Places id "Show on map" points at; nil: nowhere in particular
	  giver       the townsperson who offers it (a Tables.Townsfolk.looks key); nil: nobody
	  turnIn      the townsperson it is handed in to, Quests.BOARD (collected at the job
	              board) or Quests.TAB (claimed in the Quests tab); nil: it completes by
	              itself the moment its checklist holds
	  board       set: posted on the town's job board. tag heads the poster, wanted draws
	              it as a wanted poster, order places it on the board
	  icon        a Ui/GlassArt icon (daily cards)
	  daily       a daily job: given by itself (autoStart), claimed in the tab, and dropped
	              unfinished at the daily reset
	  turnInText  the Quests tab's line once the checklist holds (with turnIn)
	  autoStart   taken by itself once it can be (the story's opening)
	  requires    conditions that unlock it (locked until all hold); checked when taken
	  tease       shown while locked, with the reasons, instead of hidden
	  checklist   conditions that hand it in; items marked `take` are handed over
	  repeats     nil (once), "always", "daily", "weekly", or { cooldown = seconds }
	  times       the most times it can be finished (with `repeats`)
	  rewards     xp (a Tables.Experience.sources key), eagles (a Tables.Eagles.earnings
	              source), dollars, items { { key, count } }, facts (Tables.Facts names it
	              sets); paid once per completion
	  waitingOn   what the game doesn't have yet (enemies, items); a waiting quest is
	              never offered or started, and Quests_Test lets it name unknown things
	  retired     no longer offered; finished copies still count for `quest` conditions

	Daily and weekly quests come back at DAILY_RESET_HOUR_UTC (decision D08),
	weeks starting on Monday. Missions (the instanced story chapters) are not
	here: they run in the Missions place and set a fact when finished.

	Sample quests to build the system with; the story's own quests come from
	the design's Act 1 (Tables.Story).
]]

local C = require(script.Parent.Parent.Quests.Conditions)
local Items = require(script.Parent.Items)

export type Rewards = {
	xp: string?,
	eagles: string?,
	dollars: number?,
	items: { { key: string, count: number } }?,
	facts: { string }?,
}
export type Poster = { tag: string, order: number, wanted: boolean? }
export type Quest = {
	name: string,
	kind: string,
	about: string,
	where: string?,
	board: Poster?,
	daily: boolean?,
	icon: string?,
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

local BOARD = "board" -- turnIn: collected at the job board
local TAB = "tab" -- turnIn: claimed in the Quests tab

local COLLECT_AT_BOARD = "Collect your pay at the job board"
local CLAIM_IN_TAB = "Claim it in your Quests tab"

local Quests: { list: { [string]: Quest }, DAILY_RESET_HOUR_UTC: number, BOARD: string, TAB: string } = {
	DAILY_RESET_HOUR_UTC = 8,
	BOARD = BOARD,
	TAB = TAB,
	list = {
		-- Story. The user's first quest (2026-12-04: "stop bandits, gunslingers and
		-- gangsters"). The gunslingers exist (the Sundown Gang's camp); the
		-- bandits and gangsters follow once those enemies do. Sheriff Hale offers
		-- it in a talk (Tables.Dialogues; the approved talk screen, 2026-12-14).
		SundownGang = {
			name = "The Sundown Gang",
			kind = "Story",
			about = "Their gunslingers have made camp outside town. Thin them out.",
			where = "SundownCamp",
			giver = "sheriff",
			turnIn = "sheriff",
			turnInText = "Report to the sheriff",
			checklist = { C.kills({ "Gunslinger" }, 5) },
			rewards = { xp = "storyQuest", dollars = 60, items = { { key = "GoldPan", count = 1 } }, facts = { "SundownGangBroken" } },
		},
		BanditsAndGangsters = {
			name = "Stop the Bandits and Gangsters",
			kind = "Story",
			about = "The sheriff wants the rest of the trouble off the roads.",
			giver = "sheriff",
			turnIn = "sheriff",
			turnInText = "Report to the sheriff",
			requires = { C.fact("SundownGangBroken") },
			checklist = { C.kills({ "Bandit" }, 6), C.kills({ "Gangster" }, 4) },
			rewards = { xp = "storyQuest", dollars = 120 },
			waitingOn = "bandit and gangster enemies",
		},

		-- Daily jobs: three a day at full XP and 15 Eagles each (design p4, p6).
		CoyoteHides = {
			name = "Hides for the Trapper",
			kind = "Daily job",
			about = "The trapper pays for coyote hides, fresh off the open range.",
			where = "CoyoteRange",
			icon = "paw",
			daily = true,
			autoStart = true,
			turnIn = TAB,
			turnInText = CLAIM_IN_TAB,
			checklist = { C.item("CoyoteHide", 5, true) },
			repeats = "daily",
			rewards = { xp = "dailyJob", eagles = "dailyJob" },
		},
		RattlerDen = {
			name = "Clear a Rattlesnake Den",
			kind = "Daily job",
			about = "The den by the rim has filled up again overnight.",
			where = "RattlesnakeRim",
			icon = "venom",
			daily = true,
			autoStart = true,
			turnIn = TAB,
			turnInText = CLAIM_IN_TAB,
			checklist = { C.kills({ "Rattlesnake" }, 8) },
			repeats = "daily",
			rewards = { xp = "dailyJob", eagles = "dailyJob" },
		},
		CampRaid = {
			name = "Rattle the Sundown Camp",
			kind = "Daily job",
			about = "Keep the gang looking over their shoulders.",
			where = "SundownCamp",
			icon = "revolver",
			daily = true,
			autoStart = true,
			turnIn = TAB,
			turnInText = CLAIM_IN_TAB,
			checklist = { C.kills({ "Gunslinger" }, 5) },
			repeats = "daily",
			rewards = { xp = "dailyJob", eagles = "dailyJob" },
		},

		-- The job board: taken there, paid there.
		Rattlebarrel = {
			name = "Old Rattlebarrel",
			kind = "Bounty",
			about = "The giant snake of the rim took two pack mules this week.",
			where = "RattlebarrelsLair",
			board = { tag = "MOST WANTED", order = 1, wanted = true },
			turnIn = BOARD,
			turnInText = COLLECT_AT_BOARD,
			checklist = { C.kills({ "SnakeBoss" }, 1) },
			repeats = "weekly",
			rewards = { xp = "bounty", dollars = 150 },
		},
		GunslingerBounty = {
			name = "Sundown Gunslingers",
			kind = "Bounty",
			about = "Dead or gone. The marshal pays by the head.",
			where = "SundownCamp",
			board = { tag = "BOUNTY", order = 2, wanted = true },
			turnIn = BOARD,
			turnInText = COLLECT_AT_BOARD,
			checklist = { C.kills({ "Gunslinger" }, 8) },
			repeats = "daily",
			rewards = { xp = "bounty", dollars = 50 },
		},
		Stingers = {
			name = "Stingers on the Flats",
			kind = "Side",
			about = "The freight road runs through them, and the drivers have had enough.",
			where = "ScorpionFlats",
			board = { tag = "JOB", order = 3 },
			turnIn = BOARD,
			turnInText = COLLECT_AT_BOARD,
			checklist = { C.kills({ "Scorpion" }, 6) },
			repeats = "weekly",
			rewards = { xp = "sideQuest", dollars = 40 },
		},
		WolfHunt = {
			name = "Wolves in the Timber",
			kind = "Side",
			about = "Wolves are pulling stock out of the timber, and the trapper wants their pelts.",
			where = "TimberlinePines",
			board = { tag = "JOB", order = 4 },
			turnIn = BOARD,
			turnInText = COLLECT_AT_BOARD,
			requires = { C.level(8) },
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
			about = "The assayer buys copper you dug yourself, as often as you care to dig it.",
			board = { tag = "JOB", order = 5 },
			turnIn = BOARD,
			turnInText = COLLECT_AT_BOARD,
			requires = { C.level(Items.Pick.level :: number) },
			tease = true,
			checklist = { C.item("CopperOre", 10, true) },
			repeats = "always",
			rewards = { xp = "mining", dollars = 25 },
		},
		Burrows = {
			name = "Something in the Burrows",
			kind = "Side",
			about = "Nobody who went looking has said what they saw.",
			where = "SaguaroBurrows",
			board = { tag = "JOB", order = 6 },
			turnIn = BOARD,
			turnInText = COLLECT_AT_BOARD,
			requires = { C.level(12) },
			tease = true,
			checklist = { C.kills({ "DesertTarantula" }, 4) },
			repeats = "weekly",
			rewards = { xp = "sideQuest", dollars = 75 },
		},
	},
}

return Quests
