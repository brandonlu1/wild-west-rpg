--!strict
--[[
	EagleShop: everything sold for Eagles (design p6), in the order the Store
	tab lists it. The service is Server/Services/Economy/EagleShop; the rules
	(listing, Robux equivalents, odds) are Shared/Economy/EagleGoods.

	  key       what saves, analytics and requests carry: never rename one
	  eagles    the price
	  kind      boost, gift, cosmetic, roll, direct, engraving, edition, convenience
	  look      a cosmetic's kind: gun, horse or outfit (p6's price bands are in EagleGoods)
	  item      a cosmetic on sale: the untradeable Cosmetic in Tables.Items it delivers,
	            which must have a look (Tables.Looks) so the buyer sees what they paid for
	  onSale    false until the system behind it exists; `waitsFor` names that system.
	            The service refuses to start if an on-sale row has no effect or a row
	            not on sale has one
	  random    a paid random item: `odds` lists every outcome's chance in whole
	            percent (they add to 100), shown before anyone pays. Roll odds live
	            here until the roll service takes them; there must be one source

	Left out on purpose: the Respec Token (the user, 2026-12-06: respecs are
	sold for Robux, the first one free; Tables.Purchases.products.Respec).
]]

export type Odds = { { outcome: string, percent: number } }
export type Item = {
	key: string,
	name: string,
	eagles: number,
	kind: string,
	look: string?,
	item: string?,
	onSale: boolean,
	waitsFor: string?,
	random: boolean?,
	odds: Odds?,
}

local BRAND_ODDS: Odds = { -- p6
	{ outcome = "Common", percent = 55 },
	{ outcome = "Rare", percent = 33 },
	{ outcome = "Epic", percent = 10 },
	{ outcome = "Legendary", percent = 2 },
}

local items: { Item } = {
	-- Boosts and gifts
	{ key = "XpTonic", name = "XP Tonic", eagles = 50, kind = "boost", onSale = true },
	{ key = "RoundOnTheHouse", name = "Round on the House", eagles = 100, kind = "gift", onSale = true },

	-- Cosmetics: outfits are worn items (Tables.Items); the rest wait for their meshes or systems
	{ key = "SilverbellyHat", name = "Silverbelly Hat", eagles = 250, kind = "cosmetic", look = "outfit", item = "SilverbellyHat", onSale = true },
	{ key = "DrifterDuster", name = "Drifter's Duster", eagles = 450, kind = "cosmetic", look = "outfit", onSale = false, waitsFor = "a coat mesh" },
	{ key = "BluedFinish", name = "Blued steel finish", eagles = 150, kind = "cosmetic", look = "gun", onSale = false, waitsFor = "gun finishes" },
	{ key = "BlackSaddle", name = "Black saddle", eagles = 200, kind = "cosmetic", look = "horse", onSale = false, waitsFor = "saddles at the Stables" },

	-- Brands
	{ key = "BrandRoll", name = "Brand Roll", eagles = 100, kind = "roll", random = true, odds = BRAND_ODDS, onSale = false, waitsFor = "Brand rolls" },
	{ key = "BrandRoll10", name = "Brand Roll x10", eagles = 1000, kind = "roll", random = true, odds = BRAND_ODDS, onSale = false, waitsFor = "Brand rolls" },
	{ key = "BrandSeal", name = "Brand Seal", eagles = 1300, kind = "direct", onSale = false, waitsFor = "Brand rolls" },

	-- Guns
	{ key = "OwnersEngraving", name = "Owner's Engraving", eagles = 150, kind = "engraving", onSale = false, waitsFor = "gun engraving" },
	{ key = "SilverPeacekeeper", name = "Silver Peacekeeper", eagles = 400, kind = "edition", onSale = false, waitsFor = "the Gunsmith's Case" },
	{ key = "NickelExpressSix", name = "Nickel Express Six", eagles = 450, kind = "edition", onSale = false, waitsFor = "the Gunsmith's Case" },
	{ key = "RosewoodMessenger", name = "Rosewood Messenger Gun", eagles = 500, kind = "edition", onSale = false, waitsFor = "the Gunsmith's Case" },
	{ key = "EngravedTrailboss", name = "Engraved Trailboss", eagles = 700, kind = "edition", onSale = false, waitsFor = "the Gunsmith's Case" },
	{ key = "GildedLongStand", name = "Gilded Long Stand", eagles = 900, kind = "edition", onSale = false, waitsFor = "the Gunsmith's Case" },

	-- Convenience
	{ key = "JobBoardRefresh", name = "Job Board Refresh", eagles = 25, kind = "convenience", onSale = false, waitsFor = "daily jobs" },
}

for _, item in items do
	table.freeze(item)
end
table.freeze(BRAND_ODDS)
for _, chance in BRAND_ODDS do
	table.freeze(chance)
end

return table.freeze(items)
