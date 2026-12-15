--!strict
--[[
	Vendors: what each town counter sells and buys, in Dollars (design p8:
	the General Store, Gunsmith, Tailor and Hatter, Stables and Assay Office
	on Dustwater's main street; p5 adds the Doctor, Stage office, Trapper,
	Saddler and the outlaw fence camp for its tools). The key is the vendor's id, which saves,
	remotes and the Shop screen's `shop` arg carry, so never rename one.
	Shared.Economy.Vendor holds the rules; Services/Economy/Vendors runs them.

	  called  how a keeper names it in a line ("the assay office does")
	  screen  the surface in Shared.Screens that shows this counter
	  keeper  who stands at it (Shop counters, which are a talk with them):
	            speaker, role  the name plate, as a talk's
	          their townsperson's spot in Tables.TownsfolkSpots names this
	          vendor, which gives them the Shop prompt
	  sells   items for sale, in screen order:
	            item   a key in Tables.Items
	            price  dollars for one
	            level  a level to buy it at, for a shop's own gate (the item's
	                   level and its slot's still apply, whichever is highest)
	            pitch  the keeper's line when you look at it (Shop counters)
	  crafts  what the keeper makes to order from the player's materials (the
	          MAKE tab of a Shop counter; user, 2026-12-14), in screen order:
	            item   a key in Tables.Items, made one at a time, at once
	            needs  the materials it takes: { item, count }, in order
	            fee    dollars for the work: at least what any counter pays
	                   back for the item, so crafting never makes money from
	                   nothing (Economy_Test checks it)
	            level  a level to make it at (the item's and its slot's apply too)
	            pitch  the keeper's line when you look at it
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

export type Row = { item: string, price: number, level: number?, pitch: string? }
export type HorseRow = { coat: string, price: number, level: number? }
export type Need = { item: string, count: number }
export type Recipe = { item: string, needs: { Need }, fee: number, level: number?, pitch: string? }
export type Keeper = { speaker: string, role: string }
export type Vendor = {
	called: string,
	screen: string,
	keeper: Keeper?,
	sells: { Row }?,
	crafts: { Recipe }?,
	horses: { HorseRow }?,
	buys: { [string]: number }?,
}

local Vendors: { [string]: Vendor } = {
	-- Supplies, tools and bags (p5: "every path through the game opens at the
	-- general store"); buys back tools and gear at about a quarter.
	GeneralStore = {
		called = "the general store",
		screen = "Shop",
		keeper = { speaker = "Amos Pruitt", role = "DUSTWATER GENERAL STORE" },
		sells = {
			{ item = "GoldPan", price = 40, pitch = "A good pan pays for itself. Every creek round here has colour in it." },
			{ item = "Shovel", price = 60, pitch = "Good for digging up what others buried. Mind whose land it is." },
			{ item = "Lantern", price = 80, pitch = "Lights the mines and the dark trails. Burns all night on one fill." },
			{ item = "Pick", price = 120, pitch = "Steel head, hickory handle. It'll bite any vein in the hills." },
			{ item = "CampKit", price = 300, pitch = "Bedroll, kettle and a fire kit. Make camp anywhere out there." },
			{ item = "PossiblesBag", price = 250, pitch = "Six more slots on your hip. Every drifter starts with one." },
			{ item = "Haversack", price = 900, pitch = "Twelve more slots of room on your back. Sturdy canvas, brass buckles." },
			{ item = "TooledSatchel", price = 2400, pitch = "Twenty slots in tooled leather. Finest bag this side of the river." },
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
		called = "the gunsmith",
		screen = "Gunsmith",
		sells = {
			{ item = "Peacekeeper", price = 150 },
			{ item = "TrailbossRepeater", price = 1200 },
			{ item = "MessengerGun", price = 1400 },
		},
	},

	-- Plain clothes with stats for Dollars; looks for Eagles come later.
	Tailor = {
		called = "the tailor",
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
		called = "the stables",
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
		called = "the doctor",
		screen = "Shop",
		keeper = { speaker = "Doc Whitcombe", role = "DUSTWATER DOCTOR" },
		sells = { { item = "FieldTonic", price = 20 } },
		buys = { FieldTonic = 5 },
	},
	StageOffice = {
		called = "the stage office",
		screen = "Shop",
		keeper = { speaker = "Ida Marsh", role = "STAGE OFFICE" },
		sells = { { item = "Spyglass", price = 150 } },
		buys = { Spyglass = 37 },
	},
	Trapper = {
		called = "the trapper",
		screen = "Shop",
		keeper = { speaker = "Jeb Calloway", role = "TRAPPER" },
		sells = { { item = "BearTrap", price = 200 } },
		buys = { BearTrap = 50 },
	},
	Saddler = {
		called = "the saddler",
		screen = "Shop",
		keeper = { speaker = "Hank Dorsey", role = "DUSTWATER SADDLERY" },
		sells = { { item = "Saddlebags", price = 350 } },
		-- Hides from the trail into hats and bags: the cheap way to a bigger bag.
		crafts = {
			{
				item = "DrifterHat",
				needs = { { item = "CoyoteHide", count = 2 } },
				fee = 15,
				pitch = "Two coyote hides and I'll have you a hat by sundown. Well, by now.",
			},
			{
				item = "PossiblesBag",
				needs = { { item = "CoyoteHide", count = 3 }, { item = "TarantulaSilk", count = 1 } },
				fee = 60,
				pitch = "Coyote leather, spider-silk stitching. Six more slots on your hip.",
			},
			{
				item = "Haversack",
				needs = { { item = "WolfPelt", count = 4 }, { item = "TarantulaSilk", count = 2 } },
				fee = 225,
				pitch = "Wolf pelt wears forever. Twelve slots, and it'll outlast you.",
			},
			{
				item = "TooledSatchel",
				needs = {
					{ item = "DireWolfPelt", count = 3 },
					{ item = "GiantRattlerSkin", count = 2 },
					{ item = "GoldOre", count = 1 },
				},
				fee = 600,
				level = 20,
				pitch = "Dire wolf and rattler, tooled by hand, gold on the clasp. My finest work.",
			},
		},
		buys = { Saddlebags = 87 },
	},
	-- The outlaw fence camp, out of town.
	FenceCamp = {
		called = "the fence camp",
		screen = "Shop",
		keeper = { speaker = "Silas Crow", role = "FENCE CAMP" },
		sells = { { item = "Lockpicks", price = 60 } },
		buys = { Lockpicks = 15 },
	},

	-- Ore by weight at the window (p8); mining pays steadily (p4).
	Assay = {
		called = "the assay office",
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
