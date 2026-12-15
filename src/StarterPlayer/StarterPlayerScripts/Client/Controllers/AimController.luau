--[[
	AimController (client)
	The shooter camera, Fortnite style (user, 2026-11-30: "fortnite style when
	gun is drawn"). With the pistols out the camera always sits over the right
	shoulder, the mouse is locked to the centre and turns the camera, and a
	crosshair is always there. The character faces where the camera looks
	(Movement/Facing, inside the simulation), so the left button fires from
	the hip at the crosshair. Holding the right button is a light zoom: the
	camera closes in a little, the view narrows and the crosshair tightens.
	With bare hands it is Roblox's normal free camera, and so it is for the
	length of a Brand (the ultimate, Q), pistols out or not: the view eases to
	the regular one, then back over the shoulder when the Brand ends. For the
	Brand the camera also eases back to Config.BrandLook.cameraDistance, so the
	whole wind dome is in view, and back in after (user, 2026-12-01).

	  Camera     over the right shoulder while armed (Config.Aim.shoulder) and
	             pulled in to a share of the player's own zoom (drawnScale, and
	             aimScale while aiming), never closer than Config.Camera.minZoom.
	             While aiming the shoulder offset shrinks with the view, so the
	             character stays put on screen. Kept out of walls the offset
	             would poke into
	  FOV        owns the camera's field of view: Config.BaseFov, minus the aim
	             zoom and the spyglass's (ToolController.lensZoom), plus
	             MovementController's dash, roll and shot punches
	  Mouse      locked to the centre while armed (mouse devices only). Roblox's
	             camera locks the mouse itself while the right button is held
	             (LockCurrentPosition) and puts back what was there when it is let
	             go, so this sets LockCenter only while the mouse is free (Default)
	             and never overwrites the camera's own lock. Writing it every frame
	             regardless fought the camera and made aiming stutter (2026-11-30).
	             Each switch between the two locks still makes Roblox report a
	             false mouse jump; undoLockJump puts that turn back
	  Crosshair  shown while armed: four short ticks around a gap, no centre
	             dot, each with a flat drop shadow (user, 2026-11-30, picked from
	             five drawn options after the dot and ring "looks ugly"). The gap
	             is the shot spread (Config.Aim.hipSpread, aimSpread) drawn at the
	             current field of view, so it closes up as you aim
	  Spread     shotSpread: the gun's spread after Focus (Movement/CharacterScales)
	             and, for an aimed shot, Steady Aim (Progression/SteadyAim). The
	             ring and WeaponController's shots both use it
	  Zoom       Config.Camera.minZoom to maxZoom. The minimum keeps the camera
	             out of first person, which the game doesn't have (user, 2026-11-30)
	  Height     the camera comes down with a crouch or a slide (Humanoid.CameraOffset)

	The shoulder offset is applied after Roblox's camera each frame. It moves
	only the camera's position, not its direction, so the default camera
	carries on from where it left off.

	Aiming up and down: the guns stay level for now. An earlier version bent
	the waist by writing the joint's Transform every frame, but under Server
	Authority animation runs inside the fixed-step simulation, so the bend only
	landed on some frames and the upper body flickered. The way to do it is aim
	clips pointing up and down, blended by the camera's pitch inside
	Movement/Animate.

	To build:
	  [ ] Crosshair art from the HUD layout (Interface page)
	  [ ] Real shots: raycast from the camera through the centre, then from the
	      muzzle, inside the spread (Config.Aim.hipSpread / aimSpread)
	  [ ] Shoulder swap (left side) for corners on the left
	  [ ] Aim up and down (blended aim clips, see above)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Augments = require(ReplicatedStorage.Shared.Progression.Augments)
local CharacterScales = require(ReplicatedStorage.Shared.Movement.CharacterScales)
local Movement = require(ReplicatedStorage.Shared.Movement)
local SteadyAim = require(ReplicatedStorage.Shared.Progression.SteadyAim)

local Config = Movement.Config
local Aim = Config.Aim
local BrandLook = Config.BrandLook

local AimController = {}
AimController.Needs = { "MovementController", "ToolController" }

local TICK_LENGTH = 6 -- crosshair tick, pixels
local TICK_WIDTH = 2
local GAP_MIN = 3 -- the ticks never come closer to the centre than this, pixels
local INK = Color3.fromRGB(245, 238, 225) -- the crosshair itself
local SHADE = Color3.fromRGB(30, 22, 16) -- its flat drop shadow, so it reads on sand and sky
local SHADE_TRANSPARENCY = 0.45
local SHADOW_OFFSET = 1 -- pixels down and right

local controllers
local localPlayer = Players.LocalPlayer
local drawnBlend = 0 -- 0 is the free camera, 1 is fully over the shoulder
local aimBlend = 0 -- 0 is from the hip, 1 is fully zoomed in
local brandBlend = 0 -- 0 is the player's own zoom, 1 is pulled back for a Brand
local iconHidden = false
local mouseLocked = false -- this module set LockCenter and hasn't let go yet
local cameraDrop = 0 -- how far the camera is lowered for a crouch or slide right now
local steadySlotted = false -- Steady Aim is in an open loadout slot (the Augments attribute)
local steadyFor = 0 -- seconds held still while aiming, with Steady Aim slotted
local crosshair: Frame? = nil
local ticks: { { frame: Frame, dir: Vector2 } } = {}
local wallParams = RaycastParams.new()
wallParams.FilterType = Enum.RaycastFilterType.Exclude
wallParams.RespectCanCollide = true

-- The zoom and spread of whatever gun is out (the pistols': Config.Aim), and
-- the bullets a shot fires. The last one stays while the view eases back out
-- after a holster.
type Look = { zoom: number, aimScale: number, hipSpread: number, aimSpread: number, pellets: number }
AimController.PISTOL_PELLETS = 1 -- a pistol shot is one ray (WeaponController.shoot)
local PISTOL_LOOK: Look = {
	zoom = Aim.zoom,
	aimScale = Aim.aimScale,
	hipSpread = Aim.hipSpread,
	aimSpread = Aim.aimSpread,
	pellets = AimController.PISTOL_PELLETS,
}
local look: Look = PISTOL_LOOK
local longLooks: { [string]: Look } = {} -- one per long gun, built once, so the camera step allocates nothing

local function longLook(long: any): Look
	local made = longLooks[long.key]
	if made == nil then
		local gun = long.gun
		made = {
			zoom = gun.aimZoom or Aim.zoom,
			aimScale = gun.aimScale or Aim.aimScale,
			hipSpread = gun.hipSpread or Aim.hipSpread,
			aimSpread = gun.aimSpread or Aim.aimSpread,
			pellets = long.pellets,
		}
		longLooks[long.key] = made
	end
	return made
end

local function smoothstep(x: number): number
	return x * x * (3 - 2 * x)
end

local function makeCrosshair()
	local gui = Instance.new("ScreenGui")
	gui.Name = "Crosshair"
	gui.IgnoreGuiInset = true -- otherwise the centre is off by the top bar
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 5

	local root = Instance.new("Frame")
	root.Name = "Root"
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Position = UDim2.fromScale(0.5, 0.5)
	root.Size = UDim2.fromOffset(0, 0) -- the ticks are placed around this point
	root.BackgroundTransparency = 1
	root.Visible = false
	root.Parent = gui

	-- Four ticks around the aim point (up, down, left, right), each a solid
	-- bar over its flat drop shadow. setCrosshairSpread moves them in and out.
	for _, dir in { Vector2.new(0, -1), Vector2.new(0, 1), Vector2.new(-1, 0), Vector2.new(1, 0) } do
		local mark = Instance.new("Frame")
		mark.Name = "Tick"
		mark.AnchorPoint = Vector2.new(0.5, 0.5)
		mark.Size = if dir.X == 0
			then UDim2.fromOffset(TICK_WIDTH, TICK_LENGTH)
			else UDim2.fromOffset(TICK_LENGTH, TICK_WIDTH)
		mark.BackgroundTransparency = 1
		mark.Parent = root
		for i, spec in { { SHADE, SHADE_TRANSPARENCY, SHADOW_OFFSET }, { INK, 0, 0 } } do
			local part = Instance.new("Frame")
			part.Name = if i == 1 then "Shadow" else "Ink"
			part.Size = UDim2.fromScale(1, 1)
			part.Position = UDim2.fromOffset(spec[3], spec[3])
			part.BackgroundColor3 = spec[1]
			part.BackgroundTransparency = spec[2]
			part.BorderSizePixel = 0
			part.ZIndex = i
			part.Parent = mark
		end
		table.insert(ticks, { frame = mark, dir = dir })
	end

	gui.Parent = localPlayer:WaitForChild("PlayerGui")
	crosshair = root
end

-- Opens the ticks to `spread` degrees at the camera's field of view: their
-- inner ends sit on the circle a shot can land inside. Whole pixels, so they
-- don't shimmer.
local function setCrosshairSpread(camera: Camera, spread: number)
	local halfHeight = camera.ViewportSize.Y / 2
	local radius = math.tan(math.rad(spread)) / math.tan(math.rad(camera.FieldOfView / 2)) * halfHeight
	local reach = math.max(GAP_MIN, math.floor(radius + 0.5)) + TICK_LENGTH / 2
	for _, mark in ticks do
		mark.frame.Position = UDim2.fromOffset(mark.dir.X * reach, mark.dir.Y * reach)
	end
end

-- Locks the mouse to the centre while armed, without fighting Roblox's
-- camera (see Mouse in the header).
local function updateMouse(armed: boolean)
	if not UserInputService.MouseEnabled then
		return
	end
	local behavior = UserInputService.MouseBehavior
	if armed then
		if behavior == Enum.MouseBehavior.Default then
			UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
			mouseLocked = true
		end
	elseif mouseLocked then
		mouseLocked = false
		if behavior == Enum.MouseBehavior.LockCenter then
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		end
	end
	if armed ~= iconHidden then
		iconHidden = armed
		UserInputService.MouseIconEnabled = not armed
	end
end

-- Roblox's camera already keeps itself out of walls; the shoulder offset
-- then moves it sideways, which can put it inside one. Stops it short.
local function keepOutOfWalls(from: Vector3, wanted: CFrame): CFrame
	local move = wanted.Position - from
	if move.Magnitude < 1e-3 then
		return wanted
	end
	local ignore = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	wallParams.FilterDescendantsInstances = ignore
	local hit = Workspace:Raycast(from, move, wallParams)
	if hit == nil then
		return wanted
	end
	local reach = math.max(0, hit.Distance - Aim.wallGap)
	return CFrame.new(from + move.Unit * reach) * wanted.Rotation
end

-- Every switch between LockCenter (ours, while armed) and LockCurrentPosition
-- (Roblox's camera, while the right button is held) makes Roblox report one
-- false mouse jump, about 42 pixels upward in Studio, and the camera turns
-- with it. Measured 2026-11-30: 15 to 40 degrees of upward tilt per aim or
-- unaim, so the view climbed with every aim (user: "the camera moved up").
-- Roblox's camera can't be told to keep LockCenter (its module is not
-- reachable from scripts), so the first frame after a switch that shows the
-- jump has its turn put back. The jump is nearly straight up (measured
-- (-2,-40) to (-3,-43) in play); a real flick that size rarely is, so a
-- sideways or diagonal move just after a switch passes through.
local LOCK_SETTLE = 0.15 -- seconds after a mouse lock switch in which the jump is looked for
local JUMP_PIXELS = 20 -- vertical pixels in one frame that count as the jump
local JUMP_SLANT = 0.25 -- most sideways pixels per vertical pixel the jump has
local lastBehavior: Enum.MouseBehavior? = nil
local settleUntil = 0
local lastLook: Vector3? = nil

-- Runs first each frame, right after Roblox's camera.
local function undoLockJump(camera: Camera)
	local behavior = UserInputService.MouseBehavior
	local now = os.clock()
	if behavior ~= lastBehavior then
		lastBehavior = behavior
		settleUntil = now + LOCK_SETTLE
	end
	if lastLook and now < settleUntil and camera.CameraType == Enum.CameraType.Custom then
		local delta = UserInputService:GetMouseDelta()
		if math.abs(delta.Y) >= JUMP_PIXELS and math.abs(delta.X) <= math.abs(delta.Y) * JUMP_SLANT then
			-- Roblox's camera reads its direction back from camera.CFrame next
			-- frame, so putting the direction back here undoes the turn for good.
			local focus = camera.Focus.Position
			local distance = (camera.CFrame.Position - focus).Magnitude
			camera.CFrame = CFrame.lookAlong(focus - lastLook * distance, lastLook)
			settleUntil = 0 -- one jump per switch
		end
	end
	lastLook = camera.CFrame.LookVector
end

-- Degrees of spread for the local player's shot of `pellets` bullets: the
-- gun's `degrees` after Focus, then Steady Aim if the shot is `aimed` (the
-- shot's own word: steadyFor may still hold the last frame's aim).
function AimController.shotSpread(degrees: number, pellets: number, aimed: boolean): number
	local steady = if aimed and SteadyAim.applies(pellets) then SteadyAim.share(steadyFor) else 1
	return CharacterScales.spread(localPlayer.Character, degrees) * steady
end

local function updateCamera(dt: number)
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return
	end
	undoLockJump(camera)

	local character = localPlayer.Character
	-- The long gun (key 2) brings the same camera as the pistols, with its
	-- own aim zoom and spread (Tables.Guns: aimZoom, aimScale, hipSpread,
	-- aimSpread); the pistols keep Config.Aim's.
	local long = if character and Movement.LongGun.isOut(character) then Movement.LongGun.of(character) else nil
	local armed = character ~= nil and (Movement.Equip.isArmed(character) or long ~= nil)
	-- A talk gives the cursor back for its buttons and hides the crosshair. The over-the-shoulder
	-- framing stays set under the talk's camera, so the view it hands back to doesn't jump.
	local talking = character ~= nil and Movement.Talk.isOn(character)
	if long then
		look = longLook(long)
	elseif character and Movement.Equip.isArmed(character) then
		look = PISTOL_LOOK
	end
	-- During a Brand (the ultimate) the view is the regular one: centred
	-- behind the character at the player's own zoom, no crosshair. It eases
	-- out as the Brand starts and back over the shoulder as it ends (user,
	-- 2026-11-30). Only the view changes: the mouse stays locked if it was,
	-- so it keeps turning the camera and nothing has to be re-locked after.
	local shooting = armed and character ~= nil and not Movement.Brand.isActive(character, time())
	local aiming = shooting
		and character ~= nil
		and (character:GetAttribute("Aiming") == true or (long ~= nil and character:GetAttribute("LongAiming") == true))
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")

	-- Steady Aim: the still time restarts at once on a step, a jump or the gun coming down.
	local root = humanoid and humanoid.RootPart
	local steadying = steadySlotted
		and aiming
		and root ~= nil
		and SteadyAim.isStill(root.AssemblyLinearVelocity, humanoid.FloorMaterial ~= Enum.Material.Air)
	steadyFor = if steadying then math.min(steadyFor + dt, SteadyAim.SETTLE_SECONDS) else 0

	local step = dt / Aim.blendSeconds
	drawnBlend = if shooting then math.min(1, drawnBlend + step) else math.max(0, drawnBlend - step)
	aimBlend = if aiming then math.min(1, aimBlend + step) else math.max(0, aimBlend - step)
	local drawn = smoothstep(drawnBlend)
	local zoomed = smoothstep(aimBlend)

	local fov = Config.BaseFov - look.zoom * zoomed
	if drawn > 0 and camera.CameraType == Enum.CameraType.Custom then
		local cf = camera.CFrame
		local distance = (cf.Position - camera.Focus.Position).Magnitude
		local hipReach = math.max(Config.Camera.minZoom, distance * Aim.drawnScale)
		local scale = Aim.drawnScale + (look.aimScale - Aim.drawnScale) * zoomed
		local reach = math.max(Config.Camera.minZoom, distance * scale)
		local pullIn = math.max(0, distance - reach) * drawn
		-- Aiming zooms in on the crosshair at the centre of the screen, and the
		-- character sits off to the lower left of it (the shoulder offset). A
		-- fixed offset would slide the character down and left as the view
		-- narrows. So the offset shrinks with how much the camera takes in
		-- (distance times the FOV's spread) and the character keeps its place
		-- on screen.
		local framing = (reach * math.tan(math.rad(fov / 2)))
			/ (hipReach * math.tan(math.rad(Config.BaseFov / 2)))
		local offset = Aim.shoulder * drawn * framing
		camera.CFrame = keepOutOfWalls(cf.Position, cf * CFrame.new(offset.X, offset.Y, -pullIn))
	end

	-- A Brand pulls the camera back so the whole effect is in view. Like the
	-- pull-in above, it is laid over Roblox's camera each frame (which puts
	-- itself back at the player's zoom next frame), so the player's own zoom
	-- is untouched and comes back by itself.
	local branding = character ~= nil and Movement.Brand.isActive(character, time())
	local brandStep = dt / BrandLook.cameraSeconds
	brandBlend = if branding then math.min(1, brandBlend + brandStep) else math.max(0, brandBlend - brandStep)
	local pulled = smoothstep(brandBlend)
	if pulled > 0 and camera.CameraType == Enum.CameraType.Custom then
		local cf = camera.CFrame
		local distance = (cf.Position - camera.Focus.Position).Magnitude
		-- A Brand may set its own (Deadeye: closer, looking down its beam).
		local brand = character and Movement.Brand.of(character)
		local goal = (brand and brand.cameraDistance) or BrandLook.cameraDistance
		local back = math.max(0, goal - distance) * pulled
		camera.CFrame = keepOutOfWalls(cf.Position, cf * CFrame.new(0, 0, back))
	end
	camera.FieldOfView = fov - controllers.ToolController.lensZoom() + controllers.MovementController.fovPunch()

	updateMouse(armed and not talking)

	if crosshair then
		crosshair.Visible = drawn > 0.5 and not talking
		if crosshair.Visible then
			-- the ring shows the real spread, the same one the shots get
			setCrosshairSpread(camera, AimController.shotSpread(look.hipSpread + (look.aimSpread - look.hipSpread) * zoomed, look.pellets, aiming))
		end
	end

	-- The camera comes down with a crouch or a slide.
	if character and humanoid then
		local target = if Movement.Crouch.isSliding(character)
			then Config.Slide.cameraDrop
			elseif Movement.Crouch.isCrouched(character) then Config.Crouch.cameraDrop
			else 0
		cameraDrop += (target - cameraDrop) * math.min(1, dt * 10)
		if math.abs(target - cameraDrop) < 0.005 then
			cameraDrop = target
		end
		local offset = Vector3.new(0, -cameraDrop, 0)
		if humanoid.CameraOffset ~= offset then
			humanoid.CameraOffset = offset
		end
	end
end

function AimController.init(registry)
	controllers = registry
end

function AimController.start()
	localPlayer.CameraMinZoomDistance = Config.Camera.minZoom
	localPlayer.CameraMaxZoomDistance = Config.Camera.maxZoom
	local function readAugments()
		steadySlotted = Augments.has(localPlayer, SteadyAim.ID)
	end
	localPlayer:GetAttributeChangedSignal(Augments.ATTRIBUTE):Connect(readAugments)
	readAugments()
	task.spawn(makeCrosshair)
	RunService:BindToRenderStep("WildWestAimCamera", Enum.RenderPriority.Camera.Value + 1, updateCamera)
end

return AimController
