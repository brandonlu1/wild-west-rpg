--!strict
--[[
	BrandRolls: the numbers of Brand rolls (design p6) and the switch that
	opens them. The rules are Shared/Brands/Rolls; the service is
	Server/Services/Progression/BrandRolls; the prices are the BrandRoll,
	BrandRoll10 and BrandSeal rows of Tables.EagleShop.
]]

-- The chance of each rarity in whole percent. The shop rows show these too.
local odds = {
	table.freeze({ outcome = "Common", percent = 55 }),
	table.freeze({ outcome = "Rare", percent = 33 }),
	table.freeze({ outcome = "Epic", percent = 10 }),
	table.freeze({ outcome = "Legendary", percent = 2 }),
}

return table.freeze({
	-- The one switch for selling and taking rolls and the Brand Seal. Keep it
	-- false until every Brand in the pool is playable, or a roll can give one
	-- that does nothing (BrandRolls_Test refuses otherwise).
	open = false,
	odds = table.freeze(odds),
	-- Pity: this roll since the last Legendary is a Legendary at the latest...
	legendaryBy = 50,
	-- ...and every this-many-th roll is Epic or better.
	epicEvery = 10,
	-- A roll of a Brand already owned gives it this much mastery instead
	-- (about level 1 to 4). A roll with nothing left to give isn't charged.
	repeatMasteryXp = 500,
	-- A starsteel reroll is one roll paid from the bag.
	rerollItem = "StarsteelShard",
	rerollCost = 5,
})
