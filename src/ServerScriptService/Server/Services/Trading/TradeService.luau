--[[
	TradeService (server)
	Same server only; checks both sides and swaps in one step.

	Architecture: Trading and auctions.
	Flow: TradeService -> Inventory -> TradeLog; TradeRules checks first
	Network: receives and sends TradeRequests (offer, accept, confirm, cancel)

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Offer, accept, confirm and cancel; recheck everything on every step
	  [ ] Any change resets both accepts; a final review before confirm
	  [ ] Swap both sides in one step so a crash can't leave half a trade
]]

local TradeService = {}

TradeService.Needs = { "Inventory", "TradeRules", "TradeLog" }

local services -- every other service, by name (set in init)

function TradeService.init(registry)
	services = registry
end

function TradeService.start()
end

return TradeService
