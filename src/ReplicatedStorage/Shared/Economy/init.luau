--!strict
--[[
	Economy (shared): the rules of Dollars, used by the server's Wallet and
	Vendors services (which own the real data) and by the tests. The numbers
	are in Tables.Money and Tables.Vendors.

	  Purse    a player's saved Dollars and every change to them
	  Income   what play pays (creature kills)
	  Vendor   buying and selling at the town counters, and their screens' data
]]

return {
	Purse = require(script.Purse),
	Income = require(script.Income),
	Vendor = require(script.Vendor),
}
