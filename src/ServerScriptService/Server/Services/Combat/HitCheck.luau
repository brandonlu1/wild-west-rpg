--[[
	HitCheck (server)
	Rewinds hitboxes to the shot's time, then raycasts.

	Architecture: A shot is fired.
	Flow: WeaponService -> HitCheck -> DamageChain

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] Fixed hitboxes, not body parts, so every avatar is the same size to hit
	  [ ] Rewind targets to the shot time, at most 0.3 s back
	  [ ] Raycast, mark headshots, pass hits to DamageChain
]]

local HitCheck = {}

HitCheck.Needs = { "Entities", "NpcMovement", "DamageChain" }

local services -- every other service, by name (set in init)

function HitCheck.init(registry)
	services = registry
end

function HitCheck.start()
end

return HitCheck
