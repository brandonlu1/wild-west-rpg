--[[
	HorseRenderer (client)
	Draws every horse (Server Horses) on this device from the Blender pieces:
	the server sends an invisible hull and a few attributes (Coat, Tack,
	Hitched, Mood); Look builds and poses each horse every frame.

	HorseRenderer.point(model, "bit" | "hame", side) gives other drawings
	(the caravan's traces and reins) where a horse's tack is this frame.

	Architecture: NPCs move (device side), next to CanineRenderer.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Horse = require(ReplicatedStorage.Shared.Mounts.Horse)

local Look = require(script.Look)

local HorseRenderer = {}

HorseRenderer.Needs = {}

local looks: { [Model]: any } = {}
local waiting: { [Model]: boolean } = {}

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
end

function HorseRenderer.point(model: Model, which: string, side: number): Vector3?
	local look = looks[model]
	return if look then Look.point(look, which, side) else nil
end

-- Draw one horse now (the caravan draws its traces after its horses).
function HorseRenderer.update(model: Model, now: number, dt: number)
	local look = looks[model]
	if look and look.drawnAt ~= now then
		look.drawnAt = now
		local ok, problem = pcall(Look.update, look, now, dt)
		if not ok then
			warn("[HorseRenderer] " .. tostring(problem))
		end
	end
end

function HorseRenderer.init(_registry) end

function HorseRenderer.start()
	CollectionService:GetInstanceAddedSignal(Horse.TAG):Connect(track)
	CollectionService:GetInstanceRemovedSignal(Horse.TAG):Connect(untrack)
	for _, model in CollectionService:GetTagged(Horse.TAG) do
		track(model)
	end

	RunService.PreRender:Connect(function(dt)
		local now = Workspace:GetServerTimeNow()
		for model, look in looks do
			if model.Parent == nil then
				untrack(model)
				continue
			end
			-- The Blender pieces arrived after this one was built without them: build it again.
			if not look.meshes and Look.meshesReady() then
				Look.destroy(look)
				look = Look.new(model, look.root)
				looks[model] = look
			end
			HorseRenderer.update(model, now, dt)
		end
	end)
end

return HorseRenderer
