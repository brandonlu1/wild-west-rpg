--[[
	SnakeBossRenderer (client)
	Draws Old Rattlebarrel (Server Npc/SnakeBoss) on this device: the server
	sends an invisible hull, its hitboxes and what it is doing (State,
	StateAt, Alert, Enraged, Weave, AimAt, Burst, Glob1.., WhipAt/From/Spin,
	Spray, NoonAt/End/Shot, StrikeTo, DiveAt, Brood1../BroodCount); Look
	builds and poses it with its venom, warnings and sounds (every frame in
	this player's fight, less often off screen or far away: RenderLod), and
	tells EffectsHud where its gun's muzzle is drawn (EffectsHud.muzzleFrom),
	so the tracers and flashes of its shots leave the gun you see.

	Also its bar: the boss's name over a long health bar at the top of the
	screen while this player is near its arena and the fight is on, and a
	title card as it rears up to taunt (Ui.Surfaces.bossBar, titleCard).

	Architecture: NPCs move (device side), next to SnakeRenderer.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local SnakeBoss = require(ReplicatedStorage.Shared.Monsters.SnakeBoss)
local RenderLod = require(ReplicatedStorage.Shared.Util.RenderLod)
local Ui = require(script:FindFirstAncestor("Client").Ui)

local Look = require(script.Look)

local SnakeBossRenderer = {}

SnakeBossRenderer.Needs = { "EffectsHud" }

local QUIET = { idle = true, gone = true } -- no bar while it sleeps or is away
local CARD_LATE = 0.6 -- seconds into the taunt after which its title card is skipped
local REACH = 45 -- studs its body, coil and swept tail reach from its root, for RenderLod
-- Poses a second at least while it is awake, wherever it is: its pose starts
-- and stops its gun's looped fire and its voice, which would play on unposed.
local AWAKE_RATE = 6

type Bar = { root: GuiObject, set: (value: number, max: number) -> () }

local controllers
local localPlayer = Players.LocalPlayer
local gui: ScreenGui
local looks: { [Model]: any } = {}
local waiting: { [Model]: boolean } = {}
local gates: { [Model]: RenderLod.Gate } = {} -- how often each is posed (RenderLod)
local posedAwake: { [Model]: boolean } = {} -- its last pose was while it was awake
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
			local boss = model :: Model
			controllers.EffectsHud.muzzleFrom(boss, function()
				local look = looks[boss]
				if look == nil then
					return nil, nil
				end
				return Look.muzzle(look)
			end)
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
	controllers.EffectsHud.muzzleFrom(model, nil)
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
	return Vector3.new(offset.X, 0, offset.Z).Magnitude <= SnakeBoss.ARENA.leash
end

local function barFor(model: Model): Bar
	local bar = bars[model]
	if bar == nil then
		local camera = Workspace.CurrentCamera
		local width = if camera then math.clamp(math.floor(camera.ViewportSize.X * 0.45), 280, 520) else 480
		local made = Ui.Surfaces.bossBar(gui, { title = name(model), width = width })
		made.root.Position = UDim2.new(0.5, 0, 0, 10)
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

	-- The title card, once per taunt, as it rears up.
	local stateAt = (model:GetAttribute("StateAt") :: number?) or 0
	if state == "taunt" and carded[model] ~= stateAt and now - stateAt < CARD_LATE then
		carded[model] = stateAt
		if card == nil then
			card = Ui.Surfaces.titleCard(gui, { text = name(model), sub = "Boss fight" })
		end
		card.play(SnakeBoss.TAUNT.duration)
	end
end

function SnakeBossRenderer.init(registry)
	controllers = registry
	gui = Instance.new("ScreenGui")
	gui.Name = "BossBar"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 4
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
end

function SnakeBossRenderer.start()
	gui.Parent = localPlayer:WaitForChild("PlayerGui")
	local fx = controllers.EffectsHud.folder() or Workspace
	CollectionService:GetInstanceAddedSignal(SnakeBoss.TAG):Connect(track)
	CollectionService:GetInstanceRemovedSignal(SnakeBoss.TAG):Connect(untrack)
	for _, model in CollectionService:GetTagged(SnakeBoss.TAG) do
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
			-- The Blender boss arrived after this one was built as a stand-in: build it again.
			if not look.meshes and Look.meshesReady() then
				Look.destroy(look)
				look = Look.new(model, look.root)
				looks[model] = look
			end
			-- Posed less often off screen or far away (RenderLod), every frame
			-- while this player is in its fight (its warnings, venom and muzzle
			-- must follow it), and AWAKE_RATE at least while it is awake and
			-- once more after (that pose stops what it started). It cost
			-- ~1.9 ms a frame asleep in its arena.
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
					warn("[SnakeBossRenderer] " .. tostring(problem))
					untrack(model)
					continue
				end
			end
			local shown, why = pcall(showBar, model, now)
			if not shown and not barBroken then
				barBroken = true
				warn("[SnakeBossRenderer] bar: " .. tostring(why))
			end
		end
	end)
end

return SnakeBossRenderer
