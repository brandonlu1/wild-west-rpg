--[[
	HorseRenderer (client)
	Draws every horse (Server Horses) on this device from the Blender pieces:
	the server sends an invisible hull and a few attributes (Coat, Tack,
	Hitched, Mood); Look builds and poses each horse, every frame when it can
	be seen up close, less often off screen or far away (RenderLod). A
	hitched horse is drawn by its caravan, with the wagon.

	HorseRenderer.point(model, "bit" | "hame", side) gives other drawings
	(the caravan's traces and reins) where a horse's tack is this frame.

	Architecture: NPCs move (device side), next to CanineRenderer.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Horse = require(ReplicatedStorage.Shared.Mounts.Horse)
local NpcLooks = require(ReplicatedStorage.Shared.Util.NpcLooks)
local RenderLod = require(ReplicatedStorage.Shared.Util.RenderLod)

local Look = require(script.Look)

local REACH = 6 -- studs a horse reaches from its root (nose to tail), for RenderLod
local LED_FOR = 1 -- seconds a horse its caravan drew stays the caravan's to draw

local HorseRenderer = {}

HorseRenderer.Needs = {}

local led: { [Model]: number } = {} -- os.clock() its caravan last drew it

local function forgetLed(model: Model)
	led[model] = nil
end

local tracker = NpcLooks.new(Horse.TAG, Look, forgetLed)
local looks = tracker.looks
local gates = tracker.gates -- how often each is posed (RenderLod)

local function untrack(model: Instance)
	NpcLooks.forget(tracker, model)
end

local function gateFor(model: Model): RenderLod.Gate
	local gate = gates[model]
	if gate == nil then
		gate = RenderLod.gate()
		gates[model] = gate
	end
	return gate
end

local function draw(look: any, now: number, dt: number)
	local ok, problem = pcall(Look.update, look, now, dt)
	if not ok then
		warn("[HorseRenderer] " .. tostring(problem))
	end
end

function HorseRenderer.point(model: Model, which: string, side: number): Vector3?
	local look = looks[model]
	return if look then Look.point(look, which, side) else nil
end

-- Draw one horse now: a caravan draws its team whenever it draws the wagon,
-- then its traces to where their hames are. The horse gets all the time
-- since it was last drawn (its own loop keeps counting it), not `_dt`.
function HorseRenderer.update(model: Model, now: number, _dt: number?)
	local look = looks[model]
	if look then
		led[model] = os.clock()
		local step = RenderLod.take(gateFor(model))
		if step > 0 then
			draw(look, now, step)
		end
	end
end

function HorseRenderer.init(_registry) end

function HorseRenderer.start()
	NpcLooks.listen(tracker)

	RunService.PreRender:Connect(function(dt)
		local now = Workspace:GetServerTimeNow()
		local view = RenderLod.view()
		local clock = os.clock()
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
			local gate = gateFor(model)
			local ledAt = led[model]
			if ledAt and clock - ledAt < LED_FOR then
				gate.owed += dt -- its caravan draws it, with this time
				continue
			end
			-- Off screen or far away it is posed less often (RenderLod).
			local step = RenderLod.step(gate, view, look.root.Position, REACH, dt)
			if step then
				draw(look, now, step)
			end
		end
	end)
end

return HorseRenderer
