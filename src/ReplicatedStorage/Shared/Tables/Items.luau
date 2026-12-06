--!strict
--[[
	Items: one entry per kind of gear, loot or tool ("Shared tables" in the
	architecture). Each copy a player owns is a separate record with its own
	serial in the inventory (Shared.Inventory.Model); this table only holds
	what every copy has in common. The key is what saves and remotes carry,
	so never rename a key: add a new one and leave the old row (or set
	`retired = true`, which stops it dropping but keeps old copies working).

	  name       what the player sees
	  kind       Gun, Gear (clothes and charms, with stats), Cosmetic (a look
	             only, worn over gear; never stats), Material (stacks), Tool
	  slot       where it equips (Shared.Inventory.Slots); nil = can't equip
	  rarity     Common, Rare, Epic, Legendary (Ui.Tokens colours them)
	  stack      most in one bag slot; nil or 1 = every copy is its own record
	  level      level needed to equip it
	  stats      gear only: maxHealth (added to 100), armor (points; the
	             DamageChain armor step reads the character's Armor attribute)
	  gun        a key in Tables.Guns when kind is "Gun"
	  look       a key in Tables.Looks: what it looks like worn (Gear and
	             Cosmetic); nil = nothing shows on the body yet
	  tradeable  TradeRules still checks Roblox's paid-item policy
	  starter    given to every new player once, in this amount, equipped if
	             it has a slot that is free

	The rows below are placeholders to build and test the system with
	(2026-12-01). The real list comes from the Gear, loot and inventory
	design; their names and numbers are mine.
]]

export type Kind = "Gun" | "Gear" | "Cosmetic" | "Material" | "Tool"
export type Rarity = "Common" | "Rare" | "Epic" | "Legendary"

export type Stats = {
	maxHealth: number?,
	armor: number?,
}

export type Item = {
	name: string,
	kind: Kind,
	slot: string?,
	rarity: Rarity,
	stack: number?,
	level: number?,
	stats: Stats?,
	gun: string?,
	look: string?,
	tradeable: boolean,
	starter: number?,
	retired: boolean?,
}

local Items: { [string]: Item } = {
	-- Guns ------------------------------------------------------------------
	Peacekeeper = {
		name = "Peacekeeper",
		kind = "Gun",
		slot = "Sidearm",
		rarity = "Common",
		gun = "Peacekeeper",
		tradeable = false,
		starter = 1,
	},
	-- Long guns: sold at the Gunsmith (Tables.Vendors); the slot opens at level 15.
	TrailbossRepeater = {
		name = "Trailboss Repeater",
		kind = "Gun",
		slot = "LongGun",
		rarity = "Common",
		gun = "TrailbossRepeater",
		tradeable = true,
	},
	MessengerGun = {
		name = "Messenger Gun",
		kind = "Gun",
		slot = "LongGun",
		rarity = "Common",
		gun = "MessengerGun",
		tradeable = true,
	},

	-- Gear ------------------------------------------------------------------
	DrifterHat = {
		name = "Drifter's Hat",
		kind = "Gear",
		slot = "Hat",
		look = "DrifterHat",
		rarity = "Common",
		stats = { maxHealth = 5 },
		tradeable = true,
		starter = 1,
	},
	WorkShirt = {
		name = "Work Shirt",
		kind = "Gear",
		slot = "Top",
		rarity = "Common",
		stats = { maxHealth = 10 },
		tradeable = true,
		starter = 1,
	},
	DenimTrousers = {
		name = "Denim Trousers",
		kind = "Gear",
		slot = "Pants",
		rarity = "Common",
		stats = { armor = 2 },
		tradeable = true,
		starter = 1,
	},
	RidingBoots = {
		name = "Riding Boots",
		kind = "Gear",
		slot = "Boots",
		look = "RidingBoots",
		rarity = "Common",
		stats = { armor = 1 },
		tradeable = true,
		starter = 1,
	},
	TrailDuster = {
		name = "Trail Duster",
		kind = "Gear",
		slot = "Top",
		rarity = "Rare",
		level = 5,
		stats = { maxHealth = 20, armor = 3 },
		tradeable = true,
	},
	LuckyHorseshoe = {
		name = "Lucky Horseshoe",
		kind = "Gear",
		slot = "Charm",
		rarity = "Epic",
		level = 10,
		stats = { maxHealth = 15 },
		tradeable = true,
	},

	-- Cosmetics: looks only, worn over the gear in the same slot ------------
	BlackStetson = {
		name = "Black Stetson",
		kind = "Cosmetic",
		slot = "Hat",
		look = "BlackStetson",
		rarity = "Rare",
		tradeable = false,
	},

	-- Tools (design p5), sold at the General Store (Tables.Vendors). They sit
	-- in the bag until the Tools feature gives each its use.
	GoldPan = {
		name = "Gold Pan",
		kind = "Tool",
		rarity = "Common",
		tradeable = true,
	},
	Shovel = {
		name = "Shovel",
		kind = "Tool",
		rarity = "Common",
		tradeable = true,
	},
	Lantern = {
		name = "Lantern",
		kind = "Tool",
		rarity = "Common",
		tradeable = true,
	},
	Pick = {
		name = "Pick",
		kind = "Tool",
		rarity = "Common",
		tradeable = true,
	},
	CampKit = {
		name = "Camp Kit",
		kind = "Tool",
		rarity = "Common",
		tradeable = true,
	},

	-- Materials: stack in the bag -------------------------------------------
	-- Mined in Hollow Mesa's cave (Services/World/Mining): copper near the
	-- mouth, silver deeper, gold deepest.
	CopperOre = {
		name = "Copper Ore",
		kind = "Material",
		rarity = "Common",
		stack = 50,
		tradeable = true,
	},
	GoldOre = {
		name = "Gold Ore",
		kind = "Material",
		rarity = "Rare",
		stack = 25,
		tradeable = true,
	},
	SilverOre = {
		name = "Silver Ore",
		kind = "Material",
		rarity = "Common",
		stack = 50,
		tradeable = true,
	},
	StarsteelShard = {
		name = "Starsteel Shard",
		kind = "Material",
		rarity = "Legendary",
		stack = 10,
		tradeable = true,
	},
}

return Items
