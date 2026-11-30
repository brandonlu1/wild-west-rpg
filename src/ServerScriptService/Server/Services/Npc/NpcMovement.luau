--[[
	NpcMovement (server)
	Moves NPCs every frame; keeps 0.3 s of history, relative to trains and horses.

	Architecture: NPCs move.
	Flow: Navigation -> NpcMovement -> InterestManager

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Move awake NPCs along their paths every frame on the server
	  [ ] Keep 0.3 s of position history for HitCheck's rewind
	  [ ] Store positions relative to what they stand on (trains, horses, wagons)
]]

local NpcMovement = {}

NpcMovement.Needs = { "Navigation", "Entities", "Scheduler" }

local services -- every other service, by name (set in init)

function NpcMovement.init(registry)
	services = registry
end

function NpcMovement.start()
end

return NpcMovement
