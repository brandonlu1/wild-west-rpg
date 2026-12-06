--!strict
--[[
	NpcTypes: stats once per type ("Shared tables" in the architecture).
	Each live NPC keeps only its own state (health, position, target) and points
	at its type here, so a hundred bandits share one copy of these numbers.

	XP for a kill comes from level and reward tier: the tier's kills' worth
	(Tables/Experience) at 10 + 3 x level (design p4). Tier "none" is a
	practice target: its kills pay nothing (Server Entities.onKilled).

	Status: the test targets (Server TrainingDummies) and the Gunslinger
	(Server Gunslingers) are here. Fill the rest from the bestiary on the
	Western RPG world page.
]]

local Experience = require(script.Parent.Experience)

export type NpcType = {
	name: string,
	level: number,
	health: number,
	rank: string, -- "mob", "elite" or "boss": bigger ranks get bigger moments (FeelTuning.impactFrameRanks)
	reward: "none" | Experience.Tier, -- what a kill pays (Tables/Experience.creatures); separate from rank, which is feel
	brain: string, -- the state table Brain runs for this type
	thinkRate: number, -- Brain updates a second while awake (5 to 10)
	gun: string?, -- a key in Tables.Guns, for NPCs that shoot
	damageScale: number?, -- their gun's damage times this (default 1)
}

local NpcTypes: { [string]: NpcType } = {
	-- Test targets, stood in front of the spawn by TrainingDummies.
	-- A billion health, so it never goes down (user, 2026-11-30).
	TrainingDummy = { name = "Training Dummy", level = 99, health = 1000000000, rank = "mob", reward = "none", brain = "none", thinkRate = 0 },
	-- Little enough health to watch the bar empty; it comes back after a few seconds.
	StrawBandit = { name = "Straw Bandit", level = 1, health = 500, rank = "mob", reward = "none", brain = "none", thinkRate = 0 },
	-- An elite, so knocking it out shows the impact frame (ordinary enemies never get one).
	BountyTarget = { name = "Bounty Target", level = 10, health = 300, rank = "elite", reward = "none", brain = "none", thinkRate = 0 },
	-- Armed NPCs that run, roll, jump, reload and shoot at players and at
	-- each other (Server Gunslingers, user 2026-11-30). Half pistol damage,
	-- so a few of them at once take a while to drop a player.
	Gunslinger = {
		name = "Gunslinger",
		level = 5,
		health = 120,
		rank = "mob",
		reward = "grind",
		brain = "gunslinger",
		thinkRate = 8,
		gun = "Peacekeeper",
		damageScale = 0.5,
	},
	-- Scorpions (Server Scorpions, user 2026-12-01: "a smaller scorpion and
	-- a mother scorpion, only the mother throws boulders"). Shapes, sizes and
	-- moves per kind are Shared.Monsters.Scorpion VARIANTS.
	-- The mother keeps her distance and throws boulders, and stings anyone
	-- who gets too close. About 110 pistol hits (22 each) to knock out.
	MotherScorpion = {
		name = "Mother Scorpion",
		level = 18,
		health = 2400,
		rank = "boss",
		reward = "miniboss",
		brain = "scorpion",
		thinkRate = 8,
	},
	-- Coyotes and wolves (Server Canines, user 2026-12-01). Kinds are
	-- Shared.Monsters.Canine VARIANTS.
	Coyote = { name = "Coyote", level = 4, health = 90, rank = "mob", reward = "grind", brain = "canine", thinkRate = 8 },
	Wolf = { name = "Wolf", level = 10, health = 320, rank = "mob", reward = "grind", brain = "canine", thinkRate = 8 },
	DireWolf = { name = "Dire Wolf", level = 22, health = 3200, rank = "boss", reward = "miniboss", brain = "canine", thinkRate = 8 },
	-- Rattlesnakes (Server Snakes, user 2026-12-01): bite up close, lunge
	-- from further out. Kinds are Shared.Monsters.Snake VARIANTS.
	Rattlesnake = {
		name = "Rattlesnake",
		level = 8,
		health = 220,
		rank = "mob",
		reward = "grind",
		brain = "snake",
		thinkRate = 8,
	},
	GiantRattlesnake = {
		name = "Giant Rattlesnake",
		level = 20,
		health = 2800,
		rank = "boss",
		reward = "miniboss",
		brain = "snake",
		thinkRate = 8,
	},
	-- The first boss fight (Server SnakeBoss, user 2026-12-02): a gunslinger
	-- rattlesnake with a gatling tail. Moves are Shared.Monsters.SnakeBoss.
	-- Health for a group of three (user, 2026-12-03: "made ideally for a
	-- group of 3 to complete with mild difficulty"); fewer or more players
	-- scale it (Shared.Monsters.SnakeBoss GROUP: alone, 0.6 of it).
	SnakeBoss = {
		name = "Old Rattlebarrel",
		level = 25,
		health = 7000,
		rank = "boss",
		reward = "boss",
		brain = "snakeboss",
		thinkRate = 8,
	},
	-- The second boss fight (Server Judge, user 2026-12-02): a giant R6
	-- gunslinger with a rifle and a ledger, then a fiddle in a hall. This is
	-- the first half's health (the water hole); Shared.Monsters.Judge
	-- HEALTH_TWO is the hall's. Moves are Shared.Monsters.Judge.
	-- The third boss fight (Server Armadillo, user 2026-12-04): Ironsides, a
	-- giant starsteel armadillo with a cannon. Health for a group of three,
	-- scaled by Shared.Monsters.Armadillo GROUP; its shell turns most shots.
	Armadillo = {
		name = "Ironsides",
		level = 30,
		health = 9000,
		rank = "boss",
		reward = "boss",
		brain = "armadillo",
		thinkRate = 8,
	},
	Judge = {
		name = "The Judge",
		level = 40,
		health = 3600,
		rank = "boss",
		reward = "boss",
		brain = "judge",
		thinkRate = 8,
	},
	-- Her brood: small and quick, they run at you and sting. Seven hits.
	-- The Desert Tarantula (Server Tarantulas, user 2026-12-03): hides in a
	-- burrow, bursts out at players and clings on. Kinds are
	-- Shared.Monsters.Tarantula VARIANTS. About 40 pistol hits (22 each).
	DesertTarantula = {
		name = "Desert Tarantula",
		level = 14,
		health = 900,
		rank = "elite",
		reward = "elite",
		brain = "tarantula",
		thinkRate = 8,
	},
	Scorpion = {
		name = "Scorpion",
		level = 6,
		health = 150,
		rank = "mob",
		reward = "grind",
		brain = "scorpion",
		thinkRate = 8,
	},
}

return NpcTypes
