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
	             Kept out of walls the offset would poke into
	  FOV        owns the camera's field of view: Config.BaseFov, minus the aim
	             zoom, plus MovementController's dash, roll and shot punches
	  Mouse      locked to the centre while armed (mouse devices only). Roblox's
	             camera locks the mouse itself while the right button is held
	             (LockCurrentPosition) and puts back what was there when it is let
	             go, so this sets LockCenter only while the mouse is free (Default)
	             and never overwrites the camera's own lock. Writing it every frame
	             regardless fought the camera and made aiming stutter (2026-11-30)
	  Crosshair  shown while armed. The gap between its bars is the shot spread
	             (Config.Aim.hipSpread, aimSpread) drawn at the current field of
	             view, so it closes up as you aim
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

local BAR_LENGTH = 7 -- crosshair bar, pixels
local BAR_WIDTH = 2

local controllers
local localPlayer = Players.LocalPlayer
local drawnBlend = 0 -- 0 is the free camera, 1 is fully over the shoulder
local aimBlend = 0 -- 0 is from the hip, 1 is fully zoomed in
local iconHidden = false
local mouseLocked = false -- this module set LockCenter and hasn't let go yet
local cameraDrop = 0 -- how far the camera is lowered for a crouch or slide right now
local crosshair: Frame? = nil
local bars: { [string]: Frame } = {}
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
	root.Size = UDim2.fromOffset(0, 0) -- the bars are placed around this point
	root.BackgroundTransparency = 1
	root.Visible = false
	root.Parent = gui

	local function bar(name: string, size: UDim2)
		local frame = Instance.new("Frame")
		frame.Name = name
		frame.AnchorPoint = Vector2.new(0.5, 0.5)
		frame.Position = UDim2.fromOffset(0, 0)
		frame.Size = size
		frame.BackgroundColor3 = Color3.fromRGB(245, 238, 225)
		frame.BorderSizePixel = 0
		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.fromRGB(30, 22, 16)
		stroke.Thickness = 1
		stroke.Transparency = 0.3
		stroke.Parent = frame
		frame.Parent = root
		bars[name] = frame
	end
	bar("Dot", UDim2.fromOffset(BAR_WIDTH, BAR_WIDTH))
	bar("Up", UDim2.fromOffset(BAR_WIDTH, BAR_LENGTH))
	bar("Down", UDim2.fromOffset(BAR_WIDTH, BAR_LENGTH))
	bar("Left", UDim2.fromOffset(BAR_LENGTH, BAR_WIDTH))
	bar("Right", UDim2.fromOffset(BAR_LENGTH, BAR_WIDTH))

	gui.Parent = localPlayer:WaitForChild("PlayerGui")
	crosshair = root
end

-- Spreads the crosshair's bars to show `spread` degrees at the camera's
-- field of view: a shot can land anywhere inside the gap.
local function setCrosshairSpread(camera: Camera, spread: number)
	local halfHeight = camera.ViewportSize.Y / 2
	local gap = math.tan(math.rad(spread)) / math.tan(math.rad(camera.FieldOfView / 2)) * halfHeight
	local offset = math.max(3, gap) + BAR_LENGTH / 2
	if bars.Up then
		bars.Up.Position = UDim2.fromOffset(0, -offset)
		bars.Down.Position = UDim2.fromOffset(0, offset)
		bars.Left.Position = UDim2.fromOffset(-offset, 0)
		bars.Right.Position = UDim2.fromOffset(offset, 0)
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

local function updateCamera(dt: number)
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return
	end
	local character = localPlayer.Character
	local armed = character ~= nil and Movement.Equip.isArmed(character)
	local aiming = armed and character ~= nil and character:GetAttribute("Aiming") == true

	local step = dt / Aim.blendSeconds
	drawnBlend = if armed then math.min(1, drawnBlend + step) else math.max(0, drawnBlend - step)
	aimBlend = if aiming then math.min(1, aimBlend + step) else math.max(0, aimBlend - step)
	local drawn = smoothstep(drawnBlend)
	local zoomed = smoothstep(aimBlend)

	if drawn > 0 and camera.CameraType == Enum.CameraType.Custom then
		local cf = camera.CFrame
		local distance = (cf.Position - camera.Focus.Position).Magnitude
		local scale = Aim.drawnScale + (Aim.aimScale - Aim.drawnScale) * zoomed
		local reach = math.max(Config.Camera.minZoom, distance * scale)
		local pullIn = math.max(0, distance - reach) * drawn
		local offset = Aim.shoulder * drawn
		camera.CFrame = keepOutOfWalls(cf.Position, cf * CFrame.new(offset.X, offset.Y, -pullIn))
	end
	camera.FieldOfView = Config.BaseFov - Aim.zoom * zoomed + controllers.MovementController.fovPunch()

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
