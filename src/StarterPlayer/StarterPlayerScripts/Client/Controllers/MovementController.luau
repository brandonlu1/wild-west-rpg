--[[
	MovementController (client)
	Your own character's movement extras. Not in the architecture diagram; players move under Roblox's Server Authority.

	Architecture: Player movement (next up).

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Dash: a quick burst in any direction every 3 s, with no invincibility
	  [ ] Dash look: drawn dust at the feet, speed lines and a quick FOV punch
	  [ ] The Western walk, run and idle clips play from the character's Animate script
]]

local MovementController = {}

local controllers -- every other controller, by name (set in init)

function MovementController.init(registry)
	controllers = registry
end

function MovementController.start()
end

return MovementController
