--!strict
--[[
	Drops: what each creature drops (keyed by its Tables.NpcTypes row), the
	user's design of 2026-12-06: Realm of the Mad God's damage share decides
	who gets loot, and every eligible player rolls for themselves.

	  SHARE   the least share of a creature's health a player must have dealt
	          (since its last full heal) to get loot, by its reward tier.
	          XP and Dollars don't use it: any hit counts for those
	  PITY    bad-luck protection: each miss of a `pity` entry raises its
	          chance by this share of its own chance, until it drops

	Each entry rolls on its own, so a kill can drop several or none:
	  item    a key in Tables.Items
	  chance  0 to 1 (1: always)
	  count   { least, most } of it when it drops (default { 1, 1 })
	  pity    true: misses build bad-luck protection (boss and miniboss gear)

	Grind creatures drop the design's materials and, rarely, a Rare or Epic.
	Minibosses and bosses drop materials for sure and a few pieces of gear,
	none certain. Numbers are first drafts to tune.
]]

local Experience = require(script.Parent.Experience)

export type Entry = {
	item: string,
	chance: number,
	count: { number }?,
	pity: boolean?,
}

local Drops = {}

Drops.SHARE = {
	grind = 0.10,
	elite = 0.03,
	miniboss = 0.03,
	boss = 0.03,
} :: { [Experience.Tier]: number }

Drops.PITY = 0.1

Drops.tables = {
	-- Grind ------------------------------------------------------------------
	Coyote = {
		{ item = "CoyoteHide", chance = 0.9, count = { 1, 2 } },
		{ item = "CoyoteTooth", chance = 0.4 },
		{ item = "TrailDuster", chance = 0.005 },
	},
	Wolf = {
		{ item = "WolfPelt", chance = 0.9, count = { 1, 2 } },
		{ item = "CoyoteTooth", chance = 0.3 },
		{ item = "LuckyHorseshoe", chance = 0.003 },
	},
	Rattlesnake = {
		{ item = "VenomGland", chance = 0.85, count = { 1, 2 } },
		{ item = "BlackStetson", chance = 0.005 },
	},
	Scorpion = {
		{ item = "ScorpionChitin", chance = 0.7 },
		{ item = "VenomGland", chance = 0.2 },
	},
	Gunslinger = {
		{ item = "GunParts", chance = 0.8, count = { 1, 3 } },
		{ item = "TrailDuster", chance = 0.01 },
		{ item = "BlackStetson", chance = 0.005 },
	},

	-- Elite ------------------------------------------------------------------
	DesertTarantula = {
		{ item = "TarantulaSilk", chance = 1, count = { 2, 4 } },
		{ item = "TrailDuster", chance = 0.05 },
		{ item = "LuckyHorseshoe", chance = 0.02 },
	},

	-- Minibosses -------------------------------------------------------------
	DireWolf = {
		{ item = "WolfPelt", chance = 1, count = { 3, 5 } },
		{ item = "DireWolfPelt", chance = 0.5 },
		{ item = "DireFangCharm", chance = 0.15, pity = true },
		{ item = "WolfskinCoat", chance = 0.08, pity = true },
	},
	GiantRattlesnake = {
		{ item = "VenomGland", chance = 1, count = { 3, 5 } },
		{ item = "GiantRattlerSkin", chance = 0.5 },
		{ item = "RattlerBandHat", chance = 0.15, pity = true },
		{ item = "SnakeskinBoots", chance = 0.08, pity = true },
	},
	MotherScorpion = {
		{ item = "ScorpionChitin", chance = 1, count = { 4, 6 } },
		{ item = "BroodChitin", chance = 0.5 },
		{ item = "StingerCharm", chance = 0.15, pity = true },
		{ item = "ChitinVest", chance = 0.08, pity = true },
	},

	-- Bosses -----------------------------------------------------------------
	SnakeBoss = { -- Old Rattlebarrel
		{ item = "VenomGland", chance = 1, count = { 4, 6 } },
		{ item = "StarsteelShard", chance = 1 },
		{ item = "SnakeskinDuster", chance = 0.12, pity = true },
		{ item = "CasingCharm", chance = 0.06, pity = true },
		{ item = "RattlebarrelHat", chance = 0.01, pity = true },
	},
	Armadillo = { -- Ironsides
		{ item = "StarsteelShard", chance = 1, count = { 2, 3 } },
		{ item = "IronsidePlate", chance = 0.1, pity = true },
		{ item = "SpurBoots", chance = 0.06, pity = true },
		{ item = "ShellCharm", chance = 0.01, pity = true },
	},
	Judge = {
		{ item = "StarsteelShard", chance = 1, count = { 2, 4 } },
		{ item = "JudgesHat", chance = 0.1, pity = true },
		{ item = "GavelCharm", chance = 0.06, pity = true },
		{ item = "JudgesCoat", chance = 0.01, pity = true },
	},
} :: { [string]: { Entry } }

return Drops
