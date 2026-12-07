--[[
	CanineRenderer (client)
	Draws the coyotes and wolves (Server Canines) on this device from the Blender
	pieces: the server sends an invisible hull, its hitboxes and what it is
	doing (Variant, State, StateAt, Mood, PounceTo, Rally); Look builds and poses each coyote or wolf
	every frame and draws its warnings.

	Architecture: NPCs move (device side), next to ScorpionRenderer and SnakeRenderer.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Canine = require(ReplicatedStorage.Shared.Monsters.Canine)
local NpcLooks = require(ReplicatedStorage.Shared.Util.NpcLooks)
local RenderLod = require(ReplicatedStorage.Shared.Util.RenderLod)

local Look = require(script.Look)

local REACH = 6 -- studs a coyote or wolf reaches from its root (nose to tail), for RenderLod

local CanineRenderer = {}

CanineRenderer.Needs = { "EffectsHud" }

local controllers
local tracker = NpcLooks.new(Canine.TAG, Look)
local looks = tracker.looks
local gates = tracker.gates -- how often each is posed (RenderLod)

local function untrack(model: Instance)
	NpcLooks.forget(tracker, model)
end

function CanineRenderer.init(registry)
	controllers = registry
end

function CanineRenderer.start()
	local fx = controllers.EffectsHud.folder() or Workspace
	NpcLooks.listen(tracker)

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
