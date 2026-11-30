--[[
	Projectiles (server)
	Dynamite, arrows and tomahawks fly here; the lasso is a rope.

	Architecture: A shot is fired.
	Flow: WeaponService -> Projectiles -> DamageChain

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Step thrown things on the server along simple arcs, not physics parts
	  [ ] Fuse and blast radius for dynamite
	  [ ] The lasso as a rope between thrower and target
]]

local Projectiles = {}

Projectiles.Needs = { "DamageChain", "Scheduler" }

local services -- every other service, by name (set in init)

function Projectiles.init(registry)
	services = registry
end

function Projectiles.start()
end

return Projectiles
