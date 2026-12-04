--[[
	CanineRenderer (client)
	Draws the coyotes and wolves (Server Canines) on this device from the Blender
	pieces: the server sends an invisible hull, its hitboxes and what it is
	doing (Variant, State, StateAt, Mood, PounceTo, Rally); Look builds and poses each coyote or wolf
	every frame and draws its warnings.

	Architecture: NPCs move (device side), next to ScorpionRenderer and SnakeRenderer.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Canine = require(ReplicatedStorage.Shared.Monsters.Canine)
local RenderLod = require(ReplicatedStorage.Shared.Util.RenderLod)

local Look = require(script.Look)

local REACH = 6 -- studs a coyote or wolf reaches from its root (nose to tail), for RenderLod

local CanineRenderer = {}

CanineRenderer.Needs = { "EffectsHud" }

local controllers
local looks: { [Model]: any } = {}
local waiting: { [Model]: boolean } = {}
local gates: { [Model]: RenderLod.Gate } = {} -- how often each is posed (RenderLod)

local function track(model: Instance)
	if not model:IsA("Model") or looks[model] or waiting[model] then
		return
	end
	waiting[model] = true
	task.spawn(function()
		local root = model:WaitForChild("HumanoidRootPart", 10)
		waiting[model] = nil
		if root and root:IsA("BasePart") and model.Parent and looks[model] == nil then
			looks[model] = Look.new(model, root)
		end
	end)
end

local function untrack(model: Instance)
	local look = looks[model :: Model]
	if look then
		Look.destroy(look)
		looks[model :: Model] = nil
	end
	gates[model :: Model] = nil
end

function CanineRenderer.init(registry)
	controllers = registry
end

function CanineRenderer.start()
	local fx = controllers.EffectsHud.folder() or Workspace
	CollectionService:GetInstanceAddedSignal(Canine.TAG):Connect(track)
	CollectionService:GetInstanceRemovedSignal(Canine.TAG):Connect(untrack)
	for _, model in CollectionService:GetTagged(Canine.TAG) do
		track(model)
	end

	RunService.PreRender:Connect(function(dt)
		local now = Workspace:GetServerTimeNow()
		local view = RenderLod.view()
		for model, look in looks do
			if model.Parent == nil then
				untrack(model)
				continue
			end
			-- The Blender pieces arrived after this one was built from blocks: build it again.
			if not look.meshes and Look.meshesReady() then
				Look.destroy(look)
				look = Look.new(model, look.root)
				looks[model] = look
			end
			-- Off screen or far away it is posed less often (RenderLod).
			local gate = gates[model]
			if gate == nil then
				gate = RenderLod.gate()
				gates[model] = gate
			end
			local step = RenderLod.step(gate, view, look.root.Position, REACH, dt)
			if step == nil then
				continue
			end
			local ok, problem = pcall(Look.update, look, now, step, fx)
			if not ok then
				warn("[CanineRenderer] " .. tostring(problem))
				untrack(model)
			end
		end
	end)
end

return CanineRenderer
