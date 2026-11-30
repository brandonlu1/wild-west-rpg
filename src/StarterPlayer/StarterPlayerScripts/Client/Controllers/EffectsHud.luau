--[[
	EffectsHud (client)
	Confirmed hit markers, damage numbers, health bars, other players' shots.

	Architecture: A shot is fired.
	Network: listens to Results

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Hit markers and damage numbers once the server confirms
	  [ ] Other players' tracers and muzzle flashes
	  [ ] Health bars in a quiet fight HUD (Interface page)
]]

local EffectsHud = {}

local controllers -- every other controller, by name (set in init)

function EffectsHud.init(registry)
	controllers = registry
end

function EffectsHud.start()
end

return EffectsHud
