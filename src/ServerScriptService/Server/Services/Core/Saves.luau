--[[
	Saves (server)
	Session-locked so rejoining can't dupe; versioned.

	Architecture: Underneath everything.
	Flow: Saves -> Player saves (Cloud.PlayerStore)

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Load on join and lock the key to this server (Cloud.PlayerStore)
	  [ ] Save on leave, on shutdown and every few minutes
	  [ ] A version number in each save, with migrations
	  [ ] Hold each player's data in memory for the other services
]]

local Saves = {}

local services -- every other service, by name (set in init)

function Saves.init(registry)
	services = registry
end

function Saves.start()
end

return Saves
