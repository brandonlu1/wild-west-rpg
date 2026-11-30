--[[
	TradeRules (server)
	Roblox's paid-item policy, level minimum, cooldowns.

	Architecture: Trading and auctions.
	Flow: TradeRules -> TradeService and MarketService

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] PolicyService checks before any trade or listing
	  [ ] A level minimum and cooldowns per player
	  [ ] Items bought with Robux follow Roblox's paid-item rules
]]

local TradeRules = {}

TradeRules.Needs = { "Saves" }

local services -- every other service, by name (set in init)

function TradeRules.init(registry)
	services = registry
end

function TradeRules.start()
end

return TradeRules
