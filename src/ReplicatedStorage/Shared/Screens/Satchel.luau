--!strict
--[[
	Satchel: the hub's tabs (p9: "The ☰ button or Tab | Tabs: Inventory,
	Character, Skills, Journal (our Quests), Map, Posse, Store"; Settings and the Gazette
	also open from the Satchel). Inventory is the working InventoryController
	screen, so it is not listed here; the hub shows it as the first tab.

	Opening a tab sends "<Tab>.Open"; the backend answers with
	UiBridge.set(player, "<Tab>", data). Until one does, the sample shows.
	Shortcuts (p9): K Skills, J Quests, M Map.
]]

local Make = require(script.Parent.Make)

local act, list, stat, note, input, toggle = Make.act, Make.list, Make.stat, Make.note, Make.input, Make.toggle
local S, N = Make.S, Make.N

-- "its Robux cost in the smallest pack" (p6): the Pouch, 100 Eagles for R$99
local function robux(eagles: number): number
	return math.ceil(eagles / 100) * 99
end

return {
	Make.tab({
		id = "Character",
		doc = "p9: live avatar, gear slots, stats, Brand; drag to rotate. p3 Honor and Notoriety; p4 Brand mastery; p6 second Brand slot (swap outside a fight)",
		blocks = {
			stat("level", "Level"),
			stat("renown", "Renown"),
			stat("honor", "Honor"),
			stat("notoriety", "Notoriety"),
			stat("title", "Title"),
			stat("brand", "Brand"),
			stat("brandMastery", "Brand mastery"),
			stat("secondBrand", "Second Brand slot"),
			list("stats", "Stats", { "name", "value" }),
			list("titles", "Titles", { "name" }, { act("Character.PickTitle", "Use", { title = S }) }),
			note("The live avatar and gear slots come with the real screen; gear is on the Inventory tab for now."),
		},
		actions = { act("Character.SwapBrands", "Swap Brands") },
		sample = {
			level = 12,
			renown = 0,
			honor = 40,
			notoriety = 5,
			title = "Greenhorn",
			brand = "Dust Devil (Epic)",
			brandMastery = 3,
			secondBrand = "-",
			stats = { { name = "Max health", value = 120 }, { name = "Armor", value = 8 } },
			titles = { { title = "Greenhorn", name = "Greenhorn" }, { title = "Trail Hand", name = "Trail Hand" } },
		},
	}),
	Make.tab({
		id = "Skills",
		doc = "p9: branches, ranks, tier gates, the slots, respec (Satchel or K). p4: points from level 2. Drawn by SkillsController as a stat list in four tabs, skills unlocking on a stat's track (page \"Skills tab: stat list with tabs\", 2026-12-14)",
		blocks = {
			stat("level", "Level"),
			stat("points", "Points free"),
			stat("respec", "Next respec (free, token or robux)"),
			list("slots", "Slots", { "slot", "skill", "open" }, { act("Skills.ClearSlot", "Take off", { slot = N }) }),
			input("slot", "Slot to wear it in: 1 to 4 (5 with the pass)"),
			input("tree", "Tree to respec: quick, tough, sharp or blade"),
			input("kind", "Dodge move: Dash or Roll"),
			list("skills", "Skills", { "skill", "rank", "problem", "undo" }, {
				act("Skills.AddRank", "Add a rank", { skill = S }),
				act("Skills.RemoveRank", "Undo", { skill = S }),
				act("Skills.Assign", "Wear", { skill = S, slot = N }),
			}),
			note("Each tab's stats climb in order. A skill unlocks by itself when its stat reaches its rank and you its level, and is worn if a slot is free. A rank can be undone for a minute after buying it; after that only a respec takes it back. The first respec is free."),
		},
		actions = {
			act("Skills.Respec", "Respec", { tree = S }),
			act("Skills.SetDodge", "Set the dodge move", { kind = S }),
		},
		sample = {
			level = 12,
			points = 1, -- 11 earned, 10 spent on the ranks below
			respec = "free",
			slots = {
				{ slot = 1, skill = "DoubleJump", open = true },
				{ slot = 2, skill = "", open = true },
				{ slot = 3, skill = "", open = true },
				{ slot = 4, skill = "", open = true },
				{ slot = 5, skill = "", open = false },
			},
			-- problem: a stat's SkillRules.addProblem ("" when one more rank can be bought), a skill's
			-- SkillRules.lockProblem ("" when unlocked; skills have no ranks); undo: seconds left to take one back
			skills = {
				{ skill = "Speed", rank = 4, problem = "", undo = 0 },
				{ skill = "Jump", rank = 3, problem = "", undo = 0 },
				{ skill = "Footwork", rank = 1, problem = "", undo = 0 },
				{ skill = "DoubleJump", rank = 0, problem = "", undo = 0 },
				{ skill = "DoubleRoll", rank = 0, problem = "needs a skill", undo = 0 },
				{ skill = "Toughness", rank = 1, problem = "", undo = 0 },
				{ skill = "Stamina", rank = 0, problem = "", undo = 0 },
				{ skill = "Recovery", rank = 0, problem = "needs a skill", undo = 0 },
				{ skill = "Focus", rank = 1, problem = "", undo = 0 },
				{ skill = "SteadyAim", rank = 0, problem = "needs a skill", undo = 0 },
			},
		},
	}),
	Make.tab({
		id = "Quests",
		doc = "p9: story, daily jobs, bounties as wanted posters; track up to 3 (Satchel or J; p9 calls it the Journal). p4: three daily jobs at full XP. Drawn by QuestController",
		blocks = {
			stat("tracked", "Tracked (up to 3)"),
			stat("dailyDone", "Daily jobs done (of 3)"),
			list("story", "Story", { "name", "line" }, {
				act("Quests.Track", "Track", { quest = S }),
				act("Quests.Untrack", "Untrack", { quest = S }),
			}),
			list("jobs", "My quests", { "name", "line" }, { act("Quests.Abandon", "Abandon", { quest = S }) }),
			list("daily", "Daily jobs", { "name", "line", "status" }, { act("Quests.Claim", "Claim", { quest = S }) }),
			list("feats", "Achievements", { "name", "ask" }, { act("Quests.ClaimFeat", "Claim", { feat = S }) }),
		},
		sample = {
			tracked = 1,
			maxTracked = 3,
			dailyDone = 0,
			resetAt = 0,
			chapters = { "next", "ahead" },
			story = {
				{ quest = "SundownGang", name = "The Sundown Gang", about = "Thin them out.", where = "SundownCamp", repeats = "Once", line = "Gunslinger 3/5", ready = false, tracked = true, canAbandon = false, goals = { { label = "Gunslinger", have = 3, need = 5 } }, rewards = { { icon = "coin", text = "$60" } } },
			},
			jobs = {
				{ quest = "Stingers", name = "Stingers on the Flats", about = "The freight road runs through them.", where = "ScorpionFlats", repeats = "Weekly", line = "Scorpion 0/6", ready = false, tracked = false, canAbandon = true, goals = { { label = "Scorpion", have = 0, need = 6 } }, rewards = { { icon = "coin", text = "$40" } } },
			},
			daily = {
				{ quest = "RattlerDen", name = "Clear a Rattlesnake Den", about = "The den has filled up again.", where = "RattlesnakeRim", repeats = "Daily", line = "Rattlesnake 5/8", status = "open", ready = false, tracked = false, canAbandon = false, goals = { { label = "Rattlesnake", have = 5, need = 8 } }, rewards = { { icon = "eagle", text = "15 Eagles" } } },
			},
			feats = {
				{ feat = "Level", name = "Making a Name", ask = "Reach level 5", category = "progress", icon = "bolt", have = 3, need = 5, tier = 1, tiers = 5, claimed = 0, prize = "$50", claimable = false, complete = false },
			},
		},
	}),
	Make.tab({
		id = "Map",
		doc = "p9: territory map, discovered places, fast travel, events; drawn like a period survey map (compass tap or M). p4: places revealed as you find them, waypoints",
		blocks = {
			stat("region", "Region"),
			stat("waypoint", "Waypoint"),
			list("places", "Places", { "name", "kind", "found" }, {
				act("Map.Waypoint", "Waypoint", { place = S }),
				act("Map.FastTravel", "Travel", { place = S }),
			}),
			list("events", "Live events", { "name", "where", "timeLeft" }, { act("Map.Waypoint", "Waypoint", { place = S }) }),
			note("Places stay hidden until found. Fast travel is by train: ride along, or pay to skip the trip."),
		},
		actions = { act("Map.ClearWaypoint", "Clear waypoint") },
		sample = {
			region = "Dustwater",
			waypoint = "CoyoteRange", -- a place id; absent when nothing is pinned
			places = {
				{ place = "Dustwater", name = "Dustwater", kind = "town", found = true },
				{ place = "CoyoteRange", name = "Coyote Range", kind = "den", found = true },
			},
			events = { { place = "DryLake", name = "Star-fall", where = "Dry Lake", timeLeft = "4:00" } },
		},
	}),
	Make.tab({
		id = "Posse",
		doc = "p9 lists the tab; p4: groups of up to four with shared XP, quest credit and loot rules",
		blocks = {
			stat("leader", "Leader"),
			stat("lootRule", "Loot rule"),
			list("members", "Members (up to 4)", { "name", "level" }, { act("Posse.Kick", "Kick", { member = S }) }),
			list("rules", "Loot rules", { "name" }, { act("Posse.SetLootRule", "Use", { rule = S }) }),
			input("name", "Player to invite"),
		},
		actions = { act("Posse.Invite", "Invite", { name = S }), act("Posse.Leave", "Leave", nil, "Leave your posse?") },
		sample = {
			leader = "You",
			lootRule = "Everyone gets their own drop",
			members = { { member = "1001", name = "Sam", level = 11 } },
			rules = {
				{ rule = "Own", name = "Everyone gets their own drop" },
				{ rule = "Leader", name = "The leader hands it out" },
			},
		},
	}),
	Make.tab({
		id = "Store",
		-- Off the menu (user, 12-14); kept for the shop's intents and rows until it gets a new way in.
		inMenu = false,
		doc = "p9: Eagle packs, passes, cosmetics with exact prices; no popups, no countdown timers. p6: prices from the server, never hard-coded",
		blocks = {
			stat("eagles", "Eagles"),
			list("packs", "Eagle packs", { "name", "eagles", "robux" }, { act("Store.BuyPack", "Buy", { product = S }) }),
			list("passes", "Passes", { "name", "robux", "owned" }, {
				act("Store.BuyPass", "Buy", { pass = S }),
				act("Store.GiftPass", "Gift", { pass = S }),
			}),
			list("items", "For Eagles", { "name", "eagles", "robuxEquivalent" }, { act("Store.Buy", "Buy", { item = S }) }),
			note(
				"Every Eagle price also shows its Robux cost in the smallest pack. Eagles, and anything bought with them or with Robux, can't be traded. PolicyService decides what each player may buy."
			),
		},
		actions = { act("Store.OpenBrandRoll", "Brand roll") },
		sample = {
			eagles = 85,
			packs = {
				{ product = "Pouch", name = "Pouch", eagles = 100, robux = 99 },
				{ product = "Purse", name = "Purse", eagles = 500, robux = 449 },
				{ product = "Strongbox", name = "Strongbox", eagles = 1100, robux = 899 },
				{ product = "BankVault", name = "Bank Vault", eagles = 2400, robux = 1749 },
			},
			passes = {
				{ pass = "WantedPosterKit", name = "Wanted Poster Kit", robux = 149, owned = false },
				{ pass = "BigSaddlebags", name = "Big Saddlebags", robux = "?", owned = false },
				{ pass = "SecondBrandSlot", name = "Second Brand Slot", robux = "?", owned = false },
			},
			items = {
				{ item = "BrandRoll", name = "Brand Roll", eagles = 100, robuxEquivalent = robux(100) },
				{ item = "BrandRoll10", name = "Brand Roll x10", eagles = 1000, robuxEquivalent = robux(1000) },
				{ item = "BrandSeal", name = "Brand Seal", eagles = 1300, robuxEquivalent = robux(1300) },
				{ item = "XpTonic", name = "XP Tonic", eagles = "?", robuxEquivalent = "?" },
				{ item = "RespecToken", name = "Respec Token", eagles = 80, robuxEquivalent = robux(80) },
			},
		},
	}),
	Make.tab({
		id = "Gazette",
		doc = "p9: newspaper with player headlines and wanted posters (Gazette office or Satchel); Special Elite type",
		blocks = {
			stat("issue", "Issue"),
			list("headlines", "Headlines", { "headline" }),
			list("posters", "Wanted", { "name", "reward" }),
			list("tips", "Tips", { "tip" }),
		},
		actions = { act("Gazette.PrevPage", "Previous page"), act("Gazette.NextPage", "Next page") },
		sample = {
			issue = "Day 41",
			headlines = { { headline = "Sam brings in the Most Wanted alive" } },
			posters = { { name = "Sam", reward = "$300" } },
			tips = { { tip = "A rich shipment leaves the stage office at dusk" } },
		},
	}),
	Make.tab({
		id = "Settings",
		doc = "p9: graphics, audio, controls, accessibility, text size (from the Satchel); damage numbers either way; how much HUD to show",
		blocks = {
			toggle("damageNumbers", "Damage numbers", "Settings.Set"),
			toggle("reduceMotion", "Reduce motion", "Settings.Set"),
			toggle("flashReduction", "Fewer flashes", "Settings.Set"),
			toggle("minimap", "Minimap (off: compass only)", "Settings.Set"),
			toggle("fullHud", "Full HUD (off: only what the moment needs)", "Settings.Set"),
			stat("screenShake", "Screen shake"),
			input("screenShake", "Screen shake, 0 to 1"),
			stat("textSize", "Text size"),
			input("textSize", "Text size, 0.8 to 1.4"),
			stat("musicVolume", "Music volume"),
			input("musicVolume", "Music volume, 0 to 1"),
			note("Graphics quality and controls also live in Roblox's own menu."),
		},
		actions = {
			act("Settings.SetNumbers", "Save numbers", { screenShake = N, textSize = N, musicVolume = N }),
		},
		sample = {
			damageNumbers = true,
			reduceMotion = false,
			flashReduction = false,
			minimap = true,
			fullHud = true,
			screenShake = 1,
			textSize = 1,
			musicVolume = 0.6,
		},
	}),
}
