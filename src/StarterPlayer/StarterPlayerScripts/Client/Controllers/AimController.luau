--[[
	AimController (client)
	The aiming view, the way most Roblox gun games do it (The Wild West,
	Westbound, Jailbreak). Drawn on this device only; whether the character
	is aiming, and which way it faces, is decided in Shared.Movement inside
	the simulation (Gun and Facing).

	  Camera     while your character is aiming, the camera eases over the right
	             shoulder and closes in (Config.Aim), then eases back out
	  FOV        owns the camera's field of view: Config.BaseFov, minus the aim
	             zoom, plus MovementController's dash, roll and shot punches
	  Mouse      icon hidden while aiming. Holding the right mouse button already
	             makes Roblox's camera lock the mouse and turn with it, so this
	             leaves MouseBehavior alone (setting it too fought the camera
	             every frame and made aiming stutter, 2026-11-30)
	  Crosshair  a small crosshair in the centre while aiming; shots go there
	  Zoom       caps how far the camera scrolls out (Config.Camera.maxZoom)
	  Height     the camera comes down with a crouch or a slide (Humanoid.CameraOffset)
	  Style      a short label naming the camera style when it switches (V) and
	             once at spawn. In the anime "free" style nothing here moves the
	             camera, since the character never aims (Facing, Gun)

	The shoulder offset is applied after Roblox's camera each frame. It does
	not move the camera's direction, only its position, so the default camera
	carries on from where it left off. Known gap: the offset is not checked
	against walls, so the camera can poke into a wall right behind you.

	Aiming up and down: the guns stay level for now. An earlier version bent
	the waist by writing the joint's Transform every frame, but under Server
	Authority animation runs inside the fixed-step simulation, so the bend only
	landed on some frames and the upper body flickered. The way to do it is aim
	clips pointing up and down, blended by the camera's pitch inside
	Movement/Animate.

	To build:
	  [ ] Crosshair art and spread from the HUD layout (Interface page)
	  [ ] Real shots: raycast from the camera through the centre, then from the muzzle
	  [ ] Keep the shoulder camera out of walls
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

local controllers
local localPlayer = Players.LocalPlayer
local blend = 0 -- 0 is the normal camera, 1 is fully over the shoulder
local iconHidden = false
local cameraDrop = 0 -- how far the camera is lowered for a crouch or slide right now
local crosshair: Frame? = nil
local styleLabel: TextLabel? = nil
local styleShown: { character: Model?, free: boolean? } = {}
local styleHideAt = 0

local STYLE_TEXT = {
	[true] = "ANIME FREE CAMERA  ·  V to switch",
	[false] = "SHOULDER AIM CAMERA  ·  V to switch",
}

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
	root.Size = UDim2.fromOffset(28, 28)
	root.BackgroundTransparency = 1
	root.Visible = false
	root.Parent = gui

	local function bar(name: string, position: UDim2, size: UDim2)
		local frame = Instance.new("Frame")
		frame.Name = name
		frame.AnchorPoint = Vector2.new(0.5, 0.5)
		frame.Position = position
		frame.Size = size
		frame.BackgroundColor3 = Color3.fromRGB(245, 238, 225)
		frame.BorderSizePixel = 0
		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.fromRGB(30, 22, 16)
		stroke.Thickness = 1
		stroke.Transparency = 0.3
		stroke.Parent = frame
		frame.Parent = root
	end
	bar("Dot", UDim2.fromScale(0.5, 0.5), UDim2.fromOffset(2, 2))
	bar("Up", UDim2.new(0.5, 0, 0.5, -9), UDim2.fromOffset(2, 7))
	bar("Down", UDim2.new(0.5, 0, 0.5, 9), UDim2.fromOffset(2, 7))
	bar("Left", UDim2.new(0.5, -9, 0.5, 0), UDim2.fromOffset(7, 2))
	bar("Right", UDim2.new(0.5, 9, 0.5, 0), UDim2.fromOffset(7, 2))

	local label = Instance.new("TextLabel")
	label.Name = "CameraStyle"
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Position = UDim2.fromScale(0.5, 0.1)
	label.Size = UDim2.fromOffset(360, 30)
	label.BackgroundColor3 = Color3.fromRGB(60, 42, 30)
	label.BackgroundTransparency = 0.25
	label.TextColor3 = Color3.fromRGB(245, 232, 210)
	label.Font = Enum.Font.GothamBold
	label.TextSize = 15
	label.Visible = false
	label.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = label
	styleLabel = label

	gui.Parent = localPlayer:WaitForChild("PlayerGui")
	crosshair = root
end

-- Names the camera style for a moment whenever it changes (and once per spawn).
local function updateStyleLabel(character: Model?)
	if styleLabel == nil then
		return
	end
	if character then
		local free = Movement.Facing.isFree(character)
		if character ~= styleShown.character or free ~= styleShown.free then
			styleShown.character = character
			styleShown.free = free
			styleLabel.Text = STYLE_TEXT[free]
			styleLabel.Visible = true
			styleHideAt = os.clock() + 2.5
		end
	end
	if styleLabel.Visible and os.clock() >= styleHideAt then
		styleLabel.Visible = false
	end
end

local function updateCamera(dt: number)
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return
	end
	local character = localPlayer.Character
	local aiming = character ~= nil and character:GetAttribute("Aiming") == true

	local step = dt / Aim.blendSeconds
	blend = if aiming then math.min(1, blend + step) else math.max(0, blend - step)
	local t = smoothstep(blend)

	if t > 0 and camera.CameraType == Enum.CameraType.Custom then
		local cf = camera.CFrame
		local distance = (cf.Position - camera.Focus.Position).Magnitude
		if distance > Aim.firstPersonBelow then -- in first person the view is already down the sights
			local pullIn = math.max(0, distance - Aim.distance) * t
			local offset = Aim.shoulder * t
			camera.CFrame = cf * CFrame.new(offset.X, offset.Y, -pullIn)
		end
	end
	camera.FieldOfView = Config.BaseFov - Aim.zoom * t + controllers.MovementController.fovPunch()

	if aiming ~= iconHidden then
		iconHidden = aiming
		UserInputService.MouseIconEnabled = not aiming
	end

	if crosshair then
		crosshair.Visible = t > 0.5
	end
	updateStyleLabel(character)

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
	localPlayer.CameraMaxZoomDistance = Config.Camera.maxZoom
	task.spawn(makeCrosshair)
	RunService:BindToRenderStep("WildWestAimCamera", Enum.RenderPriority.Camera.Value + 1, updateCamera)
end

return AimController
