--[[
	InterestManager (server)
	Packs the NPCs near each player.

	Architecture: NPCs move.
	Flow: NpcMovement -> InterestManager -> NpcSnapshots
	Network: sends NpcSnapshots (10 to 15 times a second, packed in a buffer)

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] For each player, the awake NPCs near them, nearest first
	  [ ] Send through Net's per-frame batching, under about 900 bytes a packet
	  [ ] Leave out what a player can't see (other regions, inside instances)
]]

local InterestManager = {}

InterestManager.Needs = { "NpcMovement", "Entities" }

local services -- every other service, by name (set in init)

function InterestManager.init(registry)
	services = registry
end

function InterestManager.start()
end

return InterestManager
