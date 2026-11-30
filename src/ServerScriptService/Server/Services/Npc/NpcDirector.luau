--[[
	NpcDirector (server)
	Far NPCs are just numbers; it wakes the ones near players.

	Architecture: NPCs move.
	Flow: NpcDirector -> Perception -> Brain -> Navigation -> NpcMovement -> InterestManager
	Network: sends NpcEvents (spawns, deaths and attack warnings; never dropped)

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Keep every NPC as a plain record (type, position, state) while no player is near
	  [ ] Wake and sleep radii with a gap between them, so NPCs don't flicker on the edge
	  [ ] Spawn zones, enemy levels and respawn timers (the Enemies and spawning system)
	  [ ] Announce spawns and deaths on NpcEvents
]]

local NpcDirector = {}

NpcDirector.Needs = { "Entities", "Scheduler" }

local services -- every other service, by name (set in init)

function NpcDirector.init(registry)
	services = registry
end

function NpcDirector.start()
end

return NpcDirector
