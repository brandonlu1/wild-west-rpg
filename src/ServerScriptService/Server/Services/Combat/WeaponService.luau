--[[
	WeaponService (server)
	Checks gun, ammo, rate and muzzle; also fires NPC guns.

	Architecture: A shot is fired.
	Flow: WeaponService -> HitCheck -> DamageChain, or WeaponService -> Projectiles -> DamageChain
	Network: receives FireRequest (aim origin, aim direction, long-gun pellets?, signature?)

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

	Long guns (key 2, 2026-12-02). Which one a character carries is its
	"LongGun" attribute (Shared.Movement.LongGun reads it), set here: the
	Player's "RackLongGun" (picked at the test rack, TestRack) if any, else
	the Player's "LongGun" (the Inventory's worn one), when it is a long gun
	in Tables.Guns. Kept in step on spawn and whenever either changes; a
	change while the old gun is out puts it away at once.
	A long-gun shot is FireRequest(origin, look, pellets, signature?): the
	crosshair's ray and the direction of each pellet. Checked against the
	gun: the long gun is out, the ray starts near the character, shots no
	closer than the gun's minGap (a signature's own shots only after its
	cooldown, no more of them than its clip has), exactly `pellets`
	directions (`signature.pellets` for the signature) and each within the
	gun's hip spread of the look (plus a little). Each pellet then flies
	like a pistol bullet from the gun's own muzzle (Tables.Guns `muzzle`,
	root space), and the other clients draw it (Results "shot" with
	`pellets`).

	To build:
	  [ ] Check the gun is owned and equipped (Inventory) and the fire rate (Tables.Guns)
	  [ ] Track the magazine and automatic reloads; reserve ammo never runs out
	  [ ] Roll the spread on the server
	  [ ] Report each shot's position so Perception can hear it
]]

local Players = game:GetService("Players")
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
local SPREAD_SLACK = 1.5 -- degrees a pellet may stray past the gun's hip spread
local LATE = 0.5 -- seconds of network slack on the long gun's timings

local services -- every other service, by name (set in init)
local lastShot: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any
-- The long gun's own bookkeeping: its last shot, and the signature under way.
local lastLong: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any
local signatures: { [Player]: { started: number, shots: number } } = setmetatable({}, { __mode = "k" }) :: any

function WeaponService.init(registry)
	services = registry
end

local function isDirection(v: any): boolean
	return typeof(v) == "Vector3" and v.Magnitude > 0.9 and v.Magnitude < 1.1 -- NaN fails both tests
end

-- One long-gun shot (see the header for the checks).
local function onLongFire(
	player: Player,
	character: Model,
	root: BasePart,
	origin: Vector3,
	look: Vector3,
	pellets: any,
	signature: boolean
)
	local spec = Movement.LongGun.of(character)
	if spec == nil or not Movement.LongGun.isOut(character) or (origin - root.Position).Magnitude > NEAR then
		return
	end
	if typeof(pellets) ~= "table" then
		return
	end
	local gun = spec.gun
	local count = if signature then spec.signaturePellets else spec.pellets
	if #pellets ~= count then
		return
	end
	local limit = math.cos(math.rad((gun.hipSpread or 0) + SPREAD_SLACK))
	local directions = {}
	for i = 1, count do
		local d = pellets[i]
		if not isDirection(d) or d.Unit:Dot(look) < limit then
			return
		end
		directions[i] = d.Unit
	end

	local now = os.clock()
	if signature then
		local current = signatures[player]
		if current == nil or now - current.started > spec.signatureSeconds + LATE then
			if current and now - current.started < spec.signatureCooldown - LATE then
				return -- too soon for another
			end
			current = { started = now, shots = 0 }
			signatures[player] = current
		end
		local c = current :: { started: number, shots: number }
		if c.shots >= math.max(1, #spec.signatureShots) or now - (lastShot[player] or 0) < MIN_GAP then
			return
		end
		c.shots += 1
	else
		if now - (lastLong[player] or 0) < (gun.minGap or MIN_GAP) then
			return
		end
		lastLong[player] = now
	end
	lastShot[player] = now

	-- The signature's weight (Both Barrels knocks back harder) on a copy of the row.
	local fired: any = gun
	if signature and gun.signature.weight then
		fired = table.clone(gun)
		fired.weight = gun.signature.weight
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local skip = services.Entities.bodies()
	table.insert(skip, character)
	params.FilterDescendantsInstances = skip
	local barrel = root.CFrame:PointToWorldSpace(gun.muzzle or Ballistics.MUZZLE)
	local velocities = {}
	for _, direction in directions do
		local seen = Workspace:Raycast(origin, direction * Ballistics.MAX_AIM, params)
		local aimPoint = if seen then seen.Position else origin + direction * Ballistics.MAX_AIM
		local from = barrel
		if (aimPoint - from):Dot(direction) < Ballistics.POINT_BLANK then
			from = aimPoint - direction * Ballistics.POINT_BLANK -- point blank: from just in front of it
		end
		local velocity = Ballistics.launch(from, aimPoint, gun.bulletSpeed, gun.bulletDrop)
		services.Projectiles.fire({ shooter = player, origin = from, velocity = velocity, gun = fired })
		table.insert(velocities, velocity)
	end
	local size = if gun.class == "Shotgun" then 1.5 else 1
	if signature and count > spec.pellets then
		size *= 1.35
	end
	Net.toAllExcept("Results", player, {
		kind = "shot",
		gun = spec.key,
		origin = barrel,
		pellets = velocities,
		drop = gun.bulletDrop,
		life = Ballistics.life(gun),
		size = size,
		shooter = player.UserId,
	})
end

local function onFire(player: Player, origin: any, direction: any, pellets: any, signature: any)
	if typeof(origin) ~= "Vector3" or not isDirection(direction) or origin ~= origin then
		return
	end
	if pellets ~= nil then
		-- A long gun's shot (key 2). The pistols' path below is unchanged.
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if character and root and root:IsA("BasePart") then
			onLongFire(player, character, root, origin, direction.Unit, pellets, signature == true)
		end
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

-- The long gun a player carries: the rack's pick, else the worn one (if it
-- is a long gun at all).
local function carried(player: Player): string?
	for _, name in { "RackLongGun", "LongGun" } do
		local key = player:GetAttribute(name)
		if Movement.LongGun.spec(key) then
			return key :: string
		end
	end
	return nil
end

local function mirrorLongGun(player: Player)
	local character = player.Character
	if character == nil then
		return
	end
	local key = carried(player)
	if character:GetAttribute("LongGun") == key then
		return
	end
	if character:GetAttribute("LongOut") == true then
		-- The old gun was out: it goes away at once (no clip: it is a swap).
		character:SetAttribute("LongOut", false)
		character:SetAttribute("LongAt", nil)
		character:SetAttribute("LongAiming", false)
	end
	character:SetAttribute("LongGun", key)
end

local function watchPlayer(player: Player)
	player:GetAttributeChangedSignal("RackLongGun"):Connect(function()
		mirrorLongGun(player)
	end)
	player:GetAttributeChangedSignal("LongGun"):Connect(function()
		mirrorLongGun(player)
	end)
	player.CharacterAdded:Connect(function()
		mirrorLongGun(player)
	end)
	mirrorLongGun(player)
end

function WeaponService.start()
	Net.on("FireRequest", onFire)
	Players.PlayerAdded:Connect(watchPlayer)
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
end

return WeaponService
