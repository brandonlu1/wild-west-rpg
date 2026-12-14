--!strict
--[[
	Hud: the always-on bits around the edges of the screen, each hidden until
	a backend sends it data (UiBridge.set). Page numbers are the design
	document's (p9 is the interface page).

	The HUD (Controllers/Hud) draws Level, Working, Money, Compass, TrackedQuest,
	StatusEffects and ZoneStatus for real (ScreenController.claimHud), from the
	same data, and Ammo for real from the simulation's own magazine (no
	server data; a tap on it is the Reload input); the rest stay placeholder
	boxes, kept for later (the HUD plan, 2026-12-03).

	Already built, so not listed here: health and stamina (Hud), the hotbar
	and weapon slots (Hud, LoadoutController), the Brand button
	(BrandController), the phone pad (Hud, MovementController), the
	crosshair (AimController), boss bars (ArmadilloRenderer,
	SnakeBossRenderer, JudgeRenderer) and damage numbers (EffectsHud).
]]

local Make = require(script.Parent.Make)

local act, here, list, stat, text, bar, note = Make.act, Make.here, Make.list, Make.stat, Make.text, Make.bar, Make.note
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
		doc = "p4 minimap; p9 open question: always on, or a compass only with the map a tap away",
		blocks = { stat("zone", "Zone"), list("markers", "Nearby", { "name", "kind", "distance" }) },
		sample = { zone = "Safe", markers = { { name = "Marshal's Office", kind = "quest", distance = 120 } } },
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
		doc = "p5: tools sit on a wheel of their own, off the skill bar; 11 at launch (lasso, pan, pick, shovel, lantern, spyglass, lockpicks, bear trap, tonic, camp kit)",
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
		doc = "p4: posses of up to four; your mates' health and knock-outs",
		blocks = { list("members", "Posse", { "name", "health", "state" }) },
		sample = { members = { { name = "Sam", health = 80, state = "ok" } } },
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
		doc = "p4: the noon and midnight cycle; p3: at high noon every Brand switches off",
		blocks = { stat("time", "Time"), stat("untilNoon", "Until noon"), stat("brandsOff", "Brands off") },
		sample = { time = "10:40", untilNoon = "1h 20m", brandsOff = false },
	}),
	Make.hud({
		id = "Objective",
		place = "right",
		doc = "p3 set pieces and world events (timers, waves, hold until dawn); p4 holdup steps: scout, stop it, beat the guards, crack the strongbox, get away",
		blocks = {
			text("title"),
			stat("timeLeft", "Time left"),
			stat("count", "Count"),
			list("steps", "Steps", { "step", "done" }),
			stat("carrying", "Carrying"),
		},
		sample = {
			title = "Hold the waystation until dawn",
			timeLeft = "2:40",
			count = "Wave 3 of 5",
			steps = { { step = "Scout", done = true }, { step = "Stop it", done = false } },
			carrying = "-",
		},
	}),
	Make.hud({
		id = "Spyglass",
		place = "top",
		doc = "p5: scout caravans, read wanted posters from far off and mark targets for the posse",
		blocks = { text("looking", "Looking at") },
		actions = { act("Spyglass.Mark", "Mark for posse") },
		sample = { looking = "Stagecoach, 3 guards" },
	}),
	Make.hud({
		id = "Boosts",
		place = "left",
		doc = "p6: XP Tonic (double XP for an hour), the 2x XP pass and other boosts, with the time left",
		blocks = { list("boosts", "Boosts", { "name", "minutesLeft" }) },
		sample = { boosts = { { name = "XP Tonic (2x XP)", minutesLeft = 42 } } },
	}),
	Make.hud({
		id = "EventBanner",
		title = "Event",
		place = "top",
		doc = "p3 world events (stampede, dust storm, midnight horde, star-fall); p6 legend hunts; p4 the gold coach, announced to the server",
		blocks = { text("event"), stat("where", "Where"), stat("timeLeft", "Time left") },
		actions = { act("EventBanner.Waypoint", "Waypoint") },
		sample = { event = "Star-fall!", where = "Dry Lake", timeLeft = "4:00" },
	}),
	Make.hud({
		id = "StarChart",
		title = "Star Chart",
		place = "top",
		doc = "p6 Star Chart pass: a ping when a starsteel shard falls or a legend hunt starts on your server (the shard still has to be reached)",
		blocks = { text("ping"), stat("where", "Where") },
		actions = { act("StarChart.Waypoint", "Waypoint") },
		sample = { ping = "A starsteel shard fell", where = "Dry Lake" },
	}),
	Make.hud({
		id = "TownPad",
		title = "In town",
		place = "bottomRight",
		doc = "p9: in town the action pad shrinks to Jump and Interact, and fades after 5 seconds out of combat",
		blocks = { stat("inTown", "In town"), stat("calm", "Out of combat (s)"), note("The real pad hides buttons; this only shows the state.") },
		sample = { inTown = true, calm = 5 },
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
