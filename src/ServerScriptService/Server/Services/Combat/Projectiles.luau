--[[
	Projectiles (server)
	Bullets, dynamite, arrows and tomahawks fly here; the lasso is a rope.

	Architecture: A shot is fired.
	Flow: WeaponService -> Projectiles -> DamageChain

	Working so far: bullets. Every pistol shot is a real projectile (user,
	2026-11-30), not an instant hit: Projectiles.fire(shot) starts one, and
	each Heartbeat every live bullet is moved along its path
	(Shared.Combat.Ballistics) with one short raycast over the stretch it
	covered. The first thing it meets ends it:
	  - a hitbox (Entities): DamageChain.hit, with the damage for how far it
	    flew and the headshot multiplier for the head box
	  - anything else: a Results "impact" for the dust puff
	Bullets skip the shooter and every target's own body parts (the fixed
	hitboxes stand in for those). No rewind: the server tests the bullet
	against where targets are now.

	  shot = { shooter (Player), origin, velocity, gun (Tables.Guns entry) }

	To build:
	  [ ] Step thrown things (dynamite, tomahawks) along the same arcs
	  [ ] Fuse and blast radius for dynamite
	  [ ] The lasso as a rope between thrower and target
	  [ ] Bullets against players (PvP), once players have hitboxes
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Ballistics = require(ReplicatedStorage.Shared.Combat.Ballistics)
local Net = require(ReplicatedStorage.Shared.Net)

local Projectiles = {}

Projectiles.Needs = { "DamageChain", "Scheduler", "Entities" }

type Bullet = {
	shooter: Player,
	origin: Vector3,
	velocity: Vector3,
	gun: any,
	age: number,
	life: number,
	flown: number,
	params: RaycastParams,
}

local services -- every other service, by name (set in init)
local bullets: { Bullet } = {}

function Projectiles.init(registry)
	services = registry
end

function Projectiles.fire(shot: { shooter: Player, origin: Vector3, velocity: Vector3, gun: any })
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local skip = services.Entities.bodies()
	if shot.shooter.Character then
		table.insert(skip, shot.shooter.Character)
	end
	params.FilterDescendantsInstances = skip
	table.insert(bullets, {
		shooter = shot.shooter,
		origin = shot.origin,
		velocity = shot.velocity,
		gun = shot.gun,
		age = 0,
		life = Ballistics.life(shot.gun),
		flown = 0,
		params = params,
	})
end

-- Moves one bullet on by `dt`. Returns false once it is finished.
local function step(bullet: Bullet, dt: number): boolean
	local gun = bullet.gun
	local from = Ballistics.at(bullet.origin, bullet.velocity, gun.bulletDrop, bullet.age)
	local age = math.min(bullet.age + dt, bullet.life)
	local to = Ballistics.at(bullet.origin, bullet.velocity, gun.bulletDrop, age)
	local stretch = to - from
	local result = if stretch.Magnitude > 1e-4 then Workspace:Raycast(from, stretch, bullet.params) else nil
	if result then
		local flown = bullet.flown + (result.Position - from).Magnitude
		local target, zone = services.Entities.fromHitbox(result.Instance)
		if target then
			local damage = Ballistics.damage(gun, flown)
			if zone == "Head" then
				damage *= gun.headshot
			end
			services.DamageChain.hit({
				target = target,
				zone = zone or "Body",
				damage = damage,
				weight = gun.weight,
				position = result.Position,
				direction = stretch.Unit,
				shooter = bullet.shooter,
			})
		else
			Net.toAll("Results", { kind = "impact", position = result.Position, normal = result.Normal })
		end
		return false
	end
	bullet.flown += stretch.Magnitude
	bullet.age = age
	return age < bullet.life
end

function Projectiles.start()
	RunService.Heartbeat:Connect(function(dt)
		for i = #bullets, 1, -1 do
			if not step(bullets[i], dt) then
				table.remove(bullets, i)
			end
		end
	end)
end

return Projectiles
