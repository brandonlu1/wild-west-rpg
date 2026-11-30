--[[
	Perception (server)
	Sight lines, gunshots heard; picks a target.

	Architecture: NPCs move.
	Flow: NpcDirector -> Perception -> Brain; NpcMovement feeds it positions

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Sight checks as budgeted raycasts (Scheduler), for awake NPCs only
	  [ ] Hear gunshots: WeaponService reports each shot's position and loudness
	  [ ] Pick a target: last attacker first, then the nearest threat
]]

local Perception = {}

Perception.Needs = { "NpcDirector", "NpcMovement", "Entities" }

local services -- every other service, by name (set in init)

function Perception.init(registry)
	services = registry
end

function Perception.start()
end

return Perception
