--[[
	ListingsStore (server, Roblox cloud: shared by every server)
	MemoryStore sorted map: an index of everything in escrow, searchable by item and price.

	Used by: MarketService. A plain module, not a service: the Loader doesn't start it.

	Status: shell.

	To build:
	  [ ] Sorted map keyed by item and price
	  [ ] Entries expire with the listing
]]

local ListingsStore = {}

return ListingsStore
