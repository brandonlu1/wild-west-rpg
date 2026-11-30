--[[
	Scheduler (server)
	A time budget each frame; far NPCs think less.

	Architecture: Underneath everything.
	Flow: used by NPCs, groups and projectiles

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Run queued jobs each Heartbeat until the frame's budget is spent
	  [ ] Priority by distance to the nearest player
]]

local Scheduler = {}

local services -- every other service, by name (set in init)

function Scheduler.init(registry)
	services = registry
end

function Scheduler.start()
end

return Scheduler
