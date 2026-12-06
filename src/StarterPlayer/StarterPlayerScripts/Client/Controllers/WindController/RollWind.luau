--[[
	WindController.RollWind: a roll's air, for every player's character, under
	the wind rules of Shared.Tables.SwingWind (user, 2026-12-06: "lets
	implement airflow ribbons for the knife and roll", then "i want the roll
	to have the wind around the player in like a 3D manner, look at how wind
	burst work in genshin"; preview https://claude.ai/artifact/7P7Tc6iRhWDSjjza7RLD4a):
	  bands    the body tumbles forward once round its hips, so the air wraps
	           round it and turns the same way (rule 2: it turns because the
	           move turns). Like Kazuha's skill: wide pale bands with a white
	           edge, a tight ring round the body and wider bands outside, on
	           axes leaning off the tumble axis so they cross in front of and
	           behind the body (round the tumble axis alone they were edge-on
	           to the camera behind the player). They ride with the body while
	           it tumbles and are left behind as it comes up, turning on, fast,
	           then slowing.
	  wake     straight speed lines lying flat on the ground behind the dive,
	           running back the way the body came (rules 1 and 7).
	  dust     a little where the right shoulder meets the ground. A roll is a
	           routine move (roll rulebook R11: dust on the contact frame;
	           small dust, no camera shake).
	Numbers and timing: Tables.SwingWind.ROLL.

	A roll shows as the character's RollStart and RollDir attributes
	(Shared.Movement.Roll). The predicting client writes RollStart first and
	the server's copy replicates a moment later, so a second change soon after
	the first is the same roll and is skipped.

	RollWind.start()   watches every player's character
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local LegendFx = require(script.Parent.Parent.BrandController.LegendFx)
local Pieces = require(script.Parent.Pieces)
local Config = require(ReplicatedStorage.Shared.Movement.Config)
local Tuning = require(ReplicatedStorage.Shared.Tables.SwingWind)

local RollWind = {}

local UP = Vector3.yAxis
local TAU = math.pi * 2
local AXIS_NEAR_UP = 0.95 -- |cos| above which an axis counts as straight up (pick another helper)
local SAME_ROLL = Config.Roll.cooldown / 2 -- seconds: a RollStart change this soon after the last is the same roll
local GROUND_SEARCH = 12 -- studs down from the hips to look for the ground
local WAKE_LIFT = 0.05 -- studs the wake sits above the ground (no flicker)
local DUST_LIFT = 0.2 -- studs the contact ring sits above the ground

local random = Random.new()
local lastRoll: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any

local function groundBelow(at: Vector3): Vector3?
	local params = LegendFx.groundParams() -- already skips every player's character
	params:AddToFilter({ Pieces.folder() })
	local hit = Workspace:Raycast(at + UP * 2, -UP * GROUND_SEARCH, params)
	return hit and hit.Position
end

-- A rotation whose +Y is `axis` (a unit vector).
local function aboutAxis(axis: Vector3, way: Vector3): CFrame
	local helper = if math.abs(axis:Dot(UP)) < AXIS_NEAR_UP then UP else way
	local z = axis:Cross(helper).Unit
	return CFrame.fromMatrix(Vector3.zero, axis:Cross(z), axis, z)
end

-- The wind bands round the tumbling body: each a pale sheet and its white
-- edge, on an axis leaning off the tumble axis (the body's left, UP x the
-- roll's way) towards or against the roll's way, so they cross in front of
-- and behind the body from any camera. A forward tumble turns positively
-- about the body's left and every axis keeps a part of it, so each band
-- (which trails a turn about its +Y) turns with the body.
local function bands(root: BasePart, way: Vector3, spec)
	local left = UP:Cross(way).Unit
	local started = os.clock()
	for i, band in spec.list do
		local tilt = math.rad(band.tilt)
		local axis = (left * math.cos(tilt) + way * math.sin(tilt)).Unit
		local along = random:NextNumber(-spec.spread, spec.spread)
		local turned = aboutAxis(axis, way) * CFrame.Angles(0, random:NextNumber(0, TAU), 0)
		local function follow(): CFrame?
			if root.Parent == nil or os.clock() - started > spec.ride then
				return nil -- the body has come up: the air is left behind
			end
			return CFrame.new(root.Position + axis * along) * turned
		end
		local origin = CFrame.new(root.Position + axis * along) * turned
		local k1 = Vector3.one * random:NextNumber(band.radius[1], band.radius[2])
		local life = random:NextNumber(spec.life[1], spec.life[2])
		for _, layer in { { band.mesh, Tuning.FROST.band, Tuning.LOOK.bandSheet }, { band.mesh .. "Edge", Tuning.FROST.core, Tuning.LOOK.bandEdge } } do
			Pieces.spawn(layer[1], origin, k1 * spec.snap, k1, life, {
				colour = layer[2],
				material = Tuning.MATERIAL.slash,
				look = layer[3],
				delay = spec.every * (i - 1),
				sweep = math.rad(spec.sweep),
				follow = follow,
			})
		end
	end
end

-- The wake: speed lines flat on the ground, running back the way the roll came.
local function wake(at: Vector3, way: Vector3, spec)
	local ground = groundBelow(at)
	if ground == nil then
		return
	end
	local origin = CFrame.lookAt(ground + UP * WAKE_LIFT, ground + UP * WAKE_LIFT + way) -- the Wake runs back along its +Z
	Pieces.spawn("Wake", origin, spec.from, spec.to, spec.life, {
		colour = Tuning.FROST.core,
		material = Tuning.MATERIAL.slash,
		look = Tuning.LOOK.lines,
	})
end

-- A little dust where the shoulder meets the ground.
local function dust(root: BasePart, spec)
	if root.Parent == nil then
		return
	end
	local ground = groundBelow(root.Position)
	if ground then
		LegendFx.ring(ground + UP * DUST_LIFT, spec.ring, Tuning.SAND[1], true, spec.ringLife)
		LegendFx.puff(ground + UP * spec.puff / 2, spec.puff, Tuning.SAND, spec.ringLife * 2)
	end
end

-- The roll's air, once it is under way: the way it goes is read here, not
-- when RollStart changes, as RollDir may be written after it.
local function begin(character: Model)
	local root = character:FindFirstChild("HumanoidRootPart")
	local dir = character:GetAttribute("RollDir")
	if not (root and root:IsA("BasePart")) then
		return -- the character went away
	end
	if typeof(dir) ~= "Vector3" then
		warn(`[RollWind] {character.Name} rolled with no RollDir`)
		return
	end
	local way = Vector3.new(dir.X, 0, dir.Z)
	if way.Magnitude < 1e-3 then
		warn(`[RollWind] {character.Name} rolled with a vertical RollDir`)
		return
	end
	way = way.Unit
	local spec = Tuning.ROLL
	bands(root, way, spec.bands)
	wake(root.Position, way, spec.wake)
	task.delay(spec.dust.at, dust, root, spec.dust)
end

local function onRollStart(character: Model)
	if character:GetAttribute("RollStart") == nil then
		return
	end
	local now = os.clock()
	local last = lastRoll[character]
	if last and now - last < SAME_ROLL then
		return -- the server confirming the roll this client already drew
	end
	lastRoll[character] = now
	task.delay(Tuning.ROLL.at, begin, character)
end

local function watch(character: Model)
	character:GetAttributeChangedSignal("RollStart"):Connect(function()
		onRollStart(character)
	end)
end

local function watchPlayer(player: Player)
	if player.Character then
		watch(player.Character)
	end
	player.CharacterAdded:Connect(watch)
end

function RollWind.start()
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
	Players.PlayerAdded:Connect(watchPlayer)
end

return RollWind
