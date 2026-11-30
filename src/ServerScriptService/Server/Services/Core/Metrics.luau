--[[
	Metrics (server)
	Frame time, active NPCs, bytes sent per player.

	Architecture: Underneath everything.
	Flow: reads Scheduler and Net

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Sample frame time and active NPCs
	  [ ] Bytes sent per player, counted by Net
	  [ ] Feed the Analytics and live ops system
]]

local Metrics = {}

Metrics.Needs = { "Scheduler" }

local services -- every other service, by name (set in init)

function Metrics.init(registry)
	services = registry
end

function Metrics.start()
end

return Metrics
