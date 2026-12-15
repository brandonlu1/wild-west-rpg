--!strict
--[[
	Hud: the always-on bits around the edges of the screen, each hidden until
	a backend sends it data (UiBridge.set). Page numbers are the design
	document's (p9 is the interface page).

	The HUD (Controllers/Hud) draws Level, Working, Money, Compass, TrackedQuest,
	StatusEffects, Boosts, ZoneStatus, EventBanner, Objective, Minimap,
	PosseBar, Spyglass and TownPad for real (ScreenController.claimHud),
	from the same data; Ammo, Clock and ToolWheel from the client's own state
	(the magazine, DayClock, the bag), with no server data. Notices draws
	StarChart and DialogueController TalkMarks. HorseBar stays a placeholder
	box, kept for later (the HUD plan, 2026-12-03; the remaining pieces,
	2026-12-14).

	Already built, so not listed here: health and stamina (Hud), the hotbar
	and weapon slots (Hud, LoadoutController), the Brand button
	(BrandController), the phone pad (Hud, MovementController), the
	crosshair (AimController), boss bars (ArmadilloRenderer,
	SnakeBossRenderer, JudgeRenderer) and damage numbers (EffectsHud).
]]

local Make = require(script.Parent.Make)

local act, here, list, stat, text, bar = Make.act, Make.here, Make.list, Make.stat, Make.text, Make.bar
local S = Make.S

return {
	Make.hud({
		id = "Level",
		place = "bottomLeft",
		doc = "p9 layout: health, level and XP; p4: levels 1 to 30, then the bar fills Renown",
		blocks = { stat("level", "Level"), bar("xp", "xpMax", "XP"), stat("renown", "Renown") },
		sample = { level = 12, xp = 340, xpMax = 900, renown = 0 },
	}),
	Make.hud({
		id = "Working",
		place = "bottomLeft",
		doc = "Trade Screens Mock: while a trade is worked the level badge shows it (Server Professions); UiBridge.close swaps back",
		blocks = { stat("name", "Trade"), stat("level", "Level"), bar("xp", "xpMax", "XP") },
		sample = { trade = "mining", name = "Mining", level = 7, xp = 434, xpMax = 700 },
	}),
	Make.hud({
		id = "Money",
		place = "topRight",
		doc = "p6: Dollars from play, Eagles the premium coin (earned and bought shown as one balance)",
		blocks = { stat("dollars", "Dollars"), stat("eagles", "Eagles") },
		sample = { dollars = 1250, eagles = 85 },
	}),
	Make.hud({
		id = "Compass",
		place = "top",
		doc = "p9 layout: compass and objective, top centre; a tap opens the Map. The client turns the strip with the camera and works out the distance; x and z place the objective's pin",
		blocks = { text("objective", "Objective"), stat("x", "X"), stat("z", "Z") },
		actions = { here("Compass.OpenMap", "Map") },
		sample = { objective = "Rattlesnake den", x = 240, z = -380 },
	}),
	Make.hud({
		id = "Minimap",
		place = "topRight",
		doc = "p4 minimap, round, top right on PC with the tracked quest under it (phones keep the compass, a tap from the Map); x and z in world studs; kind quest (held at the rim with its distance), town or event",
		blocks = { list("markers", "Nearby", { "name", "kind", "x", "z" }) },
		sample = {
			markers = {
				{ name = "Rattlesnake den", kind = "quest", x = 240, z = -380 },
				{ name = "Depot", kind = "town", x = 620, z = 90 },
				{ name = "Star-fall", kind = "event", x = 480, z = 250 },
			},
		},
	}),
	Make.hud({
		id = "TrackedQuest",
		title = "Tracked quest",
		place = "right",
		doc = "p9: tracked quest, one line; the Quests tab tracks up to 3",
		blocks = { text("title"), text("line") },
		actions = { here("TrackedQuest.OpenQuests", "Quests") },
		sample = { title = "Skins for the Tanner", line = "Rattlesnake skins 3/5" },
	}),
	Make.hud({
		id = "Ammo",
		place = "bottomRight",
		doc = "p9 layout '5/6'; p5: tap the counter to reload early, reserve ammo never runs out, throwables hold 3",
		blocks = { stat("loaded", "Loaded"), stat("holds", "Holds"), stat("throwables", "Throwables") },
		actions = { here("Ammo.Reload", "Reload") },
		sample = { loaded = 5, holds = 6, throwables = 3 },
	}),
	Make.hud({
		id = "StatusEffects",
		title = "Effects",
		place = "left",
		doc = "p4: poison, burning, stun, slow; p3: blind, stacking stings, set alight. Every icon has a label, colour never carries meaning alone",
		blocks = { list("effects", "Effects", { "name", "stacks", "seconds" }) },
		sample = { effects = { { name = "Poison", stacks = 2, seconds = 6 } } },
	}),
	Make.hud({
		id = "ToolWheel",
		title = "Tools",
		place = "bottom",
		doc = "p5: tools sit on a wheel of their own, off the skill bar; 11 at launch (lasso, pan, pick, shovel, lantern, spyglass, lockpicks, bear trap, tonic, camp kit). Drawn by ToolController from Tables.Tools and the bag while the Tool input is held, so it needs no data",
		blocks = { list("tools", "Tools", { "name", "count" }, { act("ToolWheel.Use", "Use", { tool = S }) }) },
		sample = {
			tools = {
				{ tool = "GoldPan", name = "Gold pan", count = 1 },
				{ tool = "Lasso", name = "Lasso", count = 1 },
				{ tool = "FieldTonic", name = "Field tonic", count = 2 },
			},
		},
	}),
	Make.hud({
		id = "HorseBar",
		title = "Horse",
		place = "bottom",
		doc = "p4: summon, ride, gallop on stamina and shoot from the saddle",
		blocks = { stat("horse", "Horse"), bar("stamina", "staminaMax", "Stamina"), stat("riding", "Riding") },
		actions = { act("HorseBar.Summon", "Summon"), act("HorseBar.Dismount", "Get off") },
		sample = { horse = "Dusty", stamina = 70, staminaMax = 100, riding = false },
	}),
	Make.hud({
		id = "PosseBar",
		title = "Posse",
		place = "left",
		doc = "p4: posses of up to four; your mates' health (0 to 100) and knock-outs: state down with seconds to revive, counted down on the client; userId for the headshot, the distance and the minimap's dot",
		blocks = { list("members", "Posse", { "name", "health", "state" }) },
		sample = {
			members = {
				{ name = "Eli", userId = 1, health = 80, state = "ok" },
				{ name = "Sam", health = 0, state = "down", seconds = 42 },
				{ name = "June", health = 55, state = "ok" },
			},
		},
	}),
	Make.hud({
		id = "ZoneStatus",
		title = "Zone",
		place = "topRight",
		doc = "p3: Safe, Outlaw and Lawless ground; only players with a bounty can be attacked; stolen loot marks its carrier on every map",
		blocks = {
			stat("zone", "Zone"),
			stat("bounty", "Your bounty ($)"),
			stat("notoriety", "Notoriety"),
			stat("marked", "Marked carrier"),
			stat("protected", "Spawn protection"),
		},
		sample = { zone = "Outlaw", bounty = 0, notoriety = 0, marked = false, protected = false },
	}),
	Make.hud({
		id = "Clock",
		place = "topRight",
		doc = "p4: the noon and midnight cycle; p3: at high noon every Brand switches off. Drawn by the client from DayClock (the zone chip's end, the Brand slot's noon cover), so it needs no data",
		blocks = { stat("time", "Time"), stat("untilNoon", "Until noon"), stat("brandsOff", "Brands off") },
		sample = { time = "10:40", untilNoon = "1h 20m", brandsOff = false },
	}),
	Make.hud({
		id = "Objective",
		place = "right",
		doc = "p3 set pieces and world events (timers, waves, hold until dawn); p4 holdup steps: scout, stop it, beat the guards, crack the strongbox, get away",
		blocks = {
			text("title"),
			stat("timeLeft", "Time left (s)"),
			stat("timeTotal", "Time in all (s)"),
			list("steps", "Steps", { "step", "state" }),
		},
		sample = {
			title = "Hold up the gold coach",
			icon = "flag",
			timeLeft = 162,
			timeTotal = 300,
			steps = { -- count is optional, per step
				{ step = "Beat the guards", state = "now", count = "4/6" },
				{ step = "Carrying the strongbox", state = "carry" },
				{ step = "Crack the strongbox", state = "next" },
				{ step = "Stop the coach", state = "done" },
			},
		},
	}),
	Make.hud({
		id = "Spyglass",
		place = "top",
		doc = "p5: scout caravans, read wanted posters from far off and mark targets for the posse; shown under the glass while the spyglass is at the eye (ToolController)",
		blocks = { text("kicker"), text("looking", "Looking at"), text("detail") },
		actions = { act("Spyglass.Mark", "Mark for posse") },
		sample = { kicker = "Wanted", looking = "Silas Crane", detail = "$400 bounty · Dustwater saloon · 1.4 km" },
	}),
	Make.hud({
		id = "Boosts",
		place = "left",
		doc = "p6: XP Tonic (double XP for an hour), the 2x XP pass and other boosts, with the time left; a ring each after the effects (kind: tonic, pass, round)",
		blocks = { list("boosts", "Boosts", { "name", "minutesLeft" }) },
		sample = {
			boosts = {
				{ name = "XP Tonic (2x XP)", minutesLeft = 42, kind = "tonic", bonus = "2x" },
				{ name = "2x XP pass", minutesLeft = "always", kind = "pass", bonus = "2x" },
			},
		},
	}),
	Make.hud({
		id = "EventBanner",
		title = "Event",
		place = "top",
		doc = "p3 world events (stampede, dust storm, midnight horde, star-fall); p6 legend hunts; p4 the gold coach, announced to the server; a chip under the zone chip, timeLeft in seconds (counted down on the client) or words, x and z for the distance",
		blocks = { text("event"), stat("where", "Where"), stat("timeLeft", "Time left (s)") },
		actions = { act("EventBanner.Waypoint", "Waypoint") },
		sample = { event = "Star-fall", where = "Dry Lake", timeLeft = 240, icon = "shard", x = 480, z = 250 },
	}),
	Make.hud({
		id = "StarChart",
		title = "Star Chart",
		place = "top",
		doc = "p6 Star Chart pass: a ping when a starsteel shard falls or a legend hunt starts on your server (the shard still has to be reached); Notices shows it as the world-event card, once per ping; place (a Map place) sets the waypoint when marked",
		blocks = { text("ping"), text("sub"), stat("where", "Where") },
		actions = { act("StarChart.Waypoint", "Waypoint") },
		sample = { ping = "A shard fell at Copper Creek", sub = "Starsteel lies where it lands, for 5 minutes", where = "Copper Creek" },
	}),
	Make.hud({
		id = "TownPad",
		title = "In town",
		place = "bottomRight",
		doc = "p9: in town, 5 seconds out of a fight, the phone pad's fight buttons step aside and TALK takes Fire's place while a prompt shows; Sprint and Jump stay. Phones only",
		blocks = { stat("inTown", "In town"), stat("calm", "Out of combat (s)") },
		sample = { inTown = true, calm = 5 },
	}),
	Make.hud({
		id = "TrainTrip",
		title = "Train trip",
		place = "top",
		doc = "p3: riding the train after a ticket (World/Railway): the conductor's cut scene while it waits, the ride's strip and SKIP THE REST, or the fade of a skipped trip; times on the server's clock. Drawn by the TrainRide controller; closed on arrival",
		blocks = {
			stat("route", "Route"),
			stat("leavesAt", "Leaves (server time)"),
			stat("arrivesAt", "Arrives (server time)"),
			stat("skipped", "Skipped"),
		},
		actions = { act("Train.SkipRest", "Skip the rest") },
		sample = { route = "DustwaterRelay", leavesAt = 0, arrivesAt = 34, skipped = false },
	}),
	Make.hud({
		id = "TalkMarks",
		title = "Talk markers",
		place = "top",
		doc = "the marker over a townsperson with a quest for you: ! to offer one, ? to hand one in (Server Npc/Dialogue; drawn over their heads by DialogueController)",
		blocks = { list("marks", "Townsfolk", { "npc", "mark" }) },
		sample = { marks = { { npc = "sheriff", mark = "offer" } } },
	}),
}
