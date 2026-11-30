--[[
	EscrowStore (server, Roblox cloud: shared by every server)
	DataStore: listed items, sale gold and returns wait here, even if the player is offline.

	Used by: MarketService. A plain module, not a service: the Loader doesn't start it.

	Status: shell.

	To build:
	  [ ] One escrow record per listing
	  [ ] A mailbox per player for sale gold and unsold items
]]

local EscrowStore = {}

return EscrowStore
