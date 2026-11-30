--[[
	WeaponController (client)
	Aim, fire, recoil, phone aim help; shows the tracer and muzzle flash at once, before the server answers.

	Architecture: A shot is fired.
	Network: sends FireRequest

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Aim, fire and recoil, with aim help on phones
	  [ ] Draw your own tracer and muzzle flash at once, before the server answers
	  [ ] Send gun, muzzle, aim direction and shot time on FireRequest
	  [ ] Tap the ammo counter to reload early; the signature move on its own button
]]

local WeaponController = {}

WeaponController.Needs = { "EffectsHud" }

local controllers -- every other controller, by name (set in init)

function WeaponController.init(registry)
	controllers = registry
end

function WeaponController.start()
end

return WeaponController
