--[[
	NpcRenderer (client)
	Pooled models and animations, drawn about 100 ms behind to smooth the gaps; far NPCs hidden.

	Architecture: NPCs move.
	Network: listens to NpcEvents and NpcSnapshots

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Keep a short buffer of snapshots and draw about 100 ms behind
	  [ ] Models and animation tracks come from DeviceMemory's pool
	  [ ] Hide far NPCs
]]

local NpcRenderer = {}

NpcRenderer.Needs = { "DeviceMemory" }

local controllers -- every other controller, by name (set in init)

function NpcRenderer.init(registry)
	controllers = registry
end

function NpcRenderer.start()
end

return NpcRenderer
