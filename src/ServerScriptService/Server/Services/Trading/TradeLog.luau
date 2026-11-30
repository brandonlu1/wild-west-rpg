--[[
	TradeLog (server)
	Every change of owner by serial; traces dupes.

	Architecture: Trading and auctions.
	Flow: Inventory -> TradeLog

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Append an entry for each change of owner: serial, from, to, why, when
	  [ ] Look up an item's history by serial to trace dupes
]]

local TradeLog = {}

local services -- every other service, by name (set in init)

function TradeLog.init(registry)
	services = registry
end

function TradeLog.start()
end

return TradeLog
