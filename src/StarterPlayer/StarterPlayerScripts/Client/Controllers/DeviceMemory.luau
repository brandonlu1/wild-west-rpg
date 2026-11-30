--[[
	DeviceMemory (client)
	Streaming loads only the nearby map; NPC models are reused from a pool, not created per spawn.

	Architecture: Underneath everything.

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] A pool that hands out and takes back NPC models and their animation tracks
	  [ ] Work with instance streaming: only the nearby map is loaded
	  [ ] Stay inside a memory budget on low-memory phones
]]

local DeviceMemory = {}

local controllers -- every other controller, by name (set in init)

function DeviceMemory.init(registry)
	controllers = registry
end

function DeviceMemory.start()
end

return DeviceMemory
