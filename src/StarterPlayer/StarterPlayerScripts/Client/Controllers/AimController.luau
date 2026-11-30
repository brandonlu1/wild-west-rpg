--[[
	AimController (client)
	The shooter camera, Fortnite style (user, 2026-11-30: "fortnite style when
	gun is drawn"). With the pistols out the camera always sits over the right
	shoulder, the mouse is locked to the centre and turns the camera, and a
	crosshair is always there. The character faces where the camera looks
	(Movement/Facing, inside the simulation), so the left button fires from
	the hip at the crosshair. Holding the right button is a light zoom: the
	camera closes in a little, the view narrows and the crosshair tightens.
	With bare hands it is Roblox's normal free camera.

	  Camera     over the right shoulder while armed (Config.Aim.shoulder) and
	             pulled in to a share of the player's own zoom (drawnScale, and
	             aimScale while aiming), never closer than Config.Camera.minZoom.
	             While aiming the shoulder offset shrinks with the view, so the
	             character stays put on screen. Kept out of walls the offset
	             would poke into
	  FOV        owns the camera's field of view: Config.BaseFov, minus the aim
	             zoom, plus MovementController's dash, roll and shot punches
	  Mouse      locked to the centre while armed (mouse devices only). Roblox's
	             camera locks the mouse itself while the right button is held
	             (LockCurrentPosition) and puts back what was there when it is let
	             go, so this sets LockCenter only while the mouse is free (Default)
	             and never overwrites the camera's own lock. Writing it every frame
	             regardless fought the camera and made aiming stutter (2026-11-30).
	             Each switch between the two locks still makes Roblox report a
	             false mouse jump; undoLockJump puts that turn back
	  Crosshair  shown while armed: a small dot and one thin ring (user,
	             2026-11-30: "more simple and elegant" than the old plus). The
	             ring is the shot spread (Config.Aim.hipSpread, aimSpread) drawn
	             at the current field of view, so it closes in as you aim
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

local Movement = require(ReplicatedStorage.Shared.Movement)

local Config = Movement.Config
local Aim = Config.Aim

local AimController = {}
AimController.Needs = { "MovementController" }

local DOT_SIZE = 4 -- crosshair centre dot, pixels
local RING_MIN = 10 -- smallest spread ring, pixels across
local INK = Color3.fromRGB(245, 238, 225) -- the crosshair itself
local SHADE = Color3.fromRGB(30, 22, 16) -- its faint dark rim, so it reads on sand and sky

local controllers
local localPlayer = Players.LocalPlayer
local drawnBlend = 0 -- 0 is the free camera, 1 is fully over the shoulder
local aimBlend = 0 -- 0 is from the hip, 1 is fully zoomed in
local iconHidden = false
local mouseLocked = false -- this module set LockCenter and hasn't let go yet
local cameraDrop = 0 -- how far the camera is lowered for a crouch or slide right now
local crosshair: Frame? = nil
local rings: { Frame } = {}
local wallParams = RaycastParams.new()
wallParams.FilterType = Enum.RaycastFilterType.Exclude
wallParams.RespectCanCollide = true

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
	root.Size = UDim2.fromOffset(0, 0) -- the dot and ring are centred on this point
	root.BackgroundTransparency = 1
	root.Visible = false
	root.Parent = gui

	-- A round frame centred on the root point, outlined by a stroke.
	local function circle(name: string, size: number, color: Color3, thickness: number, transparency: number): Frame
		local frame = Instance.new("Frame")
		frame.Name = name
		frame.AnchorPoint = Vector2.new(0.5, 0.5)
		frame.Position = UDim2.fromOffset(0, 0)
		frame.Size = UDim2.fromOffset(size, size)
		frame.BackgroundTransparency = 1
		frame.BorderSizePixel = 0
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.5, 0)
		corner.Parent = frame
		local stroke = Instance.new("UIStroke")
		stroke.Color = color
		stroke.Thickness = thickness
		stroke.Transparency = transparency
		stroke.Parent = frame
		frame.Parent = root
		return frame
	end

	-- The spread ring: a thin light circle over a faint dark one a little wider.
	table.insert(rings, circle("RingShade", RING_MIN, SHADE, 3, 0.75))
	table.insert(rings, circle("Ring", RING_MIN, INK, 1.5, 0.15))

	-- The centre dot, solid, with a soft dark edge.
	local dot = circle("Dot", DOT_SIZE, SHADE, 1, 0.5)
	dot.BackgroundColor3 = INK
	dot.BackgroundTransparency = 0

	gui.Parent = localPlayer:WaitForChild("PlayerGui")
	crosshair = root
end

-- Sizes the spread ring to `spread` degrees at the camera's field of view:
-- a shot can land anywhere inside it. Whole pixels, so it doesn't shimmer.
local function setCrosshairSpread(camera: Camera, spread: number)
	local halfHeight = camera.ViewportSize.Y / 2
	local radius = math.tan(math.rad(spread)) / math.tan(math.rad(camera.FieldOfView / 2)) * halfHeight
	local across = math.max(RING_MIN, math.floor(radius * 2 + 0.5))
	for _, ring in rings do
		ring.Size = UDim2.fromOffset(across, across)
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
-- reachable from scripts), so for a moment after any switch, a frame with a
-- jump that big has its turn put back.
local LOCK_SETTLE = 0.15 -- seconds after a mouse lock switch in which a jump is undone
local JUMP_PIXELS = 20 -- one frame's mouse movement this big, then, is the false jump
local lastBehavior: Enum.MouseBehavior? = nil
local settleUntil = 0
local lastLook: Vector3? = nil

-- Runs first each frame, right after Roblox's camera. Returns the jump it
-- undid, if any (for the diagnostics).
local function undoLockJump(camera: Camera): Vector2?
	local behavior = UserInputService.MouseBehavior
	local now = os.clock()
	if behavior ~= lastBehavior then
		lastBehavior = behavior
		settleUntil = now + LOCK_SETTLE
	end
	local undone: Vector2? = nil
	if lastLook and now < settleUntil and camera.CameraType == Enum.CameraType.Custom then
		local delta = UserInputService:GetMouseDelta()
		if delta.Magnitude >= JUMP_PIXELS then
			-- Roblox's camera reads its direction back from camera.CFrame next
			-- frame, so putting the direction back here undoes the turn for good.
			local focus = camera.Focus.Position
			local distance = (camera.CFrame.Position - focus).Magnitude
			camera.CFrame = CFrame.lookAlong(focus - lastLook * distance, lastLook)
			undone = delta
		end
	end
	lastLook = camera.CFrame.LookVector
	return undone
end

-- TEMPORARY camera diagnostics (2026-11-30, "the camera moves up when I aim
-- and unaim"). Prints "[CamDiag]" lines to the Output for 1.2 s after each
-- aim start or stop. Remove once the cause is found.
local CAM_DIAG = true
local diagUntil = 0
local diagNext = 0
local diagWasAiming: boolean? = nil
local diagStep: { [string]: any } = {}

local function camDiag(camera: Camera, character: Model?, aiming: boolean, drawn: number, zoomed: number)
	if not CAM_DIAG or character == nil then
		return
	end
	local now = os.clock()
	if aiming ~= diagWasAiming then
		diagWasAiming = aiming
		diagUntil = now + 1.2
		diagNext = 0
		print(`[CamDiag] ---- aiming {aiming} ----`)
	end
	if now > diagUntil or now < diagNext then
		return
	end
	diagNext = now + 0.1
	local focus = camera.Focus.Position
	local final = camera.CFrame
	local head = character:FindFirstChild("Head") :: BasePart?
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local headScreen = head and camera:WorldToViewportPoint(head.Position) or Vector3.zero
	local focusScreen = camera:WorldToViewportPoint(focus)
	local module: CFrame = diagStep.module or final
	local delta = UserInputService:GetMouseDelta()
	print(string.format(
		"[CamDiag] drawn=%.2f zoomed=%.2f | pitch mod=%.2f fin=%.2f | camY-focusY mod=%.3f fin=%.3f | focusY=%.3f rootY=%.3f headY=%.3f | dist=%.3f reach=%.3f pull=%.3f off=(%.3f,%.3f) | headScr=(%.0f,%.0f) focusScr=(%.0f,%.0f) vp=(%.0f,%.0f) fov=%.1f | mb=%s md=(%.1f,%.1f) camOff=%.2f",
		drawn, zoomed,
		math.deg(math.asin(math.clamp(module.LookVector.Y, -1, 1))), math.deg(math.asin(math.clamp(final.LookVector.Y, -1, 1))),
		module.Position.Y - focus.Y, final.Position.Y - focus.Y,
		focus.Y, root and root.Position.Y or 0, head and head.Position.Y or 0,
		diagStep.distance or 0, diagStep.reach or 0, diagStep.pullIn or 0,
		diagStep.offX or 0, diagStep.offY or 0,
		headScreen.X, headScreen.Y, focusScreen.X, focusScreen.Y,
		camera.ViewportSize.X, camera.ViewportSize.Y, camera.FieldOfView,
		UserInputService.MouseBehavior.Name, delta.X, delta.Y,
		humanoid and humanoid.CameraOffset.Y or 0
	))
end

local function updateCamera(dt: number)
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return
	end
	local undone = undoLockJump(camera)
	if CAM_DIAG and undone then
		print(string.format("[CamDiag] undid a mouse-lock jump of (%.0f,%.0f), mb=%s", undone.X, undone.Y, UserInputService.MouseBehavior.Name))
	end

	local character = localPlayer.Character
	local armed = character ~= nil and Movement.Equip.isArmed(character)
	local aiming = armed and character ~= nil and character:GetAttribute("Aiming") == true

	local step = dt / Aim.blendSeconds
	drawnBlend = if armed then math.min(1, drawnBlend + step) else math.max(0, drawnBlend - step)
	aimBlend = if aiming then math.min(1, aimBlend + step) else math.max(0, aimBlend - step)
	local drawn = smoothstep(drawnBlend)
	local zoomed = smoothstep(aimBlend)

	local fov = Config.BaseFov - Aim.zoom * zoomed
	if drawn > 0 and camera.CameraType == Enum.CameraType.Custom then
		local cf = camera.CFrame
		local distance = (cf.Position - camera.Focus.Position).Magnitude
		local hipReach = math.max(Config.Camera.minZoom, distance * Aim.drawnScale)
		local scale = Aim.drawnScale + (Aim.aimScale - Aim.drawnScale) * zoomed
		local reach = math.max(Config.Camera.minZoom, distance * scale)
		local pullIn = math.max(0, distance - reach) * drawn
		-- Aiming zooms in on the crosshair at the centre of the screen, and the
		-- character sits off to the lower left of it (the shoulder offset). A
		-- fixed offset would slide the character down and left as the view
		-- narrows, which looks like the camera rising (user, 2026-11-30). So
		-- the offset shrinks with how much the camera takes in (distance times
		-- the FOV's spread) and the character keeps its place on screen.
		local framing = (reach * math.tan(math.rad(fov / 2)))
			/ (hipReach * math.tan(math.rad(Config.BaseFov / 2)))
		local offset = Aim.shoulder * drawn * framing
		camera.CFrame = keepOutOfWalls(cf.Position, cf * CFrame.new(offset.X, offset.Y, -pullIn))
		if CAM_DIAG then
			diagStep.module = cf
			diagStep.distance = distance
			diagStep.reach = reach
			diagStep.pullIn = pullIn
			diagStep.offX = offset.X
			diagStep.offY = offset.Y
		end
	elseif CAM_DIAG then
		table.clear(diagStep)
	end
	camera.FieldOfView = fov + controllers.MovementController.fovPunch()
	camDiag(camera, character, aiming, drawn, zoomed)

	updateMouse(armed)

	if crosshair then
		crosshair.Visible = drawn > 0.5
		if crosshair.Visible then
			setCrosshairSpread(camera, Aim.hipSpread + (Aim.aimSpread - Aim.hipSpread) * zoomed)
		end
	end

	-- The camera comes down with a crouch or a slide.
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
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
	task.spawn(makeCrosshair)
	RunService:BindToRenderStep("WildWestAimCamera", Enum.RenderPriority.Camera.Value + 1, updateCamera)
end

return AimController
