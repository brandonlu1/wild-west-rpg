--[[
	MovementController (client)
	The looks of movement, drawn on this device only. The movement itself
	(dash push and clip choice) runs in Shared.Movement inside the simulation.

	  Dust      a puff at the feet whenever any character starts a dash
	  FOV punch a quick widen-and-return when you dash
	  Button    an on-screen dash button on touch devices, wired into the
	            Dash input action's Touch binding

	A dash is noticed by its DashStart attribute changing. If the server rolls
	a predicted dash back, the puff has already played; it's small enough not
	to matter.

	To build:
	  [ ] Drawn dust flipbook and speed lines (Anime look page) instead of the stock smoke
	  [ ] Dash button art and placement from the HUD layout (Interface page)
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Movement = require(ReplicatedStorage.Shared.Movement)

local Config = Movement.Config
local Look = Config.DashLook

local MovementController = {}

local localPlayer = Players.LocalPlayer
local lastDashSeen: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any

local punchStartedAt: number? = nil
local baseFov = 70

local function feetPosition(character: Model): Vector3?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if humanoid == nil or root == nil then
		return nil
	end
	return root.Position - Vector3.new(0, humanoid.HipHeight + root.Size.Y / 2, 0)
end

local function puffDust(character: Model)
	local feet = feetPosition(character)
	if feet == nil then
		return
	end
	local attachment = Instance.new("Attachment")
	attachment.WorldPosition = feet
	local dust = Instance.new("ParticleEmitter")
	dust.Texture = "rbxasset://textures/particles/smoke_main.dds"
	dust.Color = ColorSequence.new(Color3.fromRGB(196, 168, 128))
	dust.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(1, 1),
	})
	dust.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(1, 3),
	})
	dust.Lifetime = NumberRange.new(0.35, 0.6)
	dust.Speed = NumberRange.new(4, 9)
	dust.SpreadAngle = Vector2.new(80, 15)
	dust.EmissionDirection = Enum.NormalId.Top
	dust.Drag = 6
	dust.Rate = 0
	dust.Parent = attachment
	attachment.Parent = Workspace.Terrain
	dust:Emit(Look.dustCount)
	Debris:AddItem(attachment, 1)
end

local function startFovPunch()
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return
	end
	if punchStartedAt == nil then
		baseFov = camera.FieldOfView
	end
	punchStartedAt = os.clock()
end

local function updateFovPunch()
	if punchStartedAt == nil then
		return
	end
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return
	end
	local t = (os.clock() - punchStartedAt) / Look.fovSeconds
	if t >= 1 then
		camera.FieldOfView = baseFov
		punchStartedAt = nil
	else
		camera.FieldOfView = baseFov + Look.fovPunch * math.sin(math.pi * t)
	end
end

local function watchDashes()
	local now = time()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character then
			local started = Movement.Dash.startedAt(character)
			if started and started ~= lastDashSeen[character] then
				lastDashSeen[character] = started
				if now - started < 0.3 then
					puffDust(character)
					if player == localPlayer then
						startFovPunch()
					end
				end
			end
		end
	end
end

local function makeTouchButton()
	if not UserInputService.TouchEnabled then
		return
	end
	local action = Movement.Inputs.waitForDash(localPlayer, 30)
	local binding = action and action:FindFirstChild("Touch")
	if binding == nil or not binding:IsA("InputBinding") then
		return
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "MovementTouch"
	gui.ResetOnSpawn = false

	local button = Instance.new("TextButton")
	button.Name = "DashButton"
	button.AnchorPoint = Vector2.new(1, 1)
	button.Position = UDim2.new(1, -150, 1, -110)
	button.Size = UDim2.fromOffset(64, 64)
	button.BackgroundColor3 = Color3.fromRGB(60, 42, 30)
	button.BackgroundTransparency = 0.25
	button.Text = "DASH"
	button.TextColor3 = Color3.fromRGB(245, 232, 210)
	button.Font = Enum.Font.GothamBold
	button.TextSize = 14
	button.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = button

	gui.Parent = localPlayer:WaitForChild("PlayerGui")
	binding.UIButton = button
end

function MovementController.init(_registry) end

function MovementController.start()
	RunService.RenderStepped:Connect(function()
		watchDashes()
		updateFovPunch()
	end)
	task.spawn(makeTouchButton)
end

return MovementController
