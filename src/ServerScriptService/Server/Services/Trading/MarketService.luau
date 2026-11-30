--[[
	MarketService (server)
	A listing moves the item to escrow; a buy claims it once.

	Architecture: Trading and auctions.
	Flow: TradeRules -> MarketService -> Escrow and mailbox (Cloud.EscrowStore)
	Network: answers MarketRequests (search, list, buy; limited per player per minute)

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Listing moves the item into escrow (Cloud.EscrowStore) and indexes it (Cloud.ListingsStore)
	  [ ] Buy now claims a listing exactly once, even with two servers racing
	  [ ] A mail tab returns sale gold and unsold items, even to offline sellers
	  [ ] Tell the seller's server it sold (CrossServer)
]]

local MarketService = {}

MarketService.Needs = { "Inventory", "TradeRules", "CrossServer" }

local services -- every other service, by name (set in init)

function MarketService.init(registry)
	services = registry
end

function MarketService.start()
end

return MarketService
