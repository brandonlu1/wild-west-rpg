--[[
	Inventory (server)
	Every item has its own serial number, so copies stand out.

	Architecture: Trading and auctions.
	Flow: TradeService -> Inventory -> TradeLog

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Give every item a serial when it is created
	  [ ] Equip and unequip; the loadout rules from the Tools and weapons page
	  [ ] Every change of owner goes to TradeLog
]]

local Inventory = {}

Inventory.Needs = { "Saves", "TradeLog" }

local services -- every other service, by name (set in init)

function Inventory.init(registry)
	services = registry
end

function Inventory.start()
end

return Inventory
