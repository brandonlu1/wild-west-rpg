--[[
	WeaponController (client)
	Aim, fire, recoil, phone aim help; shows the tracer and muzzle flash at once, before the server answers.

	Architecture: A shot is fired.
	Network: sends FireRequest

	Working so far: each pistol shot becomes a bullet. Whether and when a
	shot fires is decided in Shared.Movement (Gun) inside the simulation; this
	watches your own character's FireAt and, at the moment each pistol goes off
	in the clip (Config.Gun.firstShotAt, secondShotAt):
	  1. takes the ray through the crosshair (the middle of the screen), bent
	     by the spread the crosshair's ring shows (Config.Aim.hipSpread, or
	     aimSpread while aiming)
	  2. finds what it lands on, and flies your own tracer there from the
	     pistol's muzzle at once (EffectsHud.bullet), before the server answers
	  3. sends that ray to the server (FireRequest), which flies the real
	     bullet (WeaponService, Projectiles)
	The ray starts level with the character, not at the camera, so nothing
	between the camera and your back gets in the way.

	Burst Fire (Z) works the same way from the character's BurstAt: one shot
	at each of Config.BurstFire.shotsAt, as the left hand fans the hammer in
	the clip, from the pistol at the hip, but only as many as the magazine
	paid for (Gun.burstShots); the long gun's signature likewise
	(LongGun.signatureShotsPaid). The magazine itself is the simulation's
	(Movement.Gun, LongGun); the server checks it again (WeaponService).
	Each Burst Fire shot is flagged in its FireRequest (origin, direction,
	nil, true) so the server checks it as the signature. The pistol's stats
	are the carried one's (Movement.Gun.of: the worn Sidearm).

	The long gun (key 2, the rifle or the shotgun) works the same way from
	LongFireAt and LongSigAt (Shared.Movement.LongGun), with its own numbers
	from Tables.Guns: a shot is `pellets` rays (8 for the shotgun) spread
	around the crosshair's ray by the gun's own spread, sent together in one
	FireRequest (origin, look, the pellets' directions, signature?) for the
	server to check (WeaponService). Its signature (Z) fires at each shot
	moment of its clip. Its muzzle shows the realistic flame and gunsmoke
	(EffectsHud.longShot), not the pistols' anime flash.

	If the server rolls a predicted shot back, the tracer has already flown;
	nothing is hit, because only the server's bullet can hit.

	When the shot leaves depends on Shared.Tables.FeelTuning.style. In "feel"
	it leaves on the frame this device sees the press (the design doc's first
	rule: nothing may delay the player's own input), with recoil
	(Feel.onShot), and the crosshair's ray is taken from the camera without
	the shake and recoil on it (Feel.camera), so recoil never bends a shot. A
	shot fired before the arm is up starts at the spot the aim clip holds the
	pistol, not at the pistol still by the hip. In "backup" it leaves when the
	pistol goes off in the clip (Config.Gun.firstShotAt), as before.

	To build:
	  [ ] Recoil, and aim help on phones
	  [ ] The signature move on its own button
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Ballistics = require(ReplicatedStorage.Shared.Combat.Ballistics)
local FeelTuning = require(ReplicatedStorage.Shared.Tables.FeelTuning)
local Movement = require(ReplicatedStorage.Shared.Movement)
local Net = require(ReplicatedStorage.Shared.Net)

local WeaponController = {}

WeaponController.Needs = { "EffectsHud", "Feel" }

local Config = Movement.Config
local localPlayer = Players.LocalPlayer
local rng = Random.new()

local controllers -- every other controller, by name (set in init)
local lastFired: number? = nil
local lastBurst: number? = nil
-- Shots still to go off: when, from which pistol, was the arm already up, and is it Burst Fire's.
type Due = { at: number, prop: string, raised: boolean, burst: boolean }
local due: { Due } = {}
local wasRaised = false -- was the gun arm up on the last frame

-- The tip of a pistol's barrel in grip space (GunProp.build).
local BARREL_TIP = CFrame.new(0, 0.33, -1.3)

function WeaponController.init(registry)
	controllers = registry
end

local function shoot(character: Model, propName: string, raised: boolean, burst: boolean)
	local camera = Workspace.CurrentCamera
	local root = character:FindFirstChild("HumanoidRootPart")
	if camera == nil or root == nil or not root:IsA("BasePart") then
		return
	end
	local gun = Movement.Gun.of(character)
	local feel = FeelTuning.style == "feel"

	-- The true aim: in "feel" the camera may be carrying shake or recoil.
	local view = if feel then controllers.Feel.camera() else camera.CFrame
	local look = view.LookVector
	local aiming = character:GetAttribute("Aiming") == true
	local spread = if aiming then Config.Aim.aimSpread else Config.Aim.hipSpread
	local direction = Ballistics.spread(look, spread or 0, rng:NextNumber(), rng:NextNumber())

	-- Start level with the character, along the camera's own line.
	local eye = view.Position
	local origin = eye + look * math.max(0, (root.Position - eye):Dot(look))

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local skip: { Instance } = { character }
	local effects = Workspace:FindFirstChild("Effects")
	if effects then
		table.insert(skip, effects)
	end
	params.FilterDescendantsInstances = skip
	local seen = Workspace:Raycast(origin, direction * Ballistics.MAX_AIM, params)
	local aimPoint = if seen then seen.Position else origin + direction * Ballistics.MAX_AIM

	-- From the pistol's own muzzle, so the tracer leaves the gun you see.
	local prop = character:FindFirstChild(propName)
	local handle = prop and prop:IsA("Model") and prop.PrimaryPart
	local muzzle = if handle and raised
		then (handle.CFrame * BARREL_TIP).Position
		else root.CFrame:PointToWorldSpace(Ballistics.MUZZLE)
	if (aimPoint - muzzle):Dot(direction) < Ballistics.POINT_BLANK then
		muzzle = aimPoint - direction * Ballistics.POINT_BLANK
	end
	local velocity = Ballistics.launch(muzzle, aimPoint, gun.bulletSpeed, gun.bulletDrop)

	controllers.EffectsHud.bullet(muzzle, velocity, gun.bulletDrop, Ballistics.life(gun), character, gun.weight)
	-- The flash rides on the pistol and points down its barrel; before the arm
	-- is up it rides on the body and points along the shot.
	if handle and raised then
		controllers.EffectsHud.muzzleFlash((handle.CFrame * BARREL_TIP).Position, handle.CFrame.LookVector, handle)
	else
		controllers.EffectsHud.muzzleFlash(muzzle, velocity, root)
	end
	-- Burst Fire's shots say so: the server checks them as the signature.
	Net.send("FireRequest", origin, direction, nil, burst)
	if feel then
		controllers.Feel.onShot(gun.class)
	end
end

-- One shot of the long gun (key 2): `pellets` rays, each bent by the gun's
-- own spread (Tables.Guns hipSpread, aimSpread while aiming) around the
-- crosshair's ray. The tracers leave the gun's muzzle in the hand
-- (LongGunProp.tip), with the realistic flame and gunsmoke there. The
-- server gets the crosshair's ray and each pellet's direction, checks them
-- against the gun and flies the real pellets.
local function shootLong(character: Model, spec: any, signature: boolean, raised: boolean)
	local camera = Workspace.CurrentCamera
	local root = character:FindFirstChild("HumanoidRootPart")
	if camera == nil or root == nil or not root:IsA("BasePart") then
		return
	end
	local gun = spec.gun
	local feel = FeelTuning.style == "feel"
	local view = if feel then controllers.Feel.camera() else camera.CFrame
	local look = view.LookVector
	local aiming = character:GetAttribute("LongAiming") == true
	local spread = (if aiming then gun.aimSpread else gun.hipSpread) or 0
	local count = if signature then spec.signaturePellets else spec.pellets
	local weight = if signature and gun.signature.weight then gun.signature.weight else gun.weight

	local eye = view.Position
	local origin = eye + look * math.max(0, (root.Position - eye):Dot(look))

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local skip: { Instance } = { character }
	local effects = Workspace:FindFirstChild("Effects")
	if effects then
		table.insert(skip, effects)
	end
	local props = Workspace:FindFirstChild("LongGunProps")
	if props then
		table.insert(skip, props)
	end
	params.FilterDescendantsInstances = skip

	local tip = Movement.LongGunProp.tip(character)
	local muzzle = if tip and raised then tip.Position else root.CFrame:PointToWorldSpace(gun.muzzle or Ballistics.MUZZLE)
	local directions = {}
	local firstVelocity: Vector3? = nil
	for _ = 1, count do
		local direction = Ballistics.spread(look, spread, rng:NextNumber(), rng:NextNumber())
		table.insert(directions, direction)
		local seen = Workspace:Raycast(origin, direction * Ballistics.MAX_AIM, params)
		local aimPoint = if seen then seen.Position else origin + direction * Ballistics.MAX_AIM
		local from = muzzle
		if (aimPoint - from):Dot(direction) < Ballistics.POINT_BLANK then
			from = aimPoint - direction * Ballistics.POINT_BLANK
		end
		local velocity = Ballistics.launch(from, aimPoint, gun.bulletSpeed, gun.bulletDrop)
		firstVelocity = firstVelocity or velocity
		controllers.EffectsHud.bullet(from, velocity, gun.bulletDrop, Ballistics.life(gun), character, weight)
	end

	-- The flame down the barrel once the gun is up; before that along the shot.
	local size = if gun.class == "Shotgun" then 1.5 else 1
	if signature and count > spec.pellets then
		size *= 1.35
	end
	local along = if firstVelocity then firstVelocity.Unit else look
	local flame = if tip and raised then tip else CFrame.lookAt(muzzle, muzzle + along)
	controllers.EffectsHud.longShot(flame, size)

	Net.send("FireRequest", origin, look, directions, signature)
	if feel then
		controllers.Feel.onShot(gun.class)
	end
end

local lastLongFired: number? = nil
local lastSignature: number? = nil
local longDue: { { at: number, signature: boolean, raised: boolean } } = {}
local wasLongRaised = false

-- The long gun's shots, as the pistols' below: each press of fire at once
-- ("feel") or when the gun goes off in the shot clip ("backup"); the
-- signature's at each shot of its clip (the rifle's Lever Rush four times,
-- the shotgun's Both Barrels once, every pellet of both barrels).
local function updateLong(character: Model, now: number)
	local spec = Movement.LongGun.of(character)
	if spec == nil then
		table.clear(longDue)
		return
	end
	local feel = FeelTuning.style == "feel"
	local firedAt = Movement.LongGun.firedAt(character)
	if firedAt and firedAt ~= lastLongFired then
		lastLongFired = firedAt
		if now - firedAt < 0.3 then
			local at = if feel then firedAt else firedAt + spec.shotAt
			table.insert(longDue, { at = at, signature = false, raised = wasLongRaised or not feel })
		end
	end
	local sigAt = Movement.LongGun.signatureAt(character)
	if sigAt and sigAt ~= lastSignature then
		lastSignature = sigAt
		if now - sigAt < 0.3 then
			for i = 1, Movement.LongGun.signatureShotsPaid(character) do
				table.insert(longDue, { at = sigAt + spec.signatureShots[i], signature = true, raised = true })
			end
		end
	end
	for i = #longDue, 1, -1 do
		if now >= longDue[i].at then
			local shot = table.remove(longDue, i) :: { at: number, signature: boolean, raised: boolean }
			if Movement.LongGun.isOut(character) then
				shootLong(character, spec, shot.signature, shot.raised)
			end
		end
	end
	wasLongRaised = Movement.LongGun.isRaised(character, now)
end

local function update()
	local character = localPlayer.Character
	if character == nil then
		lastFired = nil
		lastBurst = nil
		wasRaised = false
		table.clear(due)
		lastLongFired = nil
		lastSignature = nil
		wasLongRaised = false
		table.clear(longDue)
		return
	end
	local now = time()
	updateLong(character, now)
	local firedAt = Movement.Gun.firedAt(character)
	if firedAt and firedAt ~= lastFired then
		lastFired = firedAt
		if now - firedAt < 0.3 then
			-- "feel": the first shot leaves now, on the frame the press is seen.
			-- "backup": when the pistol goes off in the clip.
			local feel = FeelTuning.style == "feel"
			local first = if feel then firedAt else firedAt + (Config.Gun.firstShotAt or 0)
			table.insert(due, { at = first, prop = "GunProp", raised = wasRaised or not feel, burst = false })
			if Config.Gun.secondShotAt then
				table.insert(due, { at = firedAt + Config.Gun.secondShotAt, prop = "GunPropLeft", raised = true, burst = false })
			end
		end
	end
	-- Burst Fire: the three fanned shots, each as the hand sweeps the hammer
	-- back in the clip. The pistol is in the hand, level at the hip, so the
	-- tracer leaves its own muzzle.
	local burstAt = Movement.Gun.burstAt(character)
	if burstAt and burstAt ~= lastBurst then
		lastBurst = burstAt
		if now - burstAt < 0.3 then
			for i = 1, Movement.Gun.burstShots(character) do
				table.insert(due, { at = burstAt + Config.BurstFire.shotsAt[i], prop = "GunProp", raised = true, burst = true })
			end
		end
	end
	for i = #due, 1, -1 do
		if now >= due[i].at then
			local shot = table.remove(due, i) :: Due
			-- Not once the pistols are away (a gun swap holsters them mid-burst).
			if Movement.Equip.isArmed(character) then
				shoot(character, shot.prop, shot.raised, shot.burst)
			end
		end
	end
	wasRaised = Movement.Gun.isRaised(character, now)
end

function WeaponController.start()
	RunService.RenderStepped:Connect(update)
end

return WeaponController
