--[[
	DamageChain (server)
	Armor, perks, status and PvP rules; new features add a step.

	Architecture: A shot is fired.
	Flow: HitCheck or Projectiles -> DamageChain -> Results
	Network: sends Results (hits, damage and deaths; tracers for players nearby)

	Working so far: DamageChain.hit(hit) rolls the damage, takes it off the
	target (Entities), shoves the target back a little, and tells every client
	so they can show it (EffectsHud).

	  hit = { target (Entities record), zone ("Head" or "Body"), damage,
	          position, direction, shooter (Player?) }

	The Results message for a hit:
	  { kind = "hit", target = Model, damage, crit, position, direction,
	    health, maxHealth, shooter = UserId?, killed }

	To build:
	  [ ] An ordered list of steps; each takes a hit and returns it changed or cancelled
	  [ ] Steps: PvP zone rules (Safe, Outlaw, Lawless), armor, perks, Brands, status effects
	  [ ] Knock-outs vanish in a puff of dust and starlight (bloodless keeps the rating Mild)
	  [ ] Tracers go only to players nearby
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)

local DamageChain = {}

DamageChain.Needs = { "Entities" }

local VARIANCE = 0.08 -- each hit rolls this far either side of its damage, so the numbers aren't all the same

local services -- every other service, by name (set in init)
local roll = Random.new()

function DamageChain.init(registry)
	services = registry
end

function DamageChain.hit(hit: {
	target: any,
	zone: string,
	damage: number,
	position: Vector3,
	direction: Vector3,
	shooter: Player?,
})
	local target = hit.target
	if not target.alive then
		return
	end
	local amount = math.max(1, math.round(hit.damage * (1 + roll:NextNumber(-VARIANCE, VARIANCE))))
	local health = services.Entities.damage(target, amount)

	-- A small shove along the shot, flat on the ground.
	if target.knockback > 0 and not target.root.Anchored then
		local flat = Vector3.new(hit.direction.X, 0, hit.direction.Z)
		if flat.Magnitude > 1e-3 then
			target.root.AssemblyLinearVelocity += flat.Unit * target.knockback
		end
	end

	Net.toAll("Results", {
		kind = "hit",
		target = target.model,
		damage = amount,
		crit = hit.zone == "Head",
		position = hit.position,
		direction = hit.direction,
		health = health,
		maxHealth = target.maxHealth,
		shooter = hit.shooter and hit.shooter.UserId or nil,
		killed = health <= 0,
	})

	if health <= 0 and target.onDeath then
		task.spawn(target.onDeath, target)
	end
end

function DamageChain.start() end

return DamageChain
