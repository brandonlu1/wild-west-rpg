--!strict
--[[
	World: labels over heads and objects. The server tags a part or model
	"WorldLabel", sets its attribute Label to one of these ids and one
	attribute per field (attributes replicate, so no remote is needed); every
	client draws a BillboardGui over it. Fields are plain values only.

	Already built: enemy health bars (Feel.HealthBars) and damage numbers
	(EffectsHud). Interact prompts are Roblox ProximityPrompts made by the
	server (Prompt_ spots, p8).
]]

local Make = require(script.Parent.Make)

local stat, text, bar = Make.stat, Make.text, Make.bar

return {
	Make.world({
		id = "Nameplate",
		title = "Player",
		doc = "p3: titles, a bounty marker (only players with a bounty can be attacked in Outlaw land), the carrier mark; p4 posses",
		blocks = { text("name"), stat("title", "Title"), stat("level", "Level"), stat("bounty", "Bounty"), stat("marked", "Carrying loot") },
		sample = { name = "Sam", title = "Trail Hand", level = 11, bounty = 0, marked = false },
	}),
	Make.world({
		id = "EnemyLabel",
		title = "Enemy",
		doc = "p4: enemy levels (XP falls off 5 levels below you), named elites; health in ember",
		blocks = { text("name"), stat("level", "Level"), bar("health", "maxHealth", "Health") },
		sample = { name = "Brimstone scorpion", level = 14, health = 300, maxHealth = 420 },
	}),
	Make.world({
		id = "NpcLabel",
		title = "NPC",
		doc = "p8: NPC_ spots with a role; a quest to accept or turn in",
		blocks = { text("name"), stat("role", "Role"), stat("quest", "Quest") },
		sample = { name = "Marshal Reyes", role = "Marshal", quest = "New" },
	}),
	Make.world({
		id = "LootLabel",
		title = "Loot",
		doc = "p4 drops; p6: a dropped gun in Lawless ground; rarity shown as a label too",
		blocks = { text("name"), stat("rarity", "Rarity") },
		sample = { name = "Trail duster", rarity = "Rare" },
	}),
	Make.world({
		id = "NoticeBoard",
		title = "Notice board",
		doc = "p8: Board_ (bounties, train timetable, Gazette posters); interacting opens the matching screen",
		blocks = { text("board"), text("headline") },
		sample = { board = "Bounties", headline = "WANTED: Cactus Pete, $120" },
	}),
	Make.world({
		id = "CarrierMark",
		title = "Carrier",
		doc = "p3: a robbed strongbox or herd marks its carrier on every map",
		blocks = { text("carrying") },
		sample = { carrying = "Strongbox" },
	}),
	Make.world({
		id = "SpyglassMark",
		title = "Marked",
		doc = "p5: the spyglass marks targets for the posse",
		blocks = { stat("markedBy", "Marked by") },
		sample = { markedBy = "Sam" },
	}),
	Make.world({
		id = "Waypoint",
		doc = "p4: waypoints",
		blocks = { text("name"), stat("distance", "Distance") },
		sample = { name = "Rattlesnake den", distance = "300 studs" },
	}),
}
