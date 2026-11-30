--[[
	Brain (server)
	Thinks 5 to 10 times a second; states come from each monster type's table.

	Architecture: NPCs move.
	Flow: Perception -> Brain -> Navigation

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Run the state table named by NpcTypes[type].brain
	  [ ] Think 5 to 10 times a second near players; far NPCs think less (Scheduler)
	  [ ] Actions: move (Navigation), shoot (WeaponService fires NPC guns), take cover, flee
	  [ ] Attack warnings go out on NpcEvents so players can react
]]

local Brain = {}

Brain.Needs = { "Perception", "Navigation", "WeaponService", "Scheduler" }

local services -- every other service, by name (set in init)

function Brain.init(registry)
	services = registry
end

function Brain.start()
end

return Brain
