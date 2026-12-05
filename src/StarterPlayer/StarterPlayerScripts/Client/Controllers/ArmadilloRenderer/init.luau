--[[
	ArmadilloRenderer (client)
	Draws Ironsides (Server Npc/Armadillo) on this device: the server sends
	an invisible hull, its hitboxes and what it is doing as attributes; Look
	builds and poses it with its warnings, cannonballs, dust and sounds
	(every frame in this player's fight, less often off screen or far away:
	RenderLod). It flinches at every hit (Results "hit"); shots that glance
	off its shell spark and clank where they hit.

	Also its bar: the boss's name over a long health bar at the top of the
	screen while this player is near its arena and the fight is on, and a
	title card as it roars (Ui.Surfaces.bossBar, titleCard).

	Architecture: NPCs move (device side), next to SnakeBossRenderer.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Armadillo = require(ReplicatedStorage.Shared.Monsters.Armadillo)
local FeelTuning = require(ReplicatedStorage.Shared.Tables.FeelTuning)
local Net = require(ReplicatedStorage.Shared.Net)
local RenderLod = require(ReplicatedStorage.Shared.Util.RenderLod)
local Ui = require(script:FindFirstAncestor("Client").Ui)

local Look = require(script.Look)
local CameraShake = require(script.Parent.Feel.CameraShake)
local HitFlash = require(script.Parent.Feel.HitFlash)
local Hitstop = require(script.Parent.Feel.Hitstop)

local ArmadilloRenderer = {}

ArmadilloRenderer.Needs = { "EffectsHud" }

local QUIET = { idle = true, gone = true } -- no bar while it waits or is away
local CARD_LATE = 0.6 -- seconds into the taunt after which its title card is skipped
local REACH = 30 -- studs its body and tail reach from its root, for RenderLod
local AWAKE_RATE = 6 -- poses a second at least while awake: its rumble starts and stops with its pose
local BLOW_LEAST = 6 -- health lost at once that counts as one of its blows landing on this player ...
local BLOW_HEAVY = 25 -- ... and as a heavy one
local FRAME = 1 / 60

type Bar = { root: GuiObject, set: (value: number, max: number) -> () }

local controllers
local localPlayer = Players.LocalPlayer
local gui: ScreenGui
local looks: { [Model]: Look.Look } = {}
local waiting: { [Model]: boolean } = {}
local gates: { [Model]: RenderLod.Gate } = {}
local posedAwake: { [Model]: boolean } = {}
local bars: { [Model]: Bar } = {}
local carded: { [Model]: number } = {} -- the taunt (its StateAt) a title card was shown for
local card = nil
local barBroken = false -- warned once already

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
	local bar = bars[model :: Model]
	if bar then
		bar.root:Destroy()
		bars[model :: Model] = nil
	end
	carded[model :: Model] = nil
	gates[model :: Model] = nil
	posedAwake[model :: Model] = nil
end

local function name(model: Model): string
	local entityName = model:GetAttribute("EntityName")
	return if typeof(entityName) == "string" then entityName else model.Name
end

-- Is this player in the boss's fight: near its arena while it is awake?
local function inFight(model: Model, state: string): boolean
	if QUIET[state] then
		return false
	end
	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local arena = model:GetAttribute("Arena")
	if root == nil or not root:IsA("BasePart") or typeof(arena) ~= "Vector3" then
		return false
	end
	local offset = root.Position - arena
	return Vector3.new(offset.X, 0, offset.Z).Magnitude <= Armadillo.ARENA.leash
end

local function barFor(model: Model): Bar
	local bar = bars[model]
	if bar == nil then
		local camera = Workspace.CurrentCamera
		local width = if camera then math.clamp(math.floor(camera.ViewportSize.X * 0.45), 280, 520) else 480
		local made = Ui.Surfaces.bossBar(gui, { title = name(model), width = width })
		bars[model] = made
		bar = made
	end
	return bar :: Bar
end

local function showBar(model: Model, now: number)
	local state = (model:GetAttribute("State") :: string?) or "idle"
	local shown = inFight(model, state)
	local bar = if shown or bars[model] then barFor(model) else nil
	if bar == nil then
		return
	end
	bar.root.Visible = shown
	if not shown then
		return
	end
	local health = (model:GetAttribute("Health") :: number?) or 0
	local max = (model:GetAttribute("MaxHealth") :: number?) or 1
	bar.set(health, max)

	local stateAt = (model:GetAttribute("StateAt") :: number?) or 0
	if state == "taunt" and carded[model] ~= stateAt and now - stateAt < CARD_LATE then
		carded[model] = stateAt
		if card == nil then
			card = Ui.Surfaces.titleCard(gui, { text = name(model), sub = "Boss fight" })
		end
		card.play(Armadillo.TAUNT.duration)
	end
end

local function onResult(result: any)
	if typeof(result) ~= "table" or result.kind ~= "hit" then
		return
	end
	local look = looks[result.target]
	if look == nil then
		return
	end
	Look.hit(look, result)
	if result.glance and typeof(result.position) == "Vector3" then
		Look.glance(look, controllers.EffectsHud.folder() or Workspace, result.position)
	end
end

function ArmadilloRenderer.init(registry)
	controllers = registry
	gui = Instance.new("ScreenGui")
	gui.Name = "IronsidesBar"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 4
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
end

-- One of its blows landing on this player, in its fight: the freeze, the
-- flash and the camera's jolt of a heavy hit (FeelTuning's rows), so it
-- lands like a boss's.
local function onBlow(character: Model, lost: number)
	for model in looks do
		local state = (model:GetAttribute("State") :: string?) or "idle"
		if inFight(model, state) then
			local row = FeelTuning.weights[if lost >= BLOW_HEAVY then "Heavy" else "Medium"]
			Hitstop.start(character, row.stopTarget * FRAME, row.shake, false, nil)
			HitFlash.flash(character, row.flash, row.fade)
			CameraShake.addTrauma(row.traumaTgt + (if lost >= BLOW_HEAVY then 0.25 else 0))
			return
		end
	end
end

local function watchBlows(character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if humanoid == nil or not humanoid:IsA("Humanoid") then
		return
	end
	local last = humanoid.Health
	humanoid.HealthChanged:Connect(function(health)
		local lost = last - health
		last = health
		if lost >= BLOW_LEAST then
			onBlow(character, lost)
		end
	end)
end

function ArmadilloRenderer.start()
	gui.Parent = localPlayer:WaitForChild("PlayerGui")
	localPlayer.CharacterAdded:Connect(watchBlows)
	if localPlayer.Character then
		task.spawn(watchBlows, localPlayer.Character)
	end
	local fx = controllers.EffectsHud.folder() or Workspace
	CollectionService:GetInstanceAddedSignal(Armadillo.TAG):Connect(track)
	CollectionService:GetInstanceRemovedSignal(Armadillo.TAG):Connect(untrack)
	for _, model in CollectionService:GetTagged(Armadillo.TAG) do
		track(model)
	end
	Net.listen("Results", onResult)

	RunService.PreRender:Connect(function(dt)
		local now = Workspace:GetServerTimeNow()
		local view = RenderLod.view()
		for model, look in looks do
			if model.Parent == nil then
				untrack(model)
				continue
			end
			-- The Blender boss arrived after this one was built as a stand-in: build it again.
			if not look.meshes and Look.meshesReady() then
				Look.destroy(look)
				look = Look.new(model, look.root)
				looks[model] = look
			end
			local gate = gates[model]
			if gate == nil then
				gate = RenderLod.gate()
				gates[model] = gate
			end
			local state = (model:GetAttribute("State") :: string?) or "idle"
			local awake = not QUIET[state]
			local least = if awake or posedAwake[model] then AWAKE_RATE else nil
			local step = RenderLod.step(gate, view, look.root.Position, REACH, dt, inFight(model, state), least)
			if step then
				posedAwake[model] = awake
				local ok, problem = pcall(Look.update, look, now, step, fx)
				if not ok then
					warn("[ArmadilloRenderer] " .. tostring(problem))
					untrack(model)
					continue
				end
			end
			local shown, why = pcall(showBar, model, now)
			if not shown and not barBroken then
				barBroken = true
				warn("[ArmadilloRenderer] bar: " .. tostring(why))
			end
		end
	end)
end

return ArmadilloRenderer
