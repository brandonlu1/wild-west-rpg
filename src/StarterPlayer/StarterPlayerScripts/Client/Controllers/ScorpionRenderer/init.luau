--[[
	ScorpionRenderer (client)
	Draws the scorpions (Server Scorpions: the mother and her brood) on this
	device, from the Blender shell pieces: the server
	sends only an invisible hull, its hitboxes and what it is doing (State,
	StateAt, CarrySeed, CarryFrom), and this builds and poses the scorpion
	from parts every frame (Look), and draws the boulders, warning circles
	and dust (RockArt) from the NpcEvents "boulderThrow" and "boulderLand".

	Architecture: NPCs move (device side), next to NpcRenderer.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Net = require(ReplicatedStorage.Shared.Net)
local Scorpion = require(ReplicatedStorage.Shared.Monsters.Scorpion)
local RenderLod = require(ReplicatedStorage.Shared.Util.RenderLod)

local Look = require(script.Look)
local RockArt = require(script.RockArt)
local RockBreak = require(script.RockBreak)

local REACH = 10 -- studs a scorpion reaches from its root (claws and tail; the mother is the biggest), for RenderLod

local ScorpionRenderer = {}

ScorpionRenderer.Needs = { "EffectsHud" }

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
	RockArt.forget(model :: Model)
end

function ScorpionRenderer.init(registry)
	controllers = registry
end

function ScorpionRenderer.start()
	RockArt.setFolder(controllers.EffectsHud.folder() or Workspace)
	RockBreak.preload()

	CollectionService:GetInstanceAddedSignal(Scorpion.TAG):Connect(track)
	CollectionService:GetInstanceRemovedSignal(Scorpion.TAG):Connect(untrack)
	for _, model in CollectionService:GetTagged(Scorpion.TAG) do
		track(model)
	end
	CollectionService:GetInstanceAddedSignal(Scorpion.BOULDER_TAG):Connect(function(rock)
		if rock:IsA("Model") then
			RockArt.rising(rock)
		end
	end)

	Net.listen("NpcEvents", function(event)
		if typeof(event) ~= "table" then
			return
		end
		if event.kind == "boulderThrow" then
			RockArt.thrown(event)
		elseif event.kind == "boulderLand" then
			RockArt.landed(event)
		end
	end)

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
			-- Off screen or far away it is posed less often (RenderLod); what
			-- follows its pose waits for the pose.
			local gate = gates[model]
			if gate == nil then
				gate = RenderLod.gate()
				gates[model] = gate
			end
			local step = RenderLod.step(gate, view, look.root.Position, REACH, dt)
			if step == nil then
				continue
			end
			local ok, problem = pcall(Look.update, look, now, step)
			if not ok then
				warn("[ScorpionRenderer] " .. tostring(problem))
				untrack(model)
				continue
			end
			RockArt.scorpion(model, look.baseCFrame, look.state, look.stateT, (model:GetAttribute("StateAt") :: number?) or now, look.kind)
		end
		RockArt.update(dt)
	end)
end

return ScorpionRenderer
