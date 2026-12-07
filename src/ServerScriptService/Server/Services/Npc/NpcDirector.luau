--[[
	NpcDirector (server)
	Far NPCs are just numbers; it wakes the ones near players.

	Architecture: NPCs move.
	Flow: NpcDirector -> Perception -> Brain -> Navigation -> NpcMovement -> InterestManager
	Network: sends NpcEvents (spawns, deaths and attack warnings; never dropped)

	Status: shell. Only activeCount runs.

	  NpcDirector.activeCount()   how many NPCs are awake now (ServerHealth's ActiveNpcs sample).
	                              Every NPC is awake until the wake and sleep radii exist, so
	                              today it counts every living Entities record.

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

function NpcDirector.activeCount(): number
	return services.Entities.livingCount()
end

function NpcDirector.start()
end

return NpcDirector
