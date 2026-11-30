--[[
	AuctionHouse (client)
	Search, list and buy now; a mail tab collects sale gold and unsold items.

	Architecture: Trading and auctions.
	Network: invokes MarketRequests

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Search by item and price
	  [ ] List an item and buy now
	  [ ] A mail tab that collects sale gold and unsold items
]]

local AuctionHouse = {}

local controllers -- every other controller, by name (set in init)

function AuctionHouse.init(registry)
	controllers = registry
end

function AuctionHouse.start()
end

return AuctionHouse
