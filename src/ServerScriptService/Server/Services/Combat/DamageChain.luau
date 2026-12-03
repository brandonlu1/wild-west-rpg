--[[
	DamageChain (server)
	Armor, perks, status and PvP rules; new features add a step.

	Architecture: A shot is fired.
	Flow: HitCheck or Projectiles -> DamageChain -> Results
	Network: sends Results (hits, damage and deaths; tracers for players nearby)

	Working so far: DamageChain.hit(hit) rolls the damage, takes it off the
	target (Entities), shoves the target back if the hit calls for it, and
	tells every client so they can show it (EffectsHud, Feel).

	  hit = { target (Entities record), zone ("Head" or "Body"), damage,
	          weight (a row of FeelTuning.weights, default "Gunshot"),
	          position, direction, shooter (Player?) }

	Knockback depends on Shared.Tables.FeelTuning.style. In "feel" it comes
	from the hit's weight: a normal gunshot has none, a knock-out is never
	lighter than a Medium hit (1.5 studs), and a boss takes half. In "backup"
	every hit shoves the target by its own Entities knockback, as before.
	A record with an `onHit(record, amount, shooter)` function hears of each
	hit (the Judge keeps a threat list with it).

	The Results message for a hit:
	  { kind = "hit", target = Model, damage, crit, weight, rank, position,
	    direction, health, maxHealth, shooter = UserId?, killed }

	To build:
	  [ ] An ordered list of steps; each takes a hit and returns it changed or cancelled
	  [ ] Steps: PvP zone rules (Safe, Outlaw, Lawless), armor, perks, Brands, status effects
	  [ ] Knock-outs vanish in a puff of dust and starlight (bloodless keeps the rating Mild)
	  [ ] Tracers go only to players nearby
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FeelTuning = require(ReplicatedStorage.Shared.Tables.FeelTuning)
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
	weight: string?,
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
	if target.onHit then
		-- Who hurt it (a boss's threat: Server Npc/Judge). Guarded so a bad
		-- hook can never stop the killing hit's Results and onDeath below.
		local ok, problem = pcall(target.onHit, target, amount, hit.shooter)
		if not ok then
			warn("DamageChain onHit:", problem)
		end
	end

	-- A shove along the shot, flat on the ground.
	local weight = hit.weight or "Gunshot"
	local shove = target.knockback -- "backup": every hit, the target's own amount
	if FeelTuning.style == "feel" then
		local row = FeelTuning.weights[weight] or FeelTuning.weights.Gunshot
		local studs = row.knockback
		if health <= 0 then
			studs = math.max(studs, FeelTuning.weights[FeelTuning.modifiers.knockout.atLeast].knockback)
		end
		if target.rank == "boss" then
			studs *= FeelTuning.modifiers.boss.knockback
		end
		shove = studs * FeelTuning.knockbackSpeedPerStud
	end
	if shove > 0 and not target.root.Anchored then
		local flat = Vector3.new(hit.direction.X, 0, hit.direction.Z)
		if flat.Magnitude > 1e-3 then
			target.root.AssemblyLinearVelocity += flat.Unit * shove
		end
	end

	Net.toAll("Results", {
		kind = "hit",
		target = target.model,
		damage = amount,
		crit = hit.zone == "Head",
		weight = weight,
		rank = target.rank,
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
