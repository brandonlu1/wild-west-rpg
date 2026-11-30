--[[
	Entities (server)
	Players, NPCs, horses and wagons share the same parts.

	Architecture: Underneath everything.
	Flow: used by every NPC and combat service

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] One record shape for anything that moves or can be hit
	  [ ] Shared parts: health, hitbox, position source, owner
	  [ ] Look up by id and by Instance
]]

local Entities = {}

local services -- every other service, by name (set in init)

function Entities.init(registry)
	services = registry
end

function Entities.start()
end

return Entities
