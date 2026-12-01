--!strict
--[[
	NpcTypes: stats once per type ("Shared tables" in the architecture).
	Each live NPC keeps only its own state (health, position, target) and points
	at its type here, so a hundred bandits share one copy of these numbers.

	XP for a kill comes from level: 10 + 3 x level (Experience and levels page).

	Status: the test targets (Server TrainingDummies) and the Gunslinger
	(Server Gunslingers) are here. Fill the rest from the bestiary on the
	Western RPG world page.
]]

export type NpcType = {
	name: string,
	level: number,
	health: number,
	rank: string, -- "mob", "elite" or "boss": bigger ranks get bigger moments (FeelTuning.impactFrameRanks)
	brain: string, -- the state table Brain runs for this type
	thinkRate: number, -- Brain updates a second while awake (5 to 10)
	gun: string?, -- a key in Tables.Guns, for NPCs that shoot
	damageScale: number?, -- their gun's damage times this (default 1)
}

local NpcTypes: { [string]: NpcType } = {
	-- Test targets, stood in front of the spawn by TrainingDummies.
	-- A billion health, so it never goes down (user, 2026-11-30).
	TrainingDummy = { name = "Training Dummy", level = 99, health = 1000000000, rank = "mob", brain = "none", thinkRate = 0 },
	-- Little enough health to watch the bar empty; it comes back after a few seconds.
	StrawBandit = { name = "Straw Bandit", level = 1, health = 500, rank = "mob", brain = "none", thinkRate = 0 },
	-- An elite, so knocking it out shows the impact frame (ordinary enemies never get one).
	BountyTarget = { name = "Bounty Target", level = 10, health = 300, rank = "elite", brain = "none", thinkRate = 0 },
	-- Armed NPCs that run, roll, jump, reload and shoot at players and at
	-- each other (Server Gunslingers, user 2026-11-30). Half pistol damage,
	-- so a few of them at once take a while to drop a player.
	Gunslinger = {
		name = "Gunslinger",
		level = 5,
		health = 120,
		rank = "mob",
		brain = "gunslinger",
		thinkRate = 8,
		gun = "Peacekeeper",
		damageScale = 0.5,
	},
	-- A monster (Server Scorpions, user 2026-12-01): keeps its distance and
	-- throws boulders, stings anyone who gets too close. About 70 pistol
	-- hits (22 each) to knock out.
	GiantScorpion = {
		name = "Giant Scorpion",
		level = 15,
		health = 1500,
		rank = "boss",
		brain = "scorpion",
		thinkRate = 8,
	},
}

return NpcTypes
