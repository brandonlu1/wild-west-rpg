--[[
	WeaponService (server)
	Checks gun, ammo, rate and muzzle; also fires NPC guns.

	Architecture: A shot is fired.
	Flow: WeaponService -> HitCheck -> DamageChain, or WeaponService -> Projectiles -> DamageChain
	Network: receives FireRequest (gun, muzzle, aim direction, shot time)

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Check the gun is owned and equipped (Inventory) and the fire rate (Tables.Guns)
	  [ ] Track the magazine and automatic reloads; reserve ammo never runs out
	  [ ] Check the muzzle is close to the shooter and the shot time is recent
	  [ ] Hitscan shots go to HitCheck, thrown ones to Projectiles
	  [ ] Report each shot's position so Perception can hear it
]]

local WeaponService = {}

WeaponService.Needs = { "HitCheck", "Projectiles", "Inventory" }

local services -- every other service, by name (set in init)

function WeaponService.init(registry)
	services = registry
end

function WeaponService.start()
end

return WeaponService
