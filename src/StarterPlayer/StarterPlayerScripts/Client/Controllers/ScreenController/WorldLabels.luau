--!strict
--[[
	WorldLabels: a plain label over every part or model the server tags
	"WorldLabel". Its attribute Label names the surface (Shared/Screens,
	World part) and its other attributes are the fields, so attributes do
	the networking. A private part of ScreenController.

	  WorldLabels.start()
	  WorldLabels.spawnSample(spec)   a local marker in front of you with the
	                                  surface's sample fields (the dev list)
	  WorldLabels.clearSamples()
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Screens = require(ReplicatedStorage.Shared.Screens)
local Ui = require(script:FindFirstAncestor("Client").Ui)
local Render = require(script.Parent.Render)

local WorldLabels = {}

local TAG = "WorldLabel"
local C = Ui.Tokens.colour

type Label = { gui: BillboardGui, box: Frame, handle: any, conn: RBXScriptConnection, pending: boolean }

local labels: { [Instance]: Label } = {}
local waitingFor: { [Instance]: RBXScriptConnection } = {} -- tagged, but no part streamed in yet
local samples: { BasePart } = {}

local function adorneeOf(inst: Instance): Instance?
	if inst:IsA("Model") then
		return inst.PrimaryPart or inst:FindFirstChild("Head") or inst:FindFirstChildWhichIsA("BasePart", true)
	end
	if inst:IsA("BasePart") or inst:IsA("Attachment") then
		return inst
	end
	return nil
end

local function draw(inst: Instance, label: Label)
	if label.handle then
		label.handle.destroy()
		label.handle = nil
	end
	local spec = Screens.get(tostring(inst:GetAttribute("Label")))
	if spec == nil or spec.group ~= "world" then
		label.gui.Enabled = false
		return
	end
	label.gui.Enabled = true
	label.handle = Render.body(label.box, spec, inst:GetAttributes(), {
		compact = true,
		press = function() end,
	})
end

local add: (Instance) -> ()

function add(inst: Instance)
	if labels[inst] then
		return
	end
	local adornee = adorneeOf(inst)
	if adornee == nil then
		-- streaming: a tagged model can arrive before its parts
		if waitingFor[inst] == nil then
			waitingFor[inst] = inst.DescendantAdded:Connect(function(d)
				if d:IsA("BasePart") and waitingFor[inst] then
					waitingFor[inst]:Disconnect()
					waitingFor[inst] = nil
					add(inst)
				end
			end)
		end
		return
	end
	local gui = Instance.new("BillboardGui")
	gui.Name = "WorldLabel"
	gui.ResetOnSpawn = false
	gui.Adornee = adornee
	gui.Size = UDim2.fromOffset(200, 110)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 3, 0)
	gui.MaxDistance = 80
	gui.LightInfluence = 0
	local box = Instance.new("Frame")
	box.AnchorPoint = Vector2.new(0, 1)
	box.Position = UDim2.fromScale(0, 1)
	box.Size = UDim2.fromScale(1, 0)
	box.AutomaticSize = Enum.AutomaticSize.Y
	box.BackgroundColor3 = C.paper
	box.BackgroundTransparency = 0.15
	box.BorderSizePixel = 0
	box.Parent = gui
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 6)
	pad.PaddingRight = UDim.new(0, 6)
	pad.PaddingTop = UDim.new(0, 4)
	pad.PaddingBottom = UDim.new(0, 4)
	pad.Parent = box
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = box
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	local label: Label = { gui = gui, box = box, handle = nil, conn = nil :: any, pending = false }
	labels[inst] = label
	label.conn = inst.AttributeChanged:Connect(function()
		if label.pending then
			return
		end
		label.pending = true
		task.defer(function()
			label.pending = false
			if labels[inst] == label then
				draw(inst, label)
			end
		end)
	end)
	draw(inst, label)
end

local function remove(inst: Instance)
	if waitingFor[inst] then
		waitingFor[inst]:Disconnect()
		waitingFor[inst] = nil
	end
	local label = labels[inst]
	if label == nil then
		return
	end
	labels[inst] = nil
	label.conn:Disconnect()
	label.gui:Destroy()
end

function WorldLabels.start()
	CollectionService:GetInstanceAddedSignal(TAG):Connect(add)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(remove)
	for _, inst in CollectionService:GetTagged(TAG) do
		add(inst)
	end
end

function WorldLabels.spawnSample(spec: any)
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local across = (#samples % 5 - 2) * 5
	local part = Instance.new("Part")
	part.Name = `Sample{spec.id}`
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Size = Vector3.new(1.5, 1.5, 1.5)
	part.Transparency = 0.4
	part.Color = C.brass
	part.CFrame = if root then root.CFrame * CFrame.new(across, 1, -12) else CFrame.new(across, 5, 0)
	for key, value in spec.sample do
		part:SetAttribute(key, value)
	end
	part:SetAttribute("Label", spec.id)
	part.Parent = Workspace
	CollectionService:AddTag(part, TAG)
	table.insert(samples, part)
end

function WorldLabels.clearSamples()
	for _, part in samples do
		part:Destroy()
	end
	table.clear(samples)
end

return WorldLabels
