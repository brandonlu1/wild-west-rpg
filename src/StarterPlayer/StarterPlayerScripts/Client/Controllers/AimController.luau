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
	  Mouse      locked to the centre of the screen while aiming, icon hidden
	  Crosshair  a small crosshair in the centre while aiming; shots go there
	  Zoom       caps how far the camera scrolls out (Config.Camera.maxZoom)
	  Pitch      every character with its guns up bends at the waist to follow
	             its AimPitch attribute, so the guns point up or down with the
	             camera. Purely visual: hits use fixed hitboxes.

	The shoulder offset is applied after Roblox's camera each frame. It does
	not move the camera's direction, only its position, so the default camera
	carries on from where it left off. Known gap: the offset is not checked
	against walls, so the camera can poke into a wall right behind you.

	To build:
	  [ ] Crosshair art and spread from the HUD layout (Interface page)
	  [ ] Real shots: raycast from the camera through the centre, then from the muzzle
	  [ ] Keep the shoulder camera out of walls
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
local mouseLocked = false
local crosshair: Frame? = nil
local pitchNow: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any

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

	gui.Parent = localPlayer:WaitForChild("PlayerGui")
	crosshair = root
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

	if aiming then
		UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
		UserInputService.MouseIconEnabled = false
		mouseLocked = true
	elseif mouseLocked then
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
		mouseLocked = false
	end

	if crosshair then
		crosshair.Visible = t > 0.5
	end
end

-- Bend each character with its guns up toward its AimPitch, after the
-- animations have been applied for the frame.
local function updatePitch(dt: number)
	local now = time()
	local ease = math.min(1, dt * 14)
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local upper = character and character:FindFirstChild("UpperTorso")
		local waist = upper and upper:FindFirstChild("Waist")
		if waist and (waist:IsA("Motor6D") or waist:IsA("AnimationConstraint")) then
			local raised = Movement.Gun.isRaised(character, now)
			local target = if raised then (character:GetAttribute("AimPitch") or 0) * Aim.pitchShare else 0
			local current = pitchNow[character] or 0
			current += (target - current) * ease
			pitchNow[character] = current
			if math.abs(current) > 0.05 then
				-- applied in the hips' frame, before the animated twist, so it bends about the facing direction
				waist.Transform = CFrame.Angles(math.rad(current), 0, 0) * waist.Transform
			end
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
	RunService.PreSimulation:Connect(updatePitch)
end

return AimController
