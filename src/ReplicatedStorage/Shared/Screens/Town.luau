--!strict
--[[
	Town: screens the server opens from the world (a counter, a board, an
	NPC, another player, a knock-out). One at a time: opening one closes the
	last (p9). The server opens each with UiBridge.open(player, id, data),
	usually from a ProximityPrompt (Prompt_ / Board_ / Window_ spots, p8).

	"after launch" marks surfaces the design document puts in an update.
]]

local Make = require(script.Parent.Make)
local Odds = require(script.Parent.Parent.Economy.Odds)

local act, list, stat, text, note, input, bar = Make.act, Make.list, Make.stat, Make.text, Make.note, Make.input, Make.bar
local S = Make.S

-- the five timing minigames share one plain shape: a progress bar and a tap
-- a trade station: its trade's badge, points and tree; skills rows are { skill, rank, problem }
-- where problem is why one more rank can't be learned
local function station(id: string, title: string, trade: string, doc: string, sample: { [string]: any }): any
	return Make.screen({
		id = id,
		title = title,
		doc = doc,
		blocks = {
			stat("level", trade),
			bar("xp", "xpMax", "XP"),
			stat("points", "Points"),
			list("skills", "Skills", { "skill", "rank" }, { act(`{id}.Learn`, "Learn", { skill = S }) }),
		},
		closeIntent = `{id}.Close`,
		sample = sample,
	})
end

local function minigame(id: string, title: string, doc: string, task: string): any
	return Make.screen({
		id = id,
		title = title,
		doc = doc,
		size = Vector2.new(440, 260),
		blocks = { text("task"), bar("progress", "goal", "Progress"), stat("lastTap", "Last tap") },
		actions = { act(`{id}.Tap`, "Tap!") },
		closeIntent = `{id}.Quit`,
		sample = { task = task, progress = 2, goal = 5, lastTap = "Good" },
	})
end

return {
	-- Talk and story -----------------------------------------------------
	-- npc: its Tables.Dialogues key; start: the node it opens on; cards: the
	-- quests its offer and hand-in nodes name, as the player sees them now
	-- (Quests Model.card); at: the townsperson's root part (the middle of the
	-- body), facing the way they face; model: the townsperson; reach:
	-- how far the server lets the talk go on; talk: a new number per talk.
	Make.screen({
		id = "Dialogue",
		title = "Talk",
		doc = "p9 and the approved talk screen (2026-12-14): the camera turns to the townsperson, each line types into a glass bubble, up to 4 answers, a quest card with ACCEPT and REJECT. E on a townsperson with a talk (Server Npc/Dialogue). The lines are Tables.Dialogues, walked on the device; the server opens the talk and does the quest actions",
		blocks = {
			stat("npc", "Townsperson"),
			stat("start", "Opens on"),
			list("cards", "Quests", { "name", "kind" }, {
				act("Dialogue.Accept", "Accept", { quest = S }),
				act("Dialogue.Reject", "Reject", { quest = S }),
				act("Dialogue.HandIn", "Hand in", { quest = S }),
			}),
		},
		closeIntent = "Dialogue.Leave",
		sample = {
			talk = 1,
			npc = "sheriff",
			start = "hello",
			at = CFrame.new(),
			reach = 16,
			cards = {
				{
					quest = "SundownGang",
					name = "The Sundown Gang",
					kind = "Story",
					about = "Their gunslingers have made camp outside town. Thin them out.",
					goals = { { label = "Gunslinger", have = 0, need = 5 } },
					rewards = { { icon = "bolt", text = "380 XP" }, { icon = "coin", text = "$60" }, { icon = "tool", text = "Gold Pan" } },
				},
			},
		},
	}),
	Make.screen({
		id = "PathChoice",
		title = "Pick a path",
		doc = "p3 Q4 Starsteel: pick a path, your first Brand power. The doc names them Gunslinger, Bruiser, Sharpshooter (p3) but the branches Gunslinger, Desperado, Frontier (p4)",
		blocks = {
			text("prompt"),
			list("paths", "Paths", { "name", "about" }, { act("PathChoice.Pick", "Pick", { path = S }) }),
		},
		sample = {
			prompt = "The shard hums in your hand. Which way?",
			paths = {
				{ path = "Gunslinger", name = "Gunslinger", about = "Pistols, speed, called shots" },
				{ path = "Desperado", name = "Desperado", about = "Shotguns, dynamite, toughness" },
				{ path = "Frontier", name = "Frontier", about = "Rifles, traps, the horse" },
			},
		},
	}),

	-- Shops and counters -------------------------------------------------
	Make.screen({
		id = "Shop",
		doc = "p9 vendor shop: buy and sell tabs in a counter-style layout, styled per shop. One screen for every counter: General Store, Doctor, Stage office, Trapper, Saddler, outlaw fence camp, faction vendors (p5, p8). Drawn as a talk with the counter's keeper (the client's ShopCounter); sell lists every bag record, price 0 where the counter doesn't buy it; make lists what the keeper crafts from the player's materials (empty at most counters)",
		blocks = {
			stat("shop", "Shop"),
			stat("dollars", "Your Dollars"),
			list("buy", "Buy", { "item", "name", "price", "level", "owned" }, { act("Shop.Buy", "Buy", { shop = S, item = S }) }),
			list("sell", "Sell", { "item", "name", "count", "price", "value" }, { act("Shop.Sell", "Sell", { shop = S, serial = S }) }),
			list("make", "Make", { "item", "name", "fee", "level", "owned", "needs" }, { act("Shop.Craft", "Make", { shop = S, item = S }) }),
			note("Buttons only send requests; the server checks every purchase."),
		},
		closeIntent = "Shop.Leave",
		sample = {
			shop = "GeneralStore",
			dollars = 1250,
			buy = {
				{ item = "GoldPan", name = "Gold Pan", price = 40, level = 1, owned = 0 },
				{ item = "Lantern", name = "Lantern", price = 80, level = 1, owned = 1 },
				{ item = "Pick", name = "Pick", price = 120, level = 3, owned = 1 },
				{ item = "CampKit", name = "Camp Kit", price = 300, level = 6, owned = 0 },
				{ item = "PossiblesBag", name = "Possibles Bag", price = 250, level = 1, owned = 0 },
				{ item = "Haversack", name = "Haversack", price = 900, level = 10, owned = 1 },
				{ item = "TooledSatchel", name = "Tooled Leather Satchel", price = 2400, level = 20, owned = 0 },
			},
			sell = {
				{ serial = "A1F3", item = "Pick", name = "Pick", count = 1, price = 30, value = 30 },
				{ serial = "A1F4", item = "Haversack", name = "Haversack", count = 1, price = 225, value = 225 },
				{ serial = "A1F5", item = "GoldOre", name = "Gold Ore", count = 2, price = 0, value = 0 },
			},
			make = {
				{
					item = "DrifterHat",
					name = "Drifter's Hat",
					fee = 15,
					level = 1,
					owned = 0,
					needs = { { item = "CoyoteHide", name = "Coyote Hide", count = 2, have = 5 } },
				},
				{
					item = "Haversack",
					name = "Haversack",
					fee = 225,
					level = 10,
					owned = 1,
					needs = {
						{ item = "WolfPelt", name = "Wolf Pelt", count = 4, have = 2 },
						{ item = "TarantulaSilk", name = "Tarantula Silk", count = 2, have = 2 },
					},
				},
				{
					item = "TooledSatchel",
					name = "Tooled Leather Satchel",
					fee = 600,
					level = 20,
					owned = 0,
					needs = {
						{ item = "DireWolfPelt", name = "Dire Wolf Pelt", count = 3, have = 0 },
						{ item = "GiantRattlerSkin", name = "Giant Rattler Skin", count = 2, have = 1 },
						{ item = "GoldOre", name = "Gold Ore", count = 1, have = 2 },
					},
				},
			},
		},
	}),
	Make.screen({
		id = "Gunsmith",
		doc = "p9: upgrade, engrave, skins, 3D inspect; p8: buy guns and melee weapons, the Gunsmith's Case; p5: +4% damage a rank, paid in ore, starsteel for the last ranks",
		size = Vector2.new(680, 460),
		blocks = {
			stat("dollars", "Dollars"),
			stat("eagles", "Eagles"),
			list("guns", "Guns and blades", { "name", "class", "damage", "price", "level" }, {
				act("Gunsmith.Buy", "Buy", { item = S }),
				act("Gunsmith.Inspect", "Inspect", { item = S }),
			}),
			list("owned", "Your guns", { "name", "rank", "maxRank", "nextCost", "engraved" }, {
				act("Gunsmith.Upgrade", "Upgrade", { serial = S }),
				act("Gunsmith.Engrave", "Engrave", { serial = S }),
				act("Gunsmith.Skin", "Skins", { serial = S }),
			}),
			list("case", "Gunsmith's Case (special editions)", { "name", "level", "eagles" }, {
				act("Gunsmith.BuyCase", "Buy", { item = S }),
			}),
			note("Special editions keep the stats and level of the gun they copy. Never show a gunmaker's name."),
		},
		actions = { act("Gunsmith.Workbench", "Workbench"), act("Gunsmith.Store", "Store") },
		sample = {
			dollars = 1250,
			eagles = 85,
			guns = {
				{ item = "Peacekeeper", name = "Peacekeeper", class = "Pistol", damage = 20, price = 0, level = 1 },
				{ item = "TrailbossRepeater", name = "Trailboss Repeater", class = "Rifle", damage = 34, price = 900, level = 15 },
			},
			owned = { { serial = "P-0001", name = "Peacekeeper", rank = 1, maxRank = 2, nextCost = "12 silver ore", engraved = false } },
			case = {
				{ item = "SilverPeacekeeper", name = "Silver Peacekeeper", level = 1, eagles = 400 },
				{ item = "RosewoodMessenger", name = "Rosewood Messenger Gun", level = 5, eagles = 500 },
				{ item = "GildedLongStand", name = "Gilded Long Stand", level = 20, eagles = 900 },
			},
		},
	}),
	Make.screen({
		id = "Tailor",
		title = "Tailor and Hatter",
		doc = "p8: outfits and hats (layered clothing), dyes, try-on mirror; p6: 250 to 700 Eagles as sets or pieces",
		blocks = {
			list("outfits", "Outfits and hats", { "name", "eagles", "owned" }, {
				act("Tailor.TryOn", "Try on", { item = S }),
				act("Tailor.Buy", "Buy", { item = S }),
			}),
			list("dyes", "Dyes", { "name", "price" }, { act("Tailor.Dye", "Use", { dye = S }) }),
		},
		actions = { act("Tailor.Store", "Store") },
		sample = {
			outfits = { { item = "DrifterSet", name = "Drifter set", eagles = 450, owned = false } },
			dyes = { { dye = "Rust", name = "Rust", price = 30 } },
		},
	}),
	Make.screen({
		id = "Stables",
		doc = "p8: buy, store and summon horses; horse cosmetics. p6: coats, saddles and trail effects, 200 to 600 Eagles",
		blocks = {
			list("horses", "Your horses", { "name", "breed", "stabled" }, {
				act("Stables.Summon", "Summon", { horse = S }),
				act("Stables.Stable", "Stable it", { horse = S }),
			}),
			list("forSale", "For sale", { "name", "price" }, { act("Stables.Buy", "Buy", { horse = S }) }),
			list("cosmetics", "Coats, saddles, trails", { "name", "eagles", "owned" }, {
				act("Stables.Equip", "Use", { item = S }),
				act("Stables.BuyCosmetic", "Buy", { item = S }),
			}),
		},
		sample = {
			horses = { { horse = "H1", name = "Dusty", breed = "Mustang", stabled = false } },
			forSale = { { horse = "Paint", name = "Paint horse", price = 600 } },
			cosmetics = { { item = "BlackSaddle", name = "Black saddle", eagles = 200, owned = false } },
		},
	}),
	Make.screen({
		id = "Assay",
		title = "Assay office",
		doc = "p8: sell ore, gold and starsteel at a walk-up window, with a weigh-in",
		size = Vector2.new(520, 360),
		blocks = {
			list("ore", "Your ore", { "name", "count", "price", "total" }, { act("Assay.Sell", "Sell", { ore = S }) }),
			stat("grandTotal", "All of it"),
		},
		actions = { act("Assay.SellAll", "Sell all") },
		sample = {
			ore = { { ore = "SilverOre", name = "Silver ore", count = 12, price = 8, total = 96 } },
			grandTotal = 96,
		},
	}),
	Make.screen({
		id = "Fence",
		title = "Fence",
		doc = "p8: sell stolen loot from holdups at a back-door counter; selling ends the marked-carrier state. p5: lockpicks at the outlaw fence camp",
		blocks = {
			stat("marked", "You are a marked carrier"),
			list("loot", "Stolen loot", { "name", "payout" }, { act("Fence.Sell", "Sell", { serial = S }) }),
			list("stock", "Under the counter", { "name", "price", "level" }, { act("Fence.Buy", "Buy", { item = S }) }),
		},
		sample = {
			marked = true,
			loot = { { serial = "SB-77", name = "Strongbox", payout = 220 } },
			stock = { { item = "Lockpicks", name = "Lockpicks", price = 60, level = 8 } },
		},
	}),
	Make.screen({
		id = "Stash",
		title = "Bank stash",
		doc = "p8: your stash (Prompt_Stash); p6: Big Saddlebags doubles bank and saddlebag space",
		blocks = {
			stat("used", "Used"),
			stat("capacity", "Space"),
			list("stash", "In the stash", { "name", "count" }, { act("Stash.Withdraw", "Take", { serial = S }) }),
			list("bag", "In your bag", { "name", "count" }, { act("Stash.Deposit", "Store", { serial = S }) }),
		},
		sample = {
			used = 4,
			capacity = 50,
			stash = { { serial = "B1", name = "Silver ore", count = 30 } },
			bag = { { serial = "B2", name = "Rattlesnake hide", count = 3 } },
		},
	}),
	Make.screen({
		id = "CampStash",
		title = "Camp",
		doc = "p5 camp kit: a respawn point, a cook fire and a small stash",
		blocks = {
			list("stash", "Camp stash", { "name", "count" }, { act("CampStash.Withdraw", "Take", { serial = S }) }),
			list("bag", "In your bag", { "name", "count" }, { act("CampStash.Deposit", "Store", { serial = S }) }),
		},
		actions = { act("CampStash.SetRespawn", "Respawn here"), act("CampStash.Cook", "Cook") },
		sample = {
			stash = { { serial = "C1", name = "Field tonic", count = 1 } },
			bag = { { serial = "C2", name = "Silver ore", count = 5 } },
		},
	}),
	Make.screen({
		id = "Wardrobe",
		doc = "p8 Hotel: a wardrobe to change outfits and cosmetic loadouts; set your home spawn",
		blocks = {
			list("outfits", "Owned outfits and hats", { "name", "slot" }, { act("Wardrobe.Wear", "Wear", { item = S }) }),
			list("loadouts", "Saved looks", { "name" }, {
				act("Wardrobe.UseLoadout", "Use", { loadout = S }),
				act("Wardrobe.DeleteLoadout", "Delete", { loadout = S }, "Delete this saved look?"),
			}),
			input("loadoutName", "Name for this look"),
		},
		actions = {
			act("Wardrobe.SaveLoadout", "Save current look", { loadoutName = S }),
			act("Wardrobe.SetHomeSpawn", "Home spawn here"),
		},
		sample = {
			outfits = { { item = "BlackStetson", name = "Black Stetson", slot = "Hat" } },
			loadouts = { { loadout = "L1", name = "Sunday best" } },
		},
	}),

	-- Boards and papers --------------------------------------------------
	Make.screen({
		id = "BountyBoard",
		title = "Bounty board",
		doc = "p8 Marshal's Office: bounty board and wanted posters, turn in bounties, pay off your own Notoriety. p3: twenty bandit templates plus one Most Wanted a week; some posters are wrong",
		blocks = {
			stat("yourBounty", "Your bounty ($)"),
			stat("notoriety", "Your Notoriety"),
			stat("mostWanted", "Most Wanted this week"),
			list("posters", "Wanted posters", { "name", "reward", "level" }, { act("BountyBoard.Take", "Take it", { bounty = S }) }),
			list("active", "Your bounties", { "name", "status" }, {
				act("BountyBoard.TurnIn", "Turn in", { bounty = S }),
				act("BountyBoard.Drop", "Drop", { bounty = S }),
			}),
			list("players", "Wanted players", { "name", "bounty" }),
			note("A bounty pays 10 kills' XP plus the money; a live delivery to the jail pays the full bounty."),
		},
		actions = { act("BountyBoard.PayNotoriety", "Pay off Notoriety") },
		sample = {
			yourBounty = 0,
			notoriety = 5,
			mostWanted = "One-Ear Jack (150 Eagles)",
			posters = { { bounty = "B12", name = "Cactus Pete", reward = "$120", level = 9 } },
			active = { { bounty = "B9", name = "Slim Wade", status = "Tracking" } },
			players = { { name = "Sam", bounty = 300 } },
		},
	}),
	Make.screen({
		id = "Train",
		title = "Train tickets",
		doc = "p8: tickets and fast travel on the timetable; p3: ride along, or pay to skip the trip. Drawn as a talk with the station's clerk (DialogueController.Tickets); the server's World/Railway sells the tickets and runs the trip (the TrainTrip hud bit). The Boot Hill spur at midnight waits for update 1",
		blocks = {
			stat("station", "Station"),
			stat("dollars", "Your Dollars"),
			list("departures", "Departures", { "to", "toName", "leavesAt", "rideSeconds", "ticket", "skip" }, {
				act("Train.Ticket", "Ride", { route = S }),
				act("Train.Skip", "Skip trip", { route = S }),
			}),
		},
		closeIntent = "Train.Leave",
		sample = {
			station = "Dustwater",
			dollars = 1250,
			departures = {
				{ route = "DustwaterRelay", to = "Relay", toName = "Relay Halt", leavesAt = 0, rideSeconds = 34, ticket = 5, skip = 15 },
			},
		},
	}),
	Make.screen({
		id = "StageSchedule",
		title = "Stage office",
		doc = "p4: the stage office posts schedules (stagecoaches, freight, express car, Pony Express, settler wagons); escort jobs; haul your own freight for double pay",
		blocks = {
			list("runs", "Runs", { "kind", "route", "leaves" }, { act("StageSchedule.Escort", "Escort", { run = S }) }),
			list("freight", "Haul it yourself (double pay, others may rob it)", { "route", "pay" }, {
				act("StageSchedule.Haul", "Haul", { run = S }),
			}),
		},
		sample = {
			runs = { { run = "S1", kind = "Stagecoach", route = "Dustwater to Meridian City", leaves = "14:00" } },
			freight = { { run = "F1", route = "Dustwater to the mine", pay = "$180" } },
		},
	}),
	Make.screen({
		id = "Scrapbook",
		doc = "p8: your scrapbook of collections; p3: wanted posters, Gazette clippings, a poet bandit's verses, lore pages",
		blocks = {
			list("sets", "Collections", { "name", "found", "total" }, { act("Scrapbook.View", "Open", { set = S }) }),
			list("pieces", "Pieces in this set", { "name", "found" }),
		},
		sample = {
			sets = { { set = "Posters", name = "Wanted posters", found = 3, total = 20 } },
			pieces = { { name = "Cactus Pete", found = true } },
		},
	}),
	Make.screen({
		id = "TreasureMap",
		title = "Treasure map",
		doc = "p3: eight maps at launch; p4: pieces from stagecoaches; p5: the shovel digs up caches",
		size = Vector2.new(480, 320),
		blocks = { stat("map", "Map"), stat("pieces", "Pieces found"), stat("piecesTotal", "Pieces in all"), text("clue", "Clue") },
		actions = { act("TreasureMap.Waypoint", "Waypoint") },
		sample = { map = "The Dry Wash map", pieces = 2, piecesTotal = 4, clue = "Three paces east of the split rock" },
	}),

	-- Brands and paid items ----------------------------------------------
	Make.screen({
		id = "BrandRoll",
		title = "Brand roll",
		doc = "p9: odds for every outcome, pity counter, then the reveal; odds on screen before you pay. p6: Common 55%, Rare 33%, Epic 10%, Legendary 2%; a Legendary by roll 50, every tenth roll Epic or better",
		size = Vector2.new(640, 460),
		blocks = {
			stat("eagles", "Your Eagles"),
			stat("current", "Your Brand"),
			stat("tokens", "Roll tokens"),
			stat("rerolls", "Starsteel rerolls"),
			stat("sinceLegendary", "Rolls since a Legendary (one by roll 50)"),
			stat("untilEpic", "Rolls until Epic or better (every 10th)"),
			list("odds", "Odds", { "rarity", "chance" }),
			list("brands", "Every Brand", { "name", "rarity", "chance" }),
			note(Odds.ROUNDED), -- the per-Brand chances are rounded
			note("Where paid random items are restricted, rolls use only Eagles earned in play (PolicyService)."),
		},
		actions = {
			act("BrandRoll.Roll", "Roll (100)"),
			act("BrandRoll.Roll10", "Roll x10 (1,000)"),
			act("BrandRoll.UseToken", "Use a token"),
			act("BrandRoll.Reroll", "Starsteel reroll"),
		},
		sample = {
			eagles = 85,
			current = "Dust Devil (Epic)",
			tokens = 0,
			rerolls = 1,
			sinceLegendary = 12,
			untilEpic = 4,
			odds = {
				{ rarity = "Common", chance = "55%" },
				{ rarity = "Rare", chance = "33%" },
				{ rarity = "Epic", chance = "10%" },
				{ rarity = "Legendary", chance = "2%" },
			},
			brands = { { name = "Dust Devil", rarity = "Epic", chance = "?" } },
		},
	}),
	Make.screen({
		id = "BrandSeal",
		title = "Brand Seal",
		doc = "p6: pick any Epic Brand outright for 1,300 Eagles, the path that is not random",
		blocks = {
			stat("eagles", "Your Eagles"),
			list("epics", "Epic Brands", { "name", "effect" }, {
				act("BrandSeal.Buy", "Seal it", { brand = S }),
			}),
		},
		sample = { eagles = 85, epics = { { brand = "DustDevil", name = "Dust Devil", effect = "A whirlwind that throws foes" } } },
	}),
	Make.screen({
		id = "PosterKit",
		title = "Wanted Poster Kit",
		doc = "p6 pass: pick your portrait, pose and title on wanted posters and in the Gazette",
		blocks = {
			stat("current", "Now"),
			list("poses", "Poses", { "name" }, { act("PosterKit.Pose", "Use", { pose = S }) }),
			input("title", "Title on your poster"),
		},
		actions = { act("PosterKit.SaveTitle", "Save title", { title = S }), act("PosterKit.Portrait", "Retake portrait") },
		sample = { current = "Arms crossed, 'The Quiet One'", poses = { { pose = "ArmsCrossed", name = "Arms crossed" } } },
	}),
	Make.screen({
		id = "FrontierPass",
		title = "Frontier Pass",
		doc = "p6 (after launch): the premium track of each season; the free track pays Eagles too (300 a season)",
		blocks = {
			stat("season", "Season"),
			stat("tier", "Your tier"),
			stat("premium", "Premium track"),
			list("tiers", "Tiers", { "tier", "free", "premium", "claimed" }, { act("FrontierPass.Claim", "Claim", { tier = N }) }),
		},
		actions = { act("FrontierPass.BuyPremium", "Buy premium") },
		sample = {
			season = 1,
			tier = 3,
			premium = false,
			tiers = { { tier = 1, free = "25 Eagles", premium = "Dusty coat", claimed = true } },
		},
	}),

	-- Players and PvP ----------------------------------------------------
	Make.screen({
		id = "PlayerActions",
		title = "Player",
		doc = "p9: trade opens from another player; p3: duels anywhere by challenge; p4 posses; gangs after launch",
		size = Vector2.new(460, 340),
		blocks = {
			stat("name", "Name"),
			stat("level", "Level"),
			stat("bounty", "Bounty"),
			stat("posse", "Posse"),
			input("wager", "Duel wager ($)"),
		},
		actions = {
			act("PlayerActions.Duel", "Duel", { player = S, wager = N }),
			act("PlayerActions.Posse", "Posse invite", { player = S }),
			act("PlayerActions.Trade", "Trade", { player = S }),
			act("PlayerActions.Gang", "Gang invite", { player = S }),
		},
		sample = { player = "1001", name = "Sam", level = 11, bounty = 0, posse = "-", wager = 0 },
	}),
	Make.screen({
		id = "Trade",
		doc = "p9 (after launch): both offers, two confirmations, a 3-second lock; any change resets both. Same server only. Drawn by TradeWindow; rows carry the Tables/Items key (`item`)",
		size = Vector2.new(680, 460),
		blocks = {
			stat("with", "Trading with"),
			stat("youConfirmed", "You confirmed"),
			stat("theyConfirmed", "They confirmed"),
			stat("lock", "Lock (seconds)"),
			stat("locking", "Locked"),
			list("mine", "Your offer", { "item", "name", "count" }, { act("Trade.Remove", "Take back", { serial = S }) }),
			list("theirs", "Their offer", { "item", "name", "count" }),
			list("bag", "Your bag (tradeable only)", { "item", "name", "count" }, { act("Trade.Add", "Offer", { serial = S }) }),
			note("Eagles, anything bought with Eagles or Robux, and engraved guns can't be traded."),
		},
		-- rev: which offers this screen shows, so a confirm pressed on old ones is refused
		actions = { act("Trade.Confirm", "Confirm", { rev = N }) },
		closeIntent = "Trade.Cancel",
		sample = {
			with = "Sam",
			youConfirmed = false,
			theyConfirmed = false,
			lock = 3,
			locking = false,
			rev = 1,
			mine = {
				{ serial = "T1", item = "SilverOre", name = "Silver Ore", count = 10 },
				{ serial = "T2", item = "Haversack", name = "Haversack", count = 1 },
			},
			theirs = {
				{ serial = "T3", item = "StarsteelShard", name = "Starsteel Shard", count = 1 },
				{ serial = "T4", item = "DireWolfPelt", name = "Dire Wolf Pelt", count = 4 },
				{ serial = "T5", item = "TrailbossRepeater", name = "Trailboss Repeater", count = 1 },
			},
			bag = {
				{ serial = "T6", item = "GoldOre", name = "Gold Ore", count = 6 },
				{ serial = "T7", item = "CopperOre", name = "Copper Ore", count = 22 },
				{ serial = "T8", item = "WolfPelt", name = "Wolf Pelt", count = 9 },
				{ serial = "T9", item = "CoyoteHide", name = "Coyote Hide", count = 14 },
				{ serial = "T10", item = "TarantulaSilk", name = "Tarantula Silk", count = 3 },
				{ serial = "T11", item = "GiantRattlerSkin", name = "Giant Rattler Skin", count = 2 },
				{ serial = "T12", item = "Lantern", name = "Lantern", count = 1 },
				{ serial = "T13", item = "Pick", name = "Pick", count = 1 },
				{ serial = "T14", item = "Shovel", name = "Shovel", count = 1 },
				{ serial = "T15", item = "DrifterHat", name = "Drifter's Hat", count = 1 },
				{ serial = "T16", item = "PossiblesBag", name = "Possibles Bag", count = 1 },
				{ serial = "T17", item = "MessengerGun", name = "Messenger Gun", count = 1 },
				{ serial = "T18", item = "CampKit", name = "Camp Kit", count = 1 },
			},
		},
	}),
	Make.screen({
		id = "Duel",
		doc = "p9: letterbox, opponent card, the noon countdown, the result. p3: nothing is lost except an agreed wager",
		size = Vector2.new(460, 320),
		blocks = {
			stat("opponent", "Opponent"),
			stat("opponentLevel", "Level"),
			stat("wager", "Wager"),
			stat("countdown", "Countdown"),
			stat("result", "Result"),
			stat("ladder", "Ladder change"),
			note("Draw and fire with the normal controls."),
		},
		sample = { opponent = "Sam", opponentLevel = 11, wager = "$50", countdown = 3, result = "-", ladder = "-" },
	}),
	Make.screen({
		id = "DuelLadder",
		title = "Duel ladder",
		doc = "p3, p4: a ranked ladder at noon",
		blocks = { stat("yourRank", "Your rank"), list("ranks", "Ladder", { "rank", "name", "wins" }) },
		sample = { yourRank = 14, ranks = { { rank = 1, name = "Sam", wins = 30 } } },
	}),

	-- Instances and knock-outs -------------------------------------------
	Make.screen({
		id = "Lobby",
		title = "Instance",
		doc = "p4: private copies for a posse, joined by teleport, scaled to the group; once a day at full XP",
		blocks = {
			stat("place", "Place"),
			stat("fullXpUsed", "Today's full-XP clear used"),
			list("members", "Posse", { "name", "ready" }),
		},
		actions = { act("Lobby.Ready", "Ready"), act("Lobby.Enter", "Enter") },
		closeIntent = "Lobby.Leave",
		sample = { place = "The Old Mine", fullXpUsed = false, members = { { name = "You", ready = true } } },
	}),
	Make.screen({
		id = "HeistRoles",
		title = "Heist roles",
		doc = "p3: lookout, safecracker and driver; Q9 teaches heists and co-op roles",
		size = Vector2.new(480, 320),
		blocks = { list("roles", "Roles", { "name", "takenBy" }, { act("HeistRoles.Take", "Take", { role = S }) }) },
		sample = {
			roles = {
				{ role = "Lookout", name = "Lookout", takenBy = "-" },
				{ role = "Safecracker", name = "Safecracker", takenBy = "Sam" },
				{ role = "Driver", name = "Driver", takenBy = "-" },
			},
		},
	}),
	Make.screen({
		id = "RunResult",
		title = "Run result",
		doc = "p4: shared loot; p3: a heist can leave you with a bounty afterward",
		size = Vector2.new(480, 340),
		blocks = {
			stat("place", "Place"),
			stat("xp", "XP"),
			stat("dollars", "Dollars"),
			stat("eagles", "Eagles"),
			list("loot", "Loot", { "name", "rarity" }),
			stat("bounty", "New bounty"),
		},
		sample = { place = "The Old Mine", xp = 900, dollars = 140, eagles = 0, loot = { { name = "Trail duster", rarity = "Rare" } }, bounty = 0 },
	}),
	Make.screen({
		id = "KnockedOut",
		title = "Knocked out",
		doc = "p9: respawn options and anything dropped in the crater; short and bloodless. p3: Lawless ground drops the gun in hand, some starsteel and cash, half the ore",
		size = Vector2.new(480, 340),
		blocks = {
			text("cause"),
			stat("cost", "Cost"),
			list("dropped", "Dropped in the crater", { "name" }),
			list("spawns", "Get up at", { "name" }, { act("KnockedOut.Respawn", "Go", { spawn = S }) }),
		},
		sample = {
			cause = "A brimstone scorpion got you.",
			cost = "$12",
			dropped = { { name = "Half your silver ore (6)" } },
			spawns = { { spawn = "Home", name = "Hotel (home spawn)" }, { spawn = "Camp", name = "Your camp" } },
		},
	}),

	-- Minigames ----------------------------------------------------------
	minigame("Mining", "Mining", "p4: each pan or swing asks for a well-timed tap; never auto-mining", "Pan the gravel"),
	minigame("Lockpick", "Lockpick", "p4, p5: quiet but slower than dynamite; strongboxes and cell doors", "Set the pins"),
	minigame("VaultCrack", "Crack the vault", "p3: crack the last tumbler while the alarm bell rings", "Find the tumbler"),
	minigame("Bronco", "Break the bronco", "p3: stay on a wild horse for eight seconds to tame it", "Hold on"),
	minigame("Rhythm", "Steam drill contest", "p3 (update 2): race the company's steam drill in a rhythm contest", "Swing on the beat"),

	-- After launch -------------------------------------------------------
	Make.screen({
		id = "Gang",
		doc = "p4 (after launch): named gangs with ranks, a hideout and chat across servers",
		blocks = {
			stat("name", "Gang"),
			stat("rank", "Your rank"),
			list("members", "Members", { "name", "rank" }, {
				act("Gang.Promote", "Promote", { member = S }),
				act("Gang.Kick", "Kick", { member = S }),
			}),
			input("gangName", "Name for a new gang"),
			input("invite", "Player to invite"),
		},
		actions = {
			act("Gang.Create", "Create", { gangName = S }),
			act("Gang.Invite", "Invite", { invite = S }),
			act("Gang.Banner", "Banner"),
			act("Gang.Leave", "Leave", nil, "Leave your gang?"),
		},
		sample = { name = "-", rank = "-", members = { { member = "1001", name = "Sam", rank = "Boss" } } },
	}),
	Make.screen({
		id = "GangBanner",
		title = "Gang banner",
		doc = "p6 (after launch): a custom emblem for your gang's hideout and posters",
		blocks = {
			stat("current", "Now"),
			list("emblems", "Emblems", { "name" }, { act("GangBanner.Emblem", "Use", { emblem = S }) }),
			list("colours", "Colours", { "name" }, { act("GangBanner.Colour", "Use", { colour = S }) }),
		},
		actions = { act("GangBanner.Save", "Save") },
		sample = {
			current = "Skull on red",
			emblems = { { emblem = "Skull", name = "Skull" } },
			colours = { { colour = "Red", name = "Red" } },
		},
	}),
	Make.screen({
		id = "Claim",
		title = "Mining claim",
		doc = "p4 (update 4): stake a claim in Bonanza, upgrade rocker to sluice to stamp mill; claim jumpers raid it; the gold rides out on the gold coach",
		blocks = { stat("tier", "Tier"), stat("gold", "Gold built up"), stat("raid", "Raid"), stat("claims", "Claims") },
		actions = {
			act("Claim.Stake", "Stake a claim"),
			act("Claim.Upgrade", "Upgrade"),
			act("Claim.Collect", "Collect"),
			act("Claim.Ship", "Ship on the coach"),
		},
		sample = { tier = "Rocker", gold = 40, raid = "Quiet", claims = "1 of 1" },
	}),
	Make.screen({
		id = "Crafting",
		title = "Workbench",
		doc = "p4 (after launch): turn ore, starsteel and parts into gear upgrades; p5: only special starsteel rounds are crafted",
		blocks = { list("recipes", "Recipes", { "name", "needs", "makes" }, { act("Crafting.Make", "Make", { recipe = S }) }) },
		sample = { recipes = { { recipe = "StarsteelRounds", name = "Starsteel rounds", needs = "1 shard, 5 silver ore", makes = "12 rounds" } } },
	}),
	Make.screen({
		id = "JobBoard",
		title = "Job board",
		doc = "p6: the town's bounty and job board; jobs are taken and paid here. Drawn by QuestController",
		blocks = {
			stat("mine", "Your jobs"),
			list("jobs", "Posted", { "tag", "name", "status" }, {
				act("JobBoard.Take", "Take the job", { quest = S }),
				act("JobBoard.GiveUp", "Give it up", { quest = S }),
				act("JobBoard.Collect", "Collect pay", { quest = S }),
			}),
		},
		closeIntent = "JobBoard.Close",
		sample = {
			mine = 0,
			reach = 16,
			jobs = {
				{ quest = "Rattlebarrel", tag = "MOST WANTED", wanted = true, name = "Old Rattlebarrel", about = "Two pack mules this week.", repeats = "Weekly", status = "open", goals = { { label = "Rattlebarrel", have = 0, need = 1 } }, rewards = { { icon = "coin", text = "$150" } } },
				{ quest = "Stingers", tag = "JOB", wanted = false, name = "Stingers on the Flats", about = "The freight road runs through them.", repeats = "Weekly", status = "taken", goals = { { label = "Scorpion", have = 2, need = 6 } }, rewards = { { icon = "coin", text = "$40" } } },
			},
		},
	}),
	-- The trade stations (Server Stations; drawn by StationScreens, laid out in TradeLayouts).
	station("ClaimBoard", "Claim board", "Mining", "Trade Screens Mock: Mining's tree as a mine shaft; points spend only here", {
		trade = "mining",
		level = 7,
		xp = 434,
		xpMax = 700,
		points = 3,
		skills = {
			{ skill = "SureSwing", rank = 2 },
			{ skill = "RichSeams", rank = 1 },
			{ skill = "ProspectorsEye", rank = 0 },
			{ skill = "PanMaster", rank = 0 },
			{ skill = "HardRock", rank = 0, problem = "level too low" },
			{ skill = "LuckyStrike", rank = 0, problem = "level too low" },
			{ skill = "Blasting", rank = 0, problem = "level too low" },
		},
	}),
	station("GunsmithBench", "Gunsmith's bench", "Gunsmithing", "Trade Screens Mock: Work and Skills tabs; Gunsmithing's tree as a blueprint; points spend only here", {
		trade = "gunsmithing",
		level = 4,
		xp = 120,
		xpMax = 400,
		points = 1,
		skills = {
			{ skill = "GunPartsI", rank = 1 },
			{ skill = "ThriftyBench", rank = 1 },
			{ skill = "QuickBench", rank = 0 },
			{ skill = "FineGuns", rank = 0, problem = "level too low" },
			{ skill = "GunPartsII", rank = 0, problem = "level too low" },
			{ skill = "Engraving", rank = 0, problem = "level too low" },
			{ skill = "GunPartsIII", rank = 0, problem = "level too low" },
		},
	}),
	Make.screen({
		id = "Auction",
		title = "Auction house",
		doc = "p9 (after launch): search, list, bid, escrow, mailbox at the bank counter; p4: shared by every server",
		size = Vector2.new(700, 480),
		blocks = {
			input("search", "Search"),
			input("bid", "Your bid ($)"),
			list("listings", "Listings", { "name", "rarity", "serial", "price", "endsIn" }, {
				act("Auction.Bid", "Bid", { listing = S, bid = N }),
				act("Auction.Buy", "Buy now", { listing = S }),
			}),
			list("mine", "Your listings and bids", { "name", "price", "state" }, { act("Auction.Cancel", "Cancel", { listing = S }) }),
			input("price", "Asking price ($)"),
			list("bag", "List from your bag", { "name", "count" }, { act("Auction.List", "List", { serial = S, price = N }) }),
			note("Items that can't be traded are left out."),
		},
		actions = { act("Auction.Search", "Search", { search = S }), act("Auction.Collect", "Collect") },
		sample = {
			search = "",
			listings = { { listing = "L1", name = "Trail duster", rarity = "Rare", serial = "D-0042", price = 300, endsIn = "2h" } },
			mine = { { listing = "L2", name = "Silver ore x20", price = 90, state = "Listed" } },
			bag = { { serial = "A9", name = "Lucky horseshoe", count = 1 } },
		},
	}),
	Make.screen({
		id = "Mailbox",
		doc = "p8 (after launch): the mailbox at the express office; auction sales and gifts arrive here",
		blocks = { list("mail", "Mail", { "from", "what", "when" }, { act("Mailbox.Collect", "Collect", { mail = S }) }) },
		actions = { act("Mailbox.CollectAll", "Collect all") },
		sample = { mail = { { mail = "M1", from = "Auction house", what = "$300 for Trail duster", when = "1h ago" } } },
	}),
	Make.screen({
		id = "Emotes",
		doc = "p6 Emote Pack: six frontier emotes (tip the hat, spin the revolver). The doc doesn't say how the wheel opens",
		size = Vector2.new(420, 340),
		blocks = { list("emotes", "Emotes", { "name" }, { act("Emotes.Play", "Play", { emote = S }) }) },
		sample = { emotes = { { emote = "TipHat", name = "Tip the hat" }, { emote = "SpinRevolver", name = "Spin the revolver" } } },
	}),
}
