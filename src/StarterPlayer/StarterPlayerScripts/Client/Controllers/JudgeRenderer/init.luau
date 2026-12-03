--[[
	JudgeRenderer (client)
	The Judge on this device (Server Npc/Judge): his body, clips, props and
	faces are the server's (a real R6 rig, so they replicate); this adds the
	rest from what he is doing (State, StateAt, Phase, Arena, Hall and each
	move's attributes, see Moves):

	  bar        "The Judge" over a long health bar at the top of the screen
	             while this player is in his fight (near the Arena attribute:
	             the water hole, then the hall), hidden in the cut scene
	  card       a title card as he taunts: once as he wakes, once as the
	             hall half starts
	  Moves      every move's warnings, effects and sounds
	  Cutscene   the black curtain, the hall cut scene and its music
	  Coat       his duster's tails flying out behind him in the wind he
	             makes as he moves (after the animation step)
	  covers     dust as a burst rock rises back out of the sand; a cold
	             glow on the starsteel rocks

	Architecture: NPCs move (device side), next to SnakeBossRenderer.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Judge = require(ReplicatedStorage.Shared.Monsters.Judge)
local RenderLod = require(ReplicatedStorage.Shared.Util.RenderLod)
local JudgeArt = require(ReplicatedStorage.Shared.Tables.JudgeArt)
local Ui = require(script:FindFirstAncestor("Client").Ui)

local Controllers = script:FindFirstAncestor("Controllers")
local LegendFx = require(Controllers.BrandController.LegendFx)

local Coat = require(script.Coat)
local Cutscene = require(script.Cutscene)
local Moves = require(script.Moves)

local JudgeRenderer = {}

JudgeRenderer.Needs = { "EffectsHud" }

local QUIET = { idle = true, gone = true, curtain = true, cutscene = true, fade = true }
local CARD_LATE = 0.6 -- seconds into the taunt after which its title card is skipped
local COVER_SCAN = 0.25 -- seconds between looks at the rocks
local REACH = 12 -- studs his coat tails reach from his root, for RenderLod
local SAND = { Color3.fromRGB(214, 182, 132), Color3.fromRGB(158, 122, 84), Color3.fromRGB(242, 224, 188) }
local STEEL = Color3.fromRGB(120, 166, 255)

type Bar = { root: GuiObject, set: (value: number, max: number) -> () }

local controllers
local localPlayer = Players.LocalPlayer
local gui: ScreenGui
local looks: { [Model]: any } = {}
local waiting: { [Model]: boolean } = {}
local coatGates: { [Model]: RenderLod.Gate } = {} -- how often each coat is posed (RenderLod)
local bars: { [Model]: Bar } = {}
local carded: { [Model]: number } = {} -- the taunt (its StateAt) a title card was shown for
local cards: { [number]: any } = {} -- per half
local CARD_SUB = { "Boss fight", "The dance" }
local broken: { [string]: boolean } = {} -- warned once already, per part
local coversAt = 0
local risen: { [Model]: number } = {} -- the BackAt each rock's dust was shown for

local function warnOnce(key: string, problem: any)
	if not broken[key] then
		broken[key] = true
		warn("[JudgeRenderer] " .. key .. ": " .. tostring(problem))
	end
end

local function newLook(model: Model, root: BasePart): any
	return {
		model = model,
		root = root,
		state = "",
		stateAt = 0,
		warns = {},
		cues = {},
		flights = {},
		rings = {},
		ringSeen = {},
		wasInFight = false,
		fighting = false,
	}
end

local function track(model: Instance)
	if not model:IsA("Model") or looks[model] or waiting[model] then
		return
	end
	waiting[model] = true
	task.spawn(function()
		local root = model:WaitForChild("HumanoidRootPart", 10)
		waiting[model] = nil
		if root and root:IsA("BasePart") and model.Parent and looks[model] == nil then
			looks[model] = newLook(model, root)
		end
	end)
end

local function untrack(model: Instance)
	local look = looks[model :: Model]
	if look then
		Moves.destroy(look)
		looks[model :: Model] = nil
		Cutscene.stop()
	end
	coatGates[model :: Model] = nil
	local bar = bars[model :: Model]
	if bar then
		bar.root:Destroy()
		bars[model :: Model] = nil
	end
	carded[model :: Model] = nil
end

local function name(model: Model): string
	local entityName = model:GetAttribute("EntityName")
	return if typeof(entityName) == "string" then entityName else "The Judge"
end

-- Is this player in his fight: near the half's arena (level with it) while he is awake?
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
	local phase = (model:GetAttribute("Phase") :: number?) or 1
	local leash = if phase == 2 then Judge.HALL.leash else Judge.ARENA.leash
	local offset = root.Position - arena
	return Vector3.new(offset.X, 0, offset.Z).Magnitude <= leash and math.abs(offset.Y) < 80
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

local function showBar(look: any, now: number)
	local model = look.model
	local state = look.state
	local shown = look.fighting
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

	-- The title card, once per taunt, as he laughs.
	if state == "taunt" and carded[model] ~= look.stateAt and now - look.stateAt < CARD_LATE then
		carded[model] = look.stateAt
		local phase = if model:GetAttribute("Phase") == 2 then 2 else 1
		if cards[phase] == nil then
			cards[phase] = Ui.Surfaces.titleCard(gui, { text = name(model), sub = CARD_SUB[phase] })
		end
		cards[phase].play(Judge.TAUNT.duration)
	end
end

local function update(look: any, now: number, fx: Instance)
	local model = look.model
	local state = (model:GetAttribute("State") :: string?) or "idle"
	local stateAt = (model:GetAttribute("StateAt") :: number?) or now
	if state ~= look.state or stateAt ~= look.stateAt then
		Moves.clear(look)
		look.state = state
		look.stateAt = stateAt
	end
	local t = now - stateAt
	Moves.update(look, fx, state, t, now)
	local fighting = inFight(model, state)
	look.fighting = fighting
	local won = Cutscene.update(model, look.root, state, t, look.wasInFight)
	if won then
		local beaten = Ui.Surfaces.titleCard(gui, { text = name(model), sub = "Beaten" })
		beaten.play(3)
		task.delay(3.5, function()
			beaten.root:Destroy()
		end)
	end
	-- Remember the last awake answer through the quiet states (curtain, cut scene, fade).
	if not QUIET[state] then
		look.wasInFight = fighting
	elseif state == "idle" or state == "gone" then
		look.wasInFight = false
	end
end

-- Rocks rising back out of the sand, and the starsteel's glow.
local function covers(now: number)
	local folder = Workspace:FindFirstChild("Judge")
	if folder == nil then
		return
	end
	for _, rock in folder:GetChildren() do
		if not rock:IsA("Model") or rock:GetAttribute("JudgeCover") ~= true then
			continue
		end
		local backAt = rock:GetAttribute("BackAt")
		if typeof(backAt) == "number" and risen[rock] ~= backAt then
			risen[rock] = backAt
			if now - backAt < Judge.COVER.rise then
				local at = rock:GetPivot().Position
				LegendFx.puff(at, Judge.COVER.radius * 2.4, SAND, 1.0)
				LegendFx.ring(at - Vector3.yAxis * 1.5, Judge.COVER.radius * 3, SAND[3], true, 0.6)
				local holder = Instance.new("Attachment")
				holder.WorldPosition = at
				holder.Parent = Workspace.Terrain
				local sound = Instance.new("Sound")
				sound.SoundId = "rbxassetid://" .. JudgeArt.sounds.rubble
				sound.Volume = 0.8
				sound.RollOffMode = Enum.RollOffMode.InverseTapered
				sound.RollOffMinDistance = 20
				sound.RollOffMaxDistance = 200
				sound.Parent = holder
				sound:Play()
				game:GetService("Debris"):AddItem(holder, 4)
			end
		end
		if rock:GetAttribute("Starsteel") == true and rock:FindFirstChild("JudgeGlow", true) == nil then
			local core = rock:FindFirstChildWhichIsA("BasePart", true)
			if core then
				local light = Instance.new("PointLight")
				light.Name = "JudgeGlow"
				light.Color = STEEL
				light.Range = 12
				light.Brightness = 1.6
				light.Shadows = false
				light.Parent = core
			end
		end
	end
	for rock in risen do
		if rock.Parent == nil then
			risen[rock] = nil
		end
	end
end

function JudgeRenderer.init(registry)
	controllers = registry
	gui = Instance.new("ScreenGui")
	gui.Name = "JudgeBar"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 4
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
end

function JudgeRenderer.start()
	local playerGui = localPlayer:WaitForChild("PlayerGui")
	gui.Parent = playerGui
	Cutscene.init(playerGui)
	local fx = controllers.EffectsHud.folder() or Workspace
	CollectionService:GetInstanceAddedSignal(Judge.TAG):Connect(track)
	CollectionService:GetInstanceRemovedSignal(Judge.TAG):Connect(untrack)
	for _, model in CollectionService:GetTagged(Judge.TAG) do
		track(model)
	end

	RunService.PreRender:Connect(function()
		local now = Workspace:GetServerTimeNow()
		for model, look in looks do
			if model.Parent == nil then
				untrack(model)
				continue
			end
			local ok, problem = pcall(update, look, now, fx)
			if not ok then
				warnOnce("update", problem)
			end
			local shown, why = pcall(showBar, look, now)
			if not shown then
				warnOnce("bar", why)
			end
		end
		if now - coversAt >= COVER_SCAN then
			coversAt = now
			local ok, problem = pcall(covers, now)
			if not ok then
				warnOnce("covers", problem)
			end
		end
	end)
	-- The coat after the animation step, so no clip undoes it.
	-- Off screen or far away it is posed less often (RenderLod), every frame
	-- in this player's fight; his moves and the cut scene above always run.
	RunService.PreSimulation:Connect(function(dt: number)
		local now = Workspace:GetServerTimeNow()
		local view = RenderLod.view()
		for model, look in looks do
			if model.Parent ~= nil then
				local gate = coatGates[model]
				if gate == nil then
					gate = RenderLod.gate()
					coatGates[model] = gate
				end
				local step = RenderLod.step(gate, view, look.root.Position, REACH, dt, look.fighting)
				if step == nil then
					continue
				end
				local ok, problem = pcall(Coat.update, look, step, now)
				if not ok then
					warnOnce("coat", problem)
				end
			end
		end
	end)
end

return JudgeRenderer
