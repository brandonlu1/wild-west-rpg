--[[
	TarantulaRenderer (client)
	Draws the Desert Tarantula (Server Tarantulas) on this device: the server
	sends only an invisible hull, its hitboxes and what it is doing (State,
	StateAt, Burrow, Facing, the Leap* arc, ClingOn ...), and this builds and
	poses the tarantula from parts every frame (Look), and draws the burrows
	and the sand (BurrowArt): a burrow trembles and sand trickles into it
	just before the tarantula bursts out of it or tunnels up into it.

	Architecture: NPCs move (device side), next to NpcRenderer.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Tarantula = require(ReplicatedStorage.Shared.Monsters.Tarantula)
local RenderLod = require(ReplicatedStorage.Shared.Util.RenderLod)

local BurrowArt = require(script.BurrowArt)
local Look = require(script.Look)

local REACH = 6 -- studs a tarantula reaches from its root (legs), for RenderLod

local TarantulaRenderer = {}

TarantulaRenderer.Needs = {}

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

-- The sand for what it is doing this frame.
local function sand(look: any, now: number)
	local model = look.model
	local s = look.kind.scale
	local hole = model:GetAttribute("Burrow")
	if typeof(hole) == "Vector3" then
		if look.state == "burst" and look.stage == "before" then
			BurrowArt.tremble(hole, 0.4 + 0.6 * math.clamp(look.stateT / look.kind.burst.tell, 0, 1), now)
		elseif look.state == "tunnel" then
			local ends = model:GetAttribute("TunnelEnd")
			if type(ends) == "number" and ends - now < Tarantula.TUNNEL.tell then
				BurrowArt.tremble(hole, 0.5, now)
			end
		end
	end
	for _, event in look.events do
		if event.kind == "burst" then
			BurrowArt.burstOut(event.at, s, now)
		elseif event.kind == "land" then
			BurrowArt.land(event.at, s, now)
		elseif event.kind == "dig" then
			BurrowArt.dig(event.at, s, now)
		end
	end
end

function TarantulaRenderer.init(_registry) end

function TarantulaRenderer.start()
	CollectionService:GetInstanceAddedSignal(Tarantula.TAG):Connect(track)
	CollectionService:GetInstanceRemovedSignal(Tarantula.TAG):Connect(untrack)
	for _, model in CollectionService:GetTagged(Tarantula.TAG) do
		track(model)
	end
	CollectionService:GetInstanceAddedSignal(Tarantula.BURROW_TAG):Connect(BurrowArt.add)
	CollectionService:GetInstanceRemovedSignal(Tarantula.BURROW_TAG):Connect(BurrowArt.remove)
	for _, marker in CollectionService:GetTagged(Tarantula.BURROW_TAG) do
		BurrowArt.add(marker)
	end

	RunService.PreRender:Connect(function(dt)
		local now = Workspace:GetServerTimeNow()
		local view = RenderLod.view()
		if Look.meshesReady() then
			BurrowArt.refresh()
		end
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
				warn("[TarantulaRenderer] " .. tostring(problem))
				untrack(model)
				continue
			end
			sand(look, now)
		end
		BurrowArt.update(now, dt)
	end)
end

return TarantulaRenderer
