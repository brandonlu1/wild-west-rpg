--[[
	Navigation (server)
	Roads use stored paths; off-road requests wait in a queue.

	Architecture: NPCs move.
	Flow: Brain -> Navigation -> NpcMovement

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] A road graph with stored paths between towns, stations and camps
	  [ ] Off-road requests go through PathfindingService from a queue, a few each frame
	  [ ] Cache recent paths by start and goal
]]

local Navigation = {}

Navigation.Needs = { "Scheduler" }

local services -- every other service, by name (set in init)

function Navigation.init(registry)
	services = registry
end

function Navigation.start()
end

return Navigation
