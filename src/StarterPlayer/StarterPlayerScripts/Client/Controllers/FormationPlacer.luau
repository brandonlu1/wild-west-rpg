--[[
	FormationPlacer (client)
	Puts members in their slots around each anchor; in a fight they switch to normal NPC snapshots.

	Architecture: Groups move as one.
	Network: listens to GroupSnapshot

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Place each member in its slot around the group's anchor
	  [ ] Hand members to NpcRenderer when the group starts a fight
]]

local FormationPlacer = {}

FormationPlacer.Needs = { "NpcRenderer" }

local controllers -- every other controller, by name (set in init)

function FormationPlacer.init(registry)
	controllers = registry
end

function FormationPlacer.start()
end

return FormationPlacer
