--[[
	WeaponService (server)
	Checks gun, ammo, rate and muzzle; also fires NPC guns.

	Architecture: A shot is fired.
	Flow: WeaponService -> HitCheck -> DamageChain, or WeaponService -> Projectiles -> DamageChain
	Network: receives FireRequest (aim origin, aim direction, long-gun pellets?, signature?)

	Shots are projectiles. A client sends FireRequest as each gun goes off,
	with the ray its crosshair is on: a point beside the character and a
	direction. The server:
	  1. checks it: the gun is out, the point is near the character, the
	     direction is a direction, the shot's timing (Cadence) and the
	     magazine (Ledger) allow it
	  2. finds what that ray lands on (its own raycast, against hitboxes and
	     the world)
	  3. starts a bullet from the shooter's muzzle toward that point
	     (Projectiles), and tells the other clients within reach of its
	     path to draw it (Results "shot", Net.toNear)
	The server never takes a hit or a gun from the client: only where it was
	aiming. The client's own spread is trusted for now (it picks the direction).
	The Sharp column's Focus and Steady Aim only ever narrow it on the device, so
	the gun's hip spread stays the ceiling this checks long-gun pellets against.

	Which guns: the ones the player wears (Inventory.worn, read on every
	inventory change and spawn), or a tester's rack loaner; see Loadout. Each
	gun's numbers are its Tables.Guns row. Every shot is checked against the
	server's own book, never anything the client sends: its timing
	(Cadence), its magazine (Ledger, refilled only when the server's own
	simulation ran a reload) and no shots while stunned. Burst Fire's shots
	come flagged as the pistol's signature.

	Long guns (key 2). A long-gun shot is FireRequest(origin, look, pellets,
	signature?): the crosshair's ray and the direction of each pellet.
	Exactly `pellets` directions (`signature.pellets` for the signature),
	each within the gun's hip spread of the look (plus a little). Each pellet
	then flies like a pistol bullet from the gun's own muzzle (Tables.Guns
	`muzzle`, root space), and the other clients within reach draw it
	(Results "shot" with `pellets`).

	To build:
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
local Tester = require(ReplicatedStorage.Shared.Util.Tester)
local Ledger = require(script.Ledger)
local Loadout = require(script.Loadout)

local WeaponService = {}

WeaponService.Needs = { "HitCheck", "Projectiles", "Inventory", "Entities", "StatusEffects", "DamageChain" }

local NEAR = 12 -- studs: the aim ray must start this close to the shooter
local SPREAD_SLACK = 1.5 -- degrees a pellet may stray past the gun's hip spread
local WALL_GAP = 0.1 -- studs: a muzzle that would poke through a wall stays this far short of it
local HITBOX_FOLDERS = { "Hitboxes", "PlayerHitboxes" } -- targets, not walls

local services -- every other service, by name (set in init)

-- Each player's book (Loadout) for their current character.
type Open = { book: Loadout.Book, character: Model, connections: { RBXScriptConnection } }
local open: { [Player]: Open } = {}

function WeaponService.init(registry)
	services = registry
end

local function isDirection(v: any): boolean
	return typeof(v) == "Vector3" and v.Magnitude > 0.9 and v.Magnitude < 1.1 -- NaN fails both tests
end

-- One shot's raycasts: `aim` finds what the crosshair's ray lands on (hitboxes and the world,
-- not bodies); `walls` is the world alone, for where a bullet may start.
local function shotParams(character: Model): (RaycastParams, RaycastParams)
	local skip = services.Entities.bodies()
	table.insert(skip, character)
	local aim = RaycastParams.new()
	aim.FilterType = Enum.RaycastFilterType.Exclude
	aim.FilterDescendantsInstances = skip
	for _, name in HITBOX_FOLDERS do
		local folder = Workspace:FindFirstChild(name)
		if folder then
			table.insert(skip, folder)
		end
	end
	for _, other in Players:GetPlayers() do
		if other.Character then
			table.insert(skip, other.Character) -- one body never shields another
		end
	end
	local walls = RaycastParams.new()
	walls.FilterType = Enum.RaycastFilterType.Exclude
	walls.FilterDescendantsInstances = skip
	return aim, walls
end

-- The gun's muzzle in the world (Tables.Guns `muzzle`, in the shooter's root space), kept on
-- this side of a wall the shooter stands against (or every shot would start past it).
local function muzzleOf(root: BasePart, gun: any, walls: RaycastParams): Vector3
	local muzzle = root.CFrame:PointToWorldSpace(gun.muzzle or Ballistics.MUZZLE)
	local reach = muzzle - root.Position
	local wall = Workspace:Raycast(root.Position, reach, walls)
	if wall then
		return wall.Position - reach.Unit * WALL_GAP
	end
	return muzzle
end

-- Flies a bullet of `fired` (a Tables.Guns row) from `muzzle` along each of
-- `directions`; returns where the first started and every velocity.
local function fly(
	player: Player,
	aim: RaycastParams,
	walls: RaycastParams,
	fired: any,
	origin: Vector3,
	directions: { Vector3 },
	muzzle: Vector3
): (Vector3, { Vector3 })
	local first = muzzle
	local velocities = {}
	for i, direction in directions do
		local aimPoint, from = Ballistics.aimFrom(origin, direction, muzzle, aim, walls)
		local velocity = Ballistics.launch(from, aimPoint, fired.bulletSpeed, fired.bulletDrop)
		services.Projectiles.fire({ shooter = player, origin = from, velocity = velocity, gun = fired })
		velocities[i] = velocity
		if i == 1 then
			first = from
		end
	end
	return first, velocities
end

-- One pistol shot (a Burst Fire one when `burst`).
local function onPistolFire(player: Player, book: Loadout.Book, character: Model, root: BasePart, origin: Vector3, direction: Vector3, burst: boolean)
	if not Movement.Equip.isArmed(character) or not Loadout.take(book, book.pistol, 1, burst, time()) then
		return
	end
	local gun = Guns[book.pistol.gun :: string]
	local aim, walls = shotParams(character)
	local from, velocities = fly(player, aim, walls, gun, origin, { direction }, muzzleOf(root, gun, walls))
	local path = { at = from, to = Ballistics.flightEnd(from, velocities[1], gun), except = player }
	Net.toNear("Results", path, {
		kind = "shot",
		origin = from,
		velocity = velocities[1],
		drop = gun.bulletDrop,
		life = Ballistics.life(gun),
		shooter = player.UserId,
	})
end

-- One long-gun shot (see the header for the checks).
local function onLongFire(
	player: Player,
	book: Loadout.Book,
	character: Model,
	root: BasePart,
	origin: Vector3,
	look: Vector3,
	pellets: any,
	signature: boolean
)
	local spec = Movement.LongGun.spec(book.long.gun)
	if spec == nil or not Movement.LongGun.isOut(character) or typeof(pellets) ~= "table" then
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
	if not Loadout.take(book, book.long, if signature then spec.signatureRounds else 1, signature, time()) then
		return
	end

	-- The signature's weight (Both Barrels knocks back harder) on a copy of the row.
	local fired: any = gun
	if signature and gun.signature.weight then
		fired = table.clone(gun)
		fired.weight = gun.signature.weight
	end

	local aim, walls = shotParams(character)
	local barrel = muzzleOf(root, gun, walls)
	local _, velocities = fly(player, aim, walls, fired, origin, directions, barrel)
	local size = if gun.class == "Shotgun" then 1.5 else 1
	if signature and count > spec.pellets then
		size *= 1.35
	end
	-- The pellets fly within a few degrees of each other: the first one's path stands for all.
	local path = { at = barrel, to = Ballistics.flightEnd(barrel, velocities[1], gun), except = player }
	Net.toNear("Results", path, {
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
	local entry = open[player]
	if entry == nil or player.Character ~= entry.character or services.StatusEffects.isStunned(player) then
		return
	end
	-- Knocked out, the body stands until the respawn and its Armed attribute with it.
	if services.DamageChain.livingHumanoid(player) == nil then
		return
	end
	local character = entry.character
	local root = character:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") or (origin - root.Position).Magnitude > NEAR then
		return
	end
	if pellets ~= nil then
		onLongFire(player, entry.book, character, root, origin, direction.Unit, pellets, signature == true)
	else
		onPistolFire(player, entry.book, character, root, origin, direction.Unit, signature == true)
	end
end

-- Puts the guns the player wears (or the rack's loaner) on their character.
local function refresh(player: Player)
	local entry = open[player]
	if entry == nil then
		return
	end
	-- Tester.is only with a loaner in hand: it may yield (a group-owned game's first look-up).
	local rack = player:GetAttribute("RackLongGun")
	local loaner = if rack ~= nil and Tester.is(player) then rack else nil
	if open[player] ~= entry then
		return -- a respawn while it looked
	end
	local loadout = Loadout.resolve(services.Inventory.worn(player, "Sidearm"), services.Inventory.worn(player, "LongGun"), loaner)
	Loadout.apply(entry.character, entry.book, loadout, time())
end

local function closeBook(player: Player)
	local entry = open[player]
	if entry then
		for _, connection in entry.connections do
			connection:Disconnect()
		end
		open[player] = nil
	end
end

-- A new character: every gun full, and the server's simulation's reloads
-- feed the count of the gun in each slot.
local function openBook(player: Player, character: Model)
	closeBook(player)
	local entry: Open = { book = Loadout.newBook(), character = character, connections = {} }
	open[player] = entry
	refresh(player)
	if open[player] ~= entry then
		return -- a respawn while refresh looked up a tester: that book is closed
	end

	local function follow(attribute: string, slot: Loadout.Slot)
		table.insert(
			entry.connections,
			character:GetAttributeChangedSignal(attribute):Connect(function()
				local mag = Loadout.magazine(slot)
				if mag == nil then
					return
				end
				-- Read now, not from the event: a swap may have cleared it since.
				local at = character:GetAttribute(attribute)
				if type(at) == "number" then
					Ledger.reloadStarted(mag, at)
				else
					Ledger.reloadStopped(mag, time())
				end
			end)
		)
	end
	follow("ReloadAt", entry.book.pistol)
	follow("LongReloadAt", entry.book.long)
end

local function watchPlayer(player: Player)
	player:GetAttributeChangedSignal("RackLongGun"):Connect(function()
		refresh(player)
	end)
	player.CharacterAdded:Connect(function(character)
		openBook(player, character)
	end)
	if player.Character then
		openBook(player, player.Character)
	end
end

function WeaponService.start()
	Net.on("FireRequest", onFire)
	services.Inventory.onChanged(refresh)
	Players.PlayerAdded:Connect(watchPlayer)
	Players.PlayerRemoving:Connect(closeBook)
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
end

return WeaponService
