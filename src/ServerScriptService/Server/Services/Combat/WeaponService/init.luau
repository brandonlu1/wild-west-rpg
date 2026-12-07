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
	     (Projectiles), and tells the other clients to draw it (Results "shot")
	The server never takes a hit or a gun from the client: only where it was
	aiming. The client's own spread is trusted for now (it picks the direction).

	Which guns (Loadout). The pistol and the long gun a player fires are the
	ones they wear: the Inventory's worn Sidearm and LongGun, read through its
	API whenever the inventory changes and on every spawn. An empty Sidearm
	slot carries the starter Peacekeeper (Movement.Gun.STARTER); an empty
	LongGun slot, none. The test rack's rifle and shotgun are loaners
	(TestRack lends them to testers only): one wins over the worn long gun and
	is marked LongLoaner on the character. The keys go on the character
	("Sidearm", "LongGun") for the simulation (Shared.Movement Gun, LongGun),
	and every shot is checked against the server's own book, never anything
	the client sends. Each gun's numbers (damage, bullet, magazine, reload,
	rate, spread, muzzle) are its row in Tables.Guns.

	Swapping. A gun that changes while it is out goes away at once (no clip:
	it is a swap) and a reload of it is cut short. Each gun keeps its own
	rounds for the character's life, so swapping back never skips a reload;
	a gun not yet fired this life starts full. Dying starts everything full.

	Ammo. The simulation (Movement.Gun, LongGun) predicts each magazine on
	both sides: shots spend rounds, an empty gun reloads by itself, R
	reloads early. The server checks every shot against its own count (the
	private Ledger, one per gun), refilled only when the server's own
	simulation ran a reload (its ReloadAt / LongReloadAt). A shot is turned
	away when the magazine is empty, during a reload, or while the shooter
	is stunned (StatusEffects.isStunned). A signature's shot spends the gun's
	`signature.rounds`.

	Timing (Loadout.take, Cadence per slot). Any two shots of one player are
	Loadout.MIN_GAP apart. A normal shot comes no sooner than its gun's
	`minGap` after the slot's last. A signature's shots fit inside its
	window, no more than it fires, and a new one waits out its cooldown: the
	long gun's from its clips and row, the pistol's Burst Fire from
	Config.BurstFire (its shots come flagged as the signature).

	Long guns (key 2). A long-gun shot is FireRequest(origin, look, pellets,
	signature?): the crosshair's ray and the direction of each pellet.
	Exactly `pellets` directions (`signature.pellets` for the signature),
	each within the gun's hip spread of the look (plus a little). Each pellet
	then flies like a pistol bullet from the gun's own muzzle (Tables.Guns
	`muzzle`, root space), and the other clients draw it (Results "shot" with
	`pellets`).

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
local Ledger = require(script.Ledger)
local Loadout = require(script.Loadout)

local WeaponService = {}

WeaponService.Needs = { "HitCheck", "Projectiles", "Inventory", "Entities", "StatusEffects" }

local NEAR = 12 -- studs: the aim ray must start this close to the shooter
local SPREAD_SLACK = 1.5 -- degrees a pellet may stray past the gun's hip spread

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

-- What the crosshair's ray lands on: hitboxes and the world, not bodies.
local function aimParams(character: Model): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local skip = services.Entities.bodies()
	table.insert(skip, character)
	params.FilterDescendantsInstances = skip
	return params
end

-- The point `direction` from `origin` lands on, and where its bullet starts:
-- the muzzle, or just in front of a target closer than that (point blank).
local function aimFrom(origin: Vector3, direction: Vector3, muzzle: Vector3, params: RaycastParams): (Vector3, Vector3)
	local seen = Workspace:Raycast(origin, direction * Ballistics.MAX_AIM, params)
	local aimPoint = if seen then seen.Position else origin + direction * Ballistics.MAX_AIM
	local from = muzzle
	if (aimPoint - from):Dot(direction) < Ballistics.POINT_BLANK then
		from = aimPoint - direction * Ballistics.POINT_BLANK
	end
	return aimPoint, from
end

-- One pistol shot (a Burst Fire one when `burst`).
local function onPistolFire(player: Player, book: Loadout.Book, character: Model, root: BasePart, origin: Vector3, direction: Vector3, burst: boolean)
	local key = book.pistol.gun
	if key == nil or not Movement.Equip.isArmed(character) then
		return
	end
	if not Loadout.take(book, book.pistol, 1, burst, os.clock(), time()) then
		return
	end
	local gun = Guns[key]
	local aimPoint, from = aimFrom(origin, direction, root.CFrame:PointToWorldSpace(gun.muzzle or Ballistics.MUZZLE), aimParams(character))
	local velocity = Ballistics.launch(from, aimPoint, gun.bulletSpeed, gun.bulletDrop)

	services.Projectiles.fire({ shooter = player, origin = from, velocity = velocity, gun = gun })
	Net.toAllExcept("Results", player, {
		kind = "shot",
		origin = from,
		velocity = velocity,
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
	if not Loadout.take(book, book.long, if signature then spec.signatureRounds else 1, signature, os.clock(), time()) then
		return
	end

	-- The signature's weight (Both Barrels knocks back harder) on a copy of the row.
	local fired: any = gun
	if signature and gun.signature.weight then
		fired = table.clone(gun)
		fired.weight = gun.signature.weight
	end

	local params = aimParams(character)
	local barrel = root.CFrame:PointToWorldSpace(gun.muzzle or Ballistics.MUZZLE)
	local velocities = {}
	for _, direction in directions do
		local aimPoint, from = aimFrom(origin, direction, barrel, params)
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
	local entry = open[player]
	if entry == nil or player.Character ~= entry.character or services.StatusEffects.isStunned(player) then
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
	local loadout = Loadout.resolve(
		services.Inventory.worn(player, "Sidearm"),
		services.Inventory.worn(player, "LongGun"),
		player:GetAttribute("RackLongGun")
	)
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
