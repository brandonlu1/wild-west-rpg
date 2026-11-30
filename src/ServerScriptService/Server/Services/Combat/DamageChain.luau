--[[
	DamageChain (server)
	Armor, perks, status and PvP rules; new features add a step.

	Architecture: A shot is fired.
	Flow: HitCheck or Projectiles -> DamageChain -> Results
	Network: sends Results (hits, damage and deaths; tracers for players nearby)

	Status: shell. Nothing here runs yet.

	To build:
	  [ ] An ordered list of steps; each takes a hit and returns it changed or cancelled
	  [ ] Steps: PvP zone rules (Safe, Outlaw, Lawless), armor, perks, Brands, status effects
	  [ ] Knock-outs vanish in a puff of dust and starlight (bloodless keeps the rating Mild)
	  [ ] Tracers go only to players nearby
]]

local DamageChain = {}

DamageChain.Needs = { "Entities" }

local services -- every other service, by name (set in init)

function DamageChain.init(registry)
	services = registry
end

function DamageChain.start()
end

return DamageChain
