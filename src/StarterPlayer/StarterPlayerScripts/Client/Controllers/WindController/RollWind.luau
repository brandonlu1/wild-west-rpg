--[[
	WindController.RollWind: a roll's air (user, 2026-12-06: "lets implement
	airflow ribbons for the knife and roll"), for every player's character,
	under the wind rules of Shared.Tables.SwingWind:
	  ribbons  the body tumbles forward once round its hips, so the air wraps
	           round the tumble axis (across the roll) and turns the same way
	           (rule 2: it turns because the move turns). The ribbons ride
	           with the body while it tumbles and are left behind as it
	           comes up, turning on, fast, then slowing.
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
local RIBBONS = { "Ribbon1", "Ribbon2", "Ribbon3" }
local PALE_EVERY = 2 -- every second ribbon is pale blue, the rest white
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

-- Ribbons wrapped round the tumble axis. A forward tumble turns positively
-- about the body's left (UP x the roll's way), and a ribbon trails a turn
-- about its +Y, so each ribbon's +Y is laid along that axis.
local function ribbons(root: BasePart, way: Vector3, spec)
	local axis = UP:Cross(way).Unit
	local aboutAxis = CFrame.fromMatrix(Vector3.zero, axis:Cross(UP), axis, UP)
	local started = os.clock()
	for i = 1, spec.count do
		local along = random:NextNumber(-spec.spread, spec.spread)
		local turned = aboutAxis * CFrame.Angles(0, random:NextNumber(0, TAU), 0)
		local function follow(): CFrame?
			if root.Parent == nil or os.clock() - started > spec.ride then
				return nil -- the body has come up: the air is left behind
			end
			return CFrame.new(root.Position + axis * along) * turned
		end
		local k1 = Vector3.one * random:NextNumber(spec.radius[1], spec.radius[2])
		Pieces.spawn(RIBBONS[1 + (i - 1) % #RIBBONS], CFrame.new(root.Position + axis * along) * turned, k1 * spec.snap, k1, random:NextNumber(spec.life[1], spec.life[2]), {
			colour = if i % PALE_EVERY == 0 then Tuning.FROST.pale else Tuning.FROST.core,
			material = Tuning.MATERIAL.slash,
			look = Tuning.LOOK.lines,
			delay = spec.every * (i - 1),
			sweep = math.rad(spec.sweep),
			follow = follow,
		})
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
	ribbons(root, way, spec.wrap)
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
