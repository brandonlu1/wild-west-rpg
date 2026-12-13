--!strict
--[[
	Vendors: what each town counter sells and buys, in Dollars (design p8:
	the General Store, Gunsmith, Tailor and Hatter, Stables and Assay Office
	on Dustwater's main street; p5 adds the Doctor, Stage office, Trapper,
	Saddler and the outlaw fence camp for its tools). The key is the vendor's id, which saves,
	remotes and the Shop screen's `shop` arg carry, so never rename one.
	Shared.Economy.Vendor holds the rules; Services/Economy/Vendors runs them.

	  screen  the surface in Shared.Screens that shows this counter
	  sells   items for sale, in screen order:
	            item   a key in Tables.Items
	            price  dollars for one
	            level  a level to buy it at, for a shop's own gate (the item's
	                   level and its slot's still apply, whichever is highest)
	  horses  horses for sale (the Stables): coat (a key of Shared.Mounts.Horse.COATS),
	          price, level
	  buys    item key -> dollars paid for one. Always below what any counter
	          sells it for, so nothing can be bought and sold back at a profit
	          (Economy_Test checks it)

	Stock never runs out (the design has no restocks). Eagle goods (the
	Gunsmith's Case, outfits and horse cosmetics, design p6) come with the
	Eagles feature. First-guess prices to tune in playtests:
	tools cost a few minutes of play, a horse about a quarter of an hour,
	a level-15 long gun about twenty minutes at that level.
]]

export type Row = { item: string, price: number, level: number? }
export type HorseRow = { coat: string, price: number, level: number? }
export type Vendor = {
	screen: string,
	sells: { Row }?,
	horses: { HorseRow }?,
	buys: { [string]: number }?,
}

local Vendors: { [string]: Vendor } = {
	-- Supplies, tools and bags (p5: "every path through the game opens at the
	-- general store"); buys back tools and gear at about a quarter.
	GeneralStore = {
		screen = "Shop",
		sells = {
			{ item = "GoldPan", price = 40 },
			{ item = "Shovel", price = 60 },
			{ item = "Lantern", price = 80 },
			{ item = "Pick", price = 120, level = 3 },
			{ item = "CampKit", price = 300, level = 6 },
			{ item = "PossiblesBag", price = 250 },
			{ item = "Haversack", price = 900 },
			{ item = "TooledSatchel", price = 2400 },
		},
		buys = {
			GoldPan = 10,
			Shovel = 15,
			Lantern = 20,
			Pick = 30,
			CampKit = 75,
			PossiblesBag = 60,
			Haversack = 225,
			TooledSatchel = 600,
			DrifterHat = 15,
			WorkShirt = 20,
			DenimTrousers = 20,
			RidingBoots = 17,
			TrailDuster = 110,
			LuckyHorseshoe = 150,
		},
	},

	-- Guns; the long guns wait for their slot's level (Inventory.Slots).
	Gunsmith = {
		screen = "Gunsmith",
		sells = {
			{ item = "Peacekeeper", price = 150 },
			{ item = "TrailbossRepeater", price = 1200 },
			{ item = "MessengerGun", price = 1400 },
		},
	},

	-- Plain clothes with stats for Dollars; looks for Eagles come later.
	Tailor = {
		screen = "Tailor",
		sells = {
			{ item = "DrifterHat", price = 60 },
			{ item = "WorkShirt", price = 80 },
			{ item = "DenimTrousers", price = 80 },
			{ item = "RidingBoots", price = 70 },
			{ item = "TrailDuster", price = 450 },
		},
	},

	Stables = {
		screen = "Stables",
		horses = {
			{ coat = "Bay", price = 400 },
			{ coat = "Chestnut", price = 400 },
			{ coat = "Grey", price = 500 },
			{ coat = "Black", price = 650 },
			{ coat = "Buckskin", price = 650 },
			{ coat = "Palomino", price = 800 },
		},
	},

	-- The tools design p5 sells away from the General Store, each at its own
	-- counter (the Shop screen), bought back at about a quarter.
	Doctor = {
		screen = "Shop",
		sells = { { item = "FieldTonic", price = 20 } },
		buys = { FieldTonic = 5 },
	},
	StageOffice = {
		screen = "Shop",
		sells = { { item = "Spyglass", price = 150, level = 5 } },
		buys = { Spyglass = 37 },
	},
	Trapper = {
		screen = "Shop",
		sells = { { item = "BearTrap", price = 200, level = 10 } },
		buys = { BearTrap = 50 },
	},
	Saddler = {
		screen = "Shop",
		sells = { { item = "Saddlebags", price = 350 } },
		buys = { Saddlebags = 87 },
	},
	-- The outlaw fence camp, out of town.
	FenceCamp = {
		screen = "Shop",
		sells = { { item = "Lockpicks", price = 60, level = 8 } },
		buys = { Lockpicks = 15 },
	},

	-- Ore by weight at the window (p8); mining pays steadily (p4).
	Assay = {
		screen = "Assay",
		buys = {
			CopperOre = 2,
			SilverOre = 6,
			GoldOre = 15,
			StarsteelShard = 80,
		},
	},
}

return Vendors
