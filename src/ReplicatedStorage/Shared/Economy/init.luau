--!strict
--[[
	Economy (shared): the rules of Dollars and Eagles, used by the server's
	Wallet, Vendors, Eagles and EagleShop services (which own the real data)
	and by the tests. The numbers are in Tables.Money, Tables.Vendors,
	Tables.Eagles and Tables.EagleShop.

	  Purse        a player's saved Dollars and every change to them
	  Income       what play pays in Dollars (creature kills)
	  Vendor       buying and selling at the town counters, and their screens' data
	  Receipts     granting Robux purchases exactly once (Services/Economy/Purchases)
	  EagleBalance a player's earned and bought Eagles and every change to them
	  EagleIncome  what play pays in Eagles (level-ups, story milestones, other sources)
	  EagleGoods   the Eagle shop's listing and odds
	  Odds         chances as shown to players, rounded the way Roblox allows
	  Flows        the reasons money changes, as Roblox's Economy dashboard names them
]]

return {
	Purse = require(script.Purse),
	Income = require(script.Income),
	Vendor = require(script.Vendor),
	Receipts = require(script.Receipts),
	EagleBalance = require(script.EagleBalance),
	EagleIncome = require(script.EagleIncome),
	EagleGoods = require(script.EagleGoods),
	Odds = require(script.Odds),
	Flows = require(script.Flows),
}
