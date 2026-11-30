--[[
	WeaponService (server)
	Checks gun, ammo, rate and muzzle; also fires NPC guns.

	Architecture: A shot is fired.
	Flow: WeaponService -> HitCheck -> DamageChain, or WeaponService -> Projectiles -> DamageChain
	Network: receives FireRequest (aim origin, aim direction)

	Working so far: pistol shots as projectiles. A client sends FireRequest as
	each pistol goes off, with the ray its crosshair is on: a point beside the
	character and a direction. The server:
	  1. checks it: the pistols are out, the point is near the character, the
	     direction is a direction, and shots aren't arriving faster than the
	     gun fires
	  2. finds what that ray lands on (its own raycast, against hitboxes and
	     the world)
	  3. starts a bullet from the shooter's muzzle toward that point
	     (Projectiles), and tells the other clients to draw it (Results "shot")
	The server never takes a hit from the client: only where it was aiming.
	The client's own spread is trusted for now (it picks the direction).

	Everyone has the starter pistol until Inventory hands out guns.

	To build:
	  [ ] Check the gun is owned and equipped (Inventory) and the fire rate (Tables.Guns)
	  [ ] Track the magazine and automatic reloads; reserve ammo never runs out
	  [ ] Roll the spread on the server
	  [ ] Report each shot's position so Perception can hear it
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Ballistics = require(ReplicatedStorage.Shared.Combat.Ballistics)
local Guns = require(ReplicatedStorage.Shared.Tables.Guns)
local Movement = require(ReplicatedStorage.Shared.Movement)
local Net = require(ReplicatedStorage.Shared.Net)

local WeaponService = {}

WeaponService.Needs = { "HitCheck", "Projectiles", "Inventory", "Entities" }

local NEAR = 12 -- studs: the aim ray must start this close to the shooter
local MIN_GAP = 0.12 -- seconds: the least time between two shots from one player

local services -- every other service, by name (set in init)
local lastShot: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any

function WeaponService.init(registry)
	services = registry
end

local function isDirection(v: any): boolean
	return typeof(v) == "Vector3" and v.Magnitude > 0.9 and v.Magnitude < 1.1 -- NaN fails both tests
end

local function onFire(player: Player, origin: any, direction: any)
	if typeof(origin) ~= "Vector3" or not isDirection(direction) or origin ~= origin then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if character == nil or root == nil or not root:IsA("BasePart") then
		return
	end
	if not Movement.Equip.isArmed(character) or (origin - root.Position).Magnitude > NEAR then
		return
	end
	local now = os.clock()
	if now - (lastShot[player] or 0) < MIN_GAP then
		return
	end
	lastShot[player] = now

	local gun = Guns.Peacekeeper
	direction = direction.Unit

	-- What the crosshair is on: hitboxes and the world, not bodies.
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local skip = services.Entities.bodies()
	table.insert(skip, character)
	params.FilterDescendantsInstances = skip
	local seen = Workspace:Raycast(origin, direction * Ballistics.MAX_AIM, params)
	local aimPoint = if seen then seen.Position else origin + direction * Ballistics.MAX_AIM

	local muzzle = root.CFrame:PointToWorldSpace(Ballistics.MUZZLE)
	if (aimPoint - muzzle):Dot(direction) < Ballistics.POINT_BLANK then
		muzzle = aimPoint - direction * Ballistics.POINT_BLANK -- point blank: from just in front of it
	end
	local velocity = Ballistics.launch(muzzle, aimPoint, gun.bulletSpeed, gun.bulletDrop)

	services.Projectiles.fire({ shooter = player, origin = muzzle, velocity = velocity, gun = gun })
	Net.toAllExcept("Results", player, {
		kind = "shot",
		origin = muzzle,
		velocity = velocity,
		drop = gun.bulletDrop,
		life = Ballistics.life(gun),
		shooter = player.UserId,
	})
end

function WeaponService.start()
	Net.on("FireRequest", onFire)
end

return WeaponService
