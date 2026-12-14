--!strict
--[[
	Avatar: the player's own character in a ViewportFrame, worn gear and all,
	turned by dragging. It holds a still copy of the character, taken again
	when something is put on or taken off, and only while the page is open.

	  Avatar.new(parent, box) -> avatar
	  avatar.setOpen(on)     takes the copy, or throws it away
	  avatar.turn(radians)
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Layout = require(script.Parent.Layout)

local Avatar = {}

export type Avatar = {
	setOpen: (on: boolean) -> (),
	turn: (radians: number) -> (),
}

local FIELD_OF_VIEW = 30
local FILL_HEIGHT = 0.88 -- of the frame the character stands in
local FILL_WIDTH = 0.94
local RADIANS_PER_PIXEL = math.rad(0.6)
local RECOPY_DELAY = 0.15 -- gear arrives a part at a time; copy once it has
local SETTLE_DELAY = 0.5 -- a player who opened the page mid-run is standing by now
local SHOWN = { "BasePart", "Decal", "Clothing", "SurfaceAppearance", "DataModelMesh" }
local AMBIENT = Color3.fromRGB(150, 146, 156)
local SUN_COLOUR = Color3.fromRGB(255, 236, 214)
local SUN_FROM_CAMERA = Vector3.new(0.4, -0.7, -0.6) -- over the viewer's left shoulder

-- What has no place in a still preview.
local DROPPED = {
	"LuaSourceContainer",
	"Sound",
	"ParticleEmitter",
	"Trail",
	"Beam",
	"Light",
	"Highlight",
	"BillboardGui",
	"ForceField",
	"ProximityPrompt",
}

local function stillCopy(character: Model): Model?
	local archivable = character.Archivable
	character.Archivable = true
	local copy = character:Clone()
	character.Archivable = archivable
	if copy == nil then
		return nil
	end
	for _, item in copy:GetDescendants() do
		if item:IsA("BasePart") then
			item.Anchored = true
			continue
		end
		for _, class in DROPPED do
			if item:IsA(class) then
				item:Destroy()
				break
			end
		end
	end
	local humanoid = copy:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	end
	return copy
end

function Avatar.new(parent: Instance, box: Layout.Box): Avatar
	local player = Players.LocalPlayer

	local viewport = Instance.new("ViewportFrame")
	viewport.Name = "Avatar"
	viewport.BackgroundTransparency = 1
	viewport.Position = UDim2.fromOffset(box.x, box.y)
	viewport.Size = UDim2.fromOffset(box.w, box.h)
	viewport.Ambient = AMBIENT
	viewport.LightColor = SUN_COLOUR
	viewport.ZIndex = 2
	viewport.Parent = parent
	local world = Instance.new("WorldModel")
	world.Parent = viewport
	local camera = Instance.new("Camera")
	camera.FieldOfView = FIELD_OF_VIEW
	camera.Parent = viewport
	viewport.CurrentCamera = camera

	local catcher = Instance.new("TextButton")
	catcher.Name = "Turn"
	catcher.Text = ""
	catcher.AutoButtonColor = false
	catcher.BackgroundTransparency = 1
	catcher.Selectable = false
	catcher.Position = viewport.Position
	catcher.Size = viewport.Size
	catcher.ZIndex = 3
	catcher.Parent = parent

	local copy: Model? = nil
	local yaw = 0
	local open = false
	local queued = false
	local watching: { RBXScriptConnection } = {}

	local function aim()
		local model = copy
		local root = model and model:FindFirstChild("HumanoidRootPart")
		if model == nil or root == nil or not root:IsA("BasePart") then
			return
		end
		local centre, size = model:GetBoundingBox()
		local half = math.tan(math.rad(FIELD_OF_VIEW / 2))
		local byHeight = size.Y / FILL_HEIGHT / 2 / half
		local byWidth = math.max(size.X, size.Z) / FILL_WIDTH / 2 / (half * box.w / box.h)
		local focus = Vector3.new(root.Position.X, centre.Position.Y, root.Position.Z)
		local facing = (root.CFrame.LookVector * Vector3.new(1, 0, 1)).Unit
		local from = CFrame.Angles(0, yaw, 0):VectorToWorldSpace(facing)
		camera.CFrame = CFrame.lookAt(focus + from * math.max(byHeight, byWidth), focus)
		viewport.LightDirection = camera.CFrame:VectorToWorldSpace(SUN_FROM_CAMERA)
	end

	local function recopy()
		if copy then
			copy:Destroy()
			copy = nil
		end
		local character = player.Character
		if not open or character == nil then
			return
		end
		local still = stillCopy(character)
		if still then
			still.Parent = world
			copy = still
			aim()
		end
	end

	local function queue()
		if queued then
			return
		end
		queued = true
		task.delay(RECOPY_DELAY, function()
			queued = false
			recopy()
		end)
	end

	-- Sounds and effects come and go on a character all the time; only what shows is worth a copy.
	local function changed(item: Instance)
		for _, class in SHOWN do
			if item:IsA(class) then
				queue()
				return
			end
		end
	end

	local function unwatch()
		for _, connection in watching do
			connection:Disconnect()
		end
		table.clear(watching)
	end

	local function watch()
		unwatch()
		local character = player.Character
		table.insert(
			watching,
			player.CharacterAdded:Connect(function()
				watch()
				queue()
			end)
		)
		if character then
			table.insert(watching, character.DescendantAdded:Connect(changed))
			table.insert(watching, character.DescendantRemoving:Connect(changed))
		end
	end

	local dragFrom: number? = nil
	catcher.InputBegan:Connect(function(input)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			dragFrom = input.Position.X
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		local from = dragFrom
		local kind = input.UserInputType
		if from and (kind == Enum.UserInputType.MouseMovement or kind == Enum.UserInputType.Touch) then
			yaw -= (input.Position.X - from) * RADIANS_PER_PIXEL
			dragFrom = input.Position.X
			aim()
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			dragFrom = nil
		end
	end)

	return {
		setOpen = function(on: boolean)
			if open == on then
				return
			end
			open = on
			dragFrom = nil
			if on then
				yaw = 0
				watch()
			else
				unwatch()
			end
			recopy()
			if on then
				task.delay(SETTLE_DELAY, queue)
			end
		end,
		turn = function(radians: number)
			yaw += radians
			aim()
		end,
	}
end

return Avatar
