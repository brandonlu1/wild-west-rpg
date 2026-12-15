--!strict
--[[
	Items: one entry per kind of gear, loot or tool ("Shared tables" in the
	architecture). Each copy a player owns is a separate record with its own
	serial in the inventory (Shared.Inventory.Model); this table only holds
	what every copy has in common. The key is what saves and remotes carry,
	so never rename a key: add a new one and leave the old row (or set
	`retired = true`, which stops it dropping but keeps old copies working).

	  name       what the player sees
	  about      a few words on what it's for, where a counter or a card shows it
	  kind       Gun, Gear (clothes and charms, with stats), Cosmetic (a look
	             only, worn over gear; never stats), Material (stacks), Tool
	  slot       where it equips (Shared.Inventory.Slots); nil = can't equip.
	             Tools that go in the hands use the Tool slot
	  rarity     Common, Rare, Epic, Legendary (Ui.Tokens colours them)
	  stack      most in one bag slot; nil or 1 = every copy is its own record
	  level      level needed to equip it
	  stats      gear only: maxHealth (added to 100), armor (points; the
	             DamageChain armor step reads the character's Armor attribute)
	  space      Bag slot only: bag slots it adds while worn (Tables.Storage)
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
	about: string?,
	kind: Kind,
	slot: string?,
	rarity: Rarity,
	stack: number?,
	level: number?,
	stats: Stats?,
	space: number?,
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
	-- Not sold or dropped yet: how players get gloves isn't designed.
	WorkGloves = {
		name = "Work Gloves",
		kind = "Gear",
		slot = "Hands",
		rarity = "Common",
		stats = { armor = 1 },
		tradeable = true,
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
	SilverbellyHat = { -- sold for Eagles (Tables.EagleShop)
		name = "Silverbelly Hat",
		kind = "Cosmetic",
		slot = "Hat",
		look = "SilverbellyHat",
		rarity = "Rare",
		tradeable = false,
	},
	FrontierHat = { -- the Starter Pack's outfit (Tables.StarterPack)
		name = "Frontier Hat",
		kind = "Cosmetic",
		slot = "Hat",
		look = "FrontierHat",
		rarity = "Rare",
		tradeable = false,
	},
	FrontierBoots = {
		name = "Frontier Boots",
		kind = "Cosmetic",
		slot = "Boots",
		look = "FrontierBoots",
		rarity = "Rare",
		tradeable = false,
	},

	-- Bags: worn in the Bag slot, each adds `space` bag slots. Sold at the
	-- General Store (Tables.Vendors) and, once its recipes exist, crafted at
	-- the Leatherworking station (the user's design). Names and numbers are
	-- first drafts.
	PossiblesBag = {
		name = "Possibles Bag",
		kind = "Gear",
		slot = "Bag",
		rarity = "Common",
		space = 6,
		tradeable = true,
	},
	Haversack = {
		name = "Haversack",
		kind = "Gear",
		slot = "Bag",
		rarity = "Rare",
		level = 10,
		space = 12,
		tradeable = true,
	},
	TooledSatchel = {
		name = "Tooled Leather Satchel",
		kind = "Gear",
		slot = "Bag",
		rarity = "Epic",
		level = 20,
		space = 20,
		tradeable = true,
	},

	-- Tools: the 11 launch tools of design p5. What each does in the hand is
	-- in Tables.Tools (same keys); the shops that sell them in Tables.Vendors.
	-- Worn in the Tool slot, the hotbar's tool key takes them out; world
	-- prompts (an ore vein) take out the one they need from the bag.
	-- Saddlebags have no slot: they go on a horse, not in the hands.
	GoldPan = {
		name = "Gold Pan",
		about = "Pans a creek for gold",
		kind = "Tool",
		slot = "Tool",
		rarity = "Common",
		tradeable = true,
	},
	Shovel = {
		name = "Shovel",
		about = "Digs up caches",
		kind = "Tool",
		slot = "Tool",
		rarity = "Common",
		tradeable = true,
	},
	Lantern = {
		name = "Lantern",
		about = "Lights the dark",
		kind = "Tool",
		slot = "Tool",
		rarity = "Common",
		tradeable = true,
	},
	Pick = {
		name = "Pick",
		about = "Mines ore veins",
		kind = "Tool",
		slot = "Tool",
		rarity = "Common",
		level = 3,
		tradeable = true,
	},
	CampKit = {
		name = "Camp Kit",
		about = "Makes camp",
		kind = "Tool",
		slot = "Tool",
		rarity = "Common",
		level = 6,
		tradeable = true,
	},
	Spyglass = {
		name = "Spyglass",
		about = "Spots things far off",
		kind = "Tool",
		slot = "Tool",
		rarity = "Common",
		level = 5,
		tradeable = true,
	},
	Lockpicks = {
		name = "Lockpicks",
		about = "Opens locked chests",
		kind = "Tool",
		slot = "Tool",
		rarity = "Common",
		level = 8,
		tradeable = true,
	},
	BearTrap = {
		name = "Bear Trap",
		kind = "Tool",
		slot = "Tool",
		rarity = "Common",
		level = 10,
		tradeable = true,
	},
	FieldTonic = {
		name = "Field Tonic",
		kind = "Tool",
		slot = "Tool",
		rarity = "Common",
		stack = 10,
		tradeable = true,
	},
	Lasso = {
		name = "Lasso",
		kind = "Tool",
		slot = "Tool",
		rarity = "Common",
		level = 8,
		tradeable = true,
	},
	Saddlebags = {
		name = "Saddlebags",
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

	-- Creature drops (Tables.Drops) ----------------------------------------
	-- Materials from the design's enemy table (hides, venom glands, chitin),
	-- for crafting later. Placeholders like the rows above.
	CoyoteHide = {
		name = "Coyote Hide",
		kind = "Material",
		rarity = "Common",
		stack = 50,
		tradeable = true,
	},
	CoyoteTooth = {
		name = "Coyote Tooth",
		kind = "Material",
		rarity = "Common",
		stack = 50,
		tradeable = true,
	},
	WolfPelt = {
		name = "Wolf Pelt",
		kind = "Material",
		rarity = "Common",
		stack = 50,
		tradeable = true,
	},
	VenomGland = {
		name = "Venom Gland",
		kind = "Material",
		rarity = "Common",
		stack = 50,
		tradeable = true,
	},
	ScorpionChitin = {
		name = "Scorpion Chitin",
		kind = "Material",
		rarity = "Common",
		stack = 50,
		tradeable = true,
	},
	TarantulaSilk = {
		name = "Tarantula Silk",
		kind = "Material",
		rarity = "Common",
		stack = 50,
		tradeable = true,
	},
	GunParts = {
		name = "Gun Parts",
		kind = "Material",
		rarity = "Common",
		stack = 50,
		tradeable = true,
	},
	DireWolfPelt = {
		name = "Dire Wolf Pelt",
		kind = "Material",
		rarity = "Rare",
		stack = 10,
		tradeable = true,
	},
	GiantRattlerSkin = {
		name = "Giant Rattler Skin",
		kind = "Material",
		rarity = "Rare",
		stack = 10,
		tradeable = true,
	},
	BroodChitin = {
		name = "Brood Mother Chitin",
		kind = "Material",
		rarity = "Rare",
		stack = 10,
		tradeable = true,
	},

	-- Miniboss and boss gear: a few each, none certain (Tables.Drops). Stats
	-- grow with rarity; names and numbers are first drafts.
	WolfskinCoat = {
		name = "Wolfskin Coat",
		kind = "Gear",
		slot = "Top",
		rarity = "Epic",
		level = 15,
		stats = { maxHealth = 30, armor = 4 },
		tradeable = true,
	},
	DireFangCharm = {
		name = "Dire Fang Charm",
		kind = "Gear",
		slot = "Charm",
		rarity = "Rare",
		level = 12,
		stats = { maxHealth = 15 },
		tradeable = true,
	},
	SnakeskinBoots = {
		name = "Snakeskin Boots",
		kind = "Gear",
		slot = "Boots",
		rarity = "Epic",
		level = 15,
		stats = { maxHealth = 15, armor = 4 },
		tradeable = true,
	},
	RattlerBandHat = {
		name = "Rattler Band Hat",
		kind = "Gear",
		slot = "Hat",
		rarity = "Rare",
		level = 12,
		stats = { maxHealth = 10, armor = 2 },
		tradeable = true,
	},
	ChitinVest = {
		name = "Chitin Vest",
		kind = "Gear",
		slot = "Top",
		rarity = "Epic",
		level = 15,
		stats = { armor = 6 },
		tradeable = true,
	},
	StingerCharm = {
		name = "Stinger Charm",
		kind = "Gear",
		slot = "Charm",
		rarity = "Rare",
		level = 12,
		stats = { armor = 2 },
		tradeable = true,
	},
	SnakeskinDuster = {
		name = "Snakeskin Duster",
		kind = "Gear",
		slot = "Top",
		rarity = "Epic",
		level = 20,
		stats = { maxHealth = 40, armor = 5 },
		tradeable = true,
	},
	CasingCharm = {
		name = "Gatling Casing Charm",
		kind = "Gear",
		slot = "Charm",
		rarity = "Epic",
		level = 20,
		stats = { maxHealth = 25 },
		tradeable = true,
	},
	RattlebarrelHat = {
		name = "Rattlebarrel's Hat",
		kind = "Gear",
		slot = "Hat",
		rarity = "Legendary",
		level = 20,
		stats = { maxHealth = 40, armor = 4 },
		tradeable = true,
	},
	IronsidePlate = {
		name = "Ironside Plate Vest",
		kind = "Gear",
		slot = "Top",
		rarity = "Epic",
		level = 25,
		stats = { armor = 8 },
		tradeable = true,
	},
	SpurBoots = {
		name = "Starsteel Spur Boots",
		kind = "Gear",
		slot = "Boots",
		rarity = "Epic",
		level = 25,
		stats = { maxHealth = 20, armor = 5 },
		tradeable = true,
	},
	ShellCharm = {
		name = "Ironsides Shell Charm",
		kind = "Gear",
		slot = "Charm",
		rarity = "Legendary",
		level = 25,
		stats = { maxHealth = 30, armor = 6 },
		tradeable = true,
	},
	JudgesHat = {
		name = "Judge's Black Hat",
		kind = "Gear",
		slot = "Hat",
		rarity = "Epic",
		level = 30,
		stats = { maxHealth = 30, armor = 3 },
		tradeable = true,
	},
	GavelCharm = {
		name = "Starsteel Gavel Charm",
		kind = "Gear",
		slot = "Charm",
		rarity = "Epic",
		level = 30,
		stats = { maxHealth = 25, armor = 4 },
		tradeable = true,
	},
	JudgesCoat = {
		name = "Judge's Frock Coat",
		kind = "Gear",
		slot = "Top",
		rarity = "Legendary",
		level = 30,
		stats = { maxHealth = 60, armor = 6 },
		tradeable = true,
	},
}

return Items
