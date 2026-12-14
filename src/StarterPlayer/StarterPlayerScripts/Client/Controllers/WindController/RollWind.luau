--!strict
--[[
	WindController.RollWind: a roll's air, for every player's character, under
	the wind rules of Shared.Tables.SwingWind. Soft and real (user,
	2026-12-14: "use one of the softer and more subtle wind effects and use
	that to just show air movement when we roll instead of the 3D shit"; the
	3D wind bands and the wake lines are gone):
	  wisps  soft see-through streaks of air (VfxArt.AIR.wisp, the "soft wind
	         wisps" look) thrown off the tumbling body along the roll. Each
	         leaves at a share of the body's speed and slows, so the body pulls
	         away from its own air (rule 1: the air goes the way the push went;
	         a law of air: ride, then release). They face the camera with their
	         head along their motion (Orientation VelocityParallel), so they
	         never go edge-on.
	  dust   a little where the right shoulder meets the ground (roll rulebook
	         R11: dust on the contact frame; small, no camera shake).
	Numbers and timing: Tables.SwingWind.ROLL. Preview:
	tools/animations/mocap/review (the realistic movement page).

	A roll shows as the character's RollStart and RollDir attributes
	(Shared.Movement.Roll). The predicting client writes RollStart first and
	the server's copy replicates a moment later, so a second change soon after
	the first is the same roll and is skipped.

	RollWind.start()   watches every player's character
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local LegendFx = require(script.Parent.Parent.BrandController.LegendFx)
local Pieces = require(script.Parent.Pieces)
local Config = require(ReplicatedStorage.Shared.Movement.Config)
local Tuning = require(ReplicatedStorage.Shared.Tables.SwingWind)
local VfxArt = require(ReplicatedStorage.Shared.Tables.VfxArt)

local RollWind = {}

type AirSpec = typeof(Tuning.ROLL.air)
type DustSpec = typeof(Tuning.ROLL.dust)

local UP = Vector3.yAxis
local SAME_ROLL = Config.Roll.cooldown / 2 -- seconds: a RollStart change this soon after the last is the same roll
local GROUND_SEARCH = 12 -- studs down from the hips to look for the ground
local DUST_LIFT = 0.2 -- studs the contact ring sits above the ground
local FRAMES = 16 -- the wisp flipbook's drawings (Grid4x4)
local LINGER = 0.5 -- seconds the emitter outlives its last wisp
local STILL = 0.1 -- studs a second: a wisp this slow takes the roll's way instead of its own

local random = Random.new()
local lastRoll: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any

local function groundBelow(at: Vector3): Vector3?
	local params = LegendFx.groundParams() -- already skips every player's character
	params:AddToFilter({ Pieces.folder() }) -- and the swings' wind
	local hit = Workspace:Raycast(at + UP * 2, -UP * GROUND_SEARCH, params)
	return hit and hit.Position
end

-- One emitter for one roll's wisps, in world space where the roll began.
local function wispEmitter(spec: AirSpec, texture: string): (Attachment, ParticleEmitter)
	local attachment = Instance.new("Attachment")
	attachment.Name = "RollAir"
	local e = Instance.new("ParticleEmitter")
	e.Texture = texture
	e.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
	e.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
	e.FlipbookFramerate = NumberRange.new(FRAMES / spec.life[1]) -- played once over the shortest life
	e.Lifetime = NumberRange.new(spec.life[1], spec.life[2])
	local size = (spec.size[1] + spec.size[2]) / 2
	local vary = (spec.size[2] - spec.size[1]) / 2
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size, vary), NumberSequenceKeypoint.new(1, size, vary) })
	e.Transparency = NumberSequence.new(spec.transparency) -- the drawing fades itself
	e.Color = ColorSequence.new(spec.colour)
	e.LightEmission = 0
	e.LightInfluence = spec.lightInfluence
	e.Orientation = Enum.ParticleOrientation.VelocityParallel
	e.Drag = spec.drag
	e.Rate = 0
	e.EmissionDirection = Enum.NormalId.Front
	e.SpreadAngle = Vector2.zero -- each wisp's way comes from turning the attachment
	e.Parent = attachment
	attachment.Parent = Workspace.Terrain
	Debris:AddItem(attachment, spec.every * (spec.count - 1) + spec.life[2] + LINGER)
	return attachment, e
end

-- The wisps: one every `every` seconds from somewhere round the tumbling
-- torso, carried along the roll at a share of the body's speed and drifting
-- out to its side.
local function wisps(character: Model, root: BasePart, way: Vector3, spec: AirSpec, texture: string)
	local attachment, e = wispEmitter(spec, texture)
	local left = UP:Cross(way).Unit
	for i = 1, spec.count do
		if i > 1 then
			task.wait(spec.every)
		end
		local torso = character:FindFirstChild("UpperTorso")
		if character.Parent == nil or not (torso and torso:IsA("BasePart")) then
			return -- the character went away mid-roll
		end
		local side = random:NextNumber(-1, 1)
		local from = torso.Position
			+ left * side * spec.spread
			+ UP * random:NextNumber(-1, 1) * spec.spread * spec.rise
			+ way * random:NextNumber(-0.5, 0.5) * spec.spread
		local speed = (root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)).Magnitude
		local velocity = way * spec.carry * speed + left * math.sign(side) * spec.out
		local dir = if velocity.Magnitude > STILL then velocity.Unit else way
		attachment.WorldCFrame = CFrame.lookAt(from, from + dir, UP)
		e.Speed = NumberRange.new(velocity.Magnitude)
		e:Emit(1)
	end
end

-- A little dust where the shoulder meets the ground.
local function dust(root: BasePart, spec: DustSpec)
	if root.Parent == nil then
		return
	end
	local ground = groundBelow(root.Position)
	if ground then
		LegendFx.dustRing(ground + UP * DUST_LIFT, spec.ring, Tuning.SAND[1])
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
	task.delay(spec.dust.at, dust, root, spec.dust)
	local texture = VfxArt.AIR.wisp
	if texture ~= nil then
		wisps(character, root, way, spec.air, texture)
	end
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
	if VfxArt.AIR.wisp == nil then
		warn("[RollWind] VfxArt.AIR.wisp is not uploaded yet: rolls throw dust but no air")
	end
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
	Players.PlayerAdded:Connect(watchPlayer)
end

return RollWind
