--!strict
--[[
	SmokeController.SmokeFx: every smoke and dust puff in the game, drawn
	from the presets and rules in Shared.Tables.Smoke with one soft flipbook
	(VfxArt.SMOKE.wisp). Every effect that throws smoke or dust calls this,
	so the whole game changes look in one place.

	  burst(name, at, options?)   one burst of a preset at `at`
	        options.direction  the way a "cone" goes (a barrel's LookVector)
	        options.scale      bigger and faster (sizes and speeds; lives
	                           grow by its square root)
	        options.count      puffs instead of the preset's
	        options.radius     how far out from `at` a "ring" starts; for a
	                           "spray", the disc its puffs are scattered over
	        options.colour     instead of the preset's
	  cloud(at, size, colour, life?)   a big billowing cloud about `size`
	        studs across (LegendFx.puff's old signature: the Judge fight)
	  dust(colour)   a sand or ground tone made into dust (Smoke rule 5); dark
	        and strongly coloured smoke tones are left as they are
	  style(emitter, colour?)   gives a hand-built ParticleEmitter this look
	        (texture, flipbook, light, fades), keeping its counts and motion

	One Attachment and ParticleEmitter per burst. The attachment is turned
	to each puff's way before that puff is emitted, so one emitter throws a
	ring or a cone. Particles are world space: they stay where they were made.
]]

local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Smoke = require(ReplicatedStorage.Shared.Tables.Smoke)
local VfxArt = require(ReplicatedStorage.Shared.Tables.VfxArt)

export type Options = {
	direction: Vector3?,
	scale: number?,
	count: number?,
	radius: number?,
	colour: Color3?,
}

local SmokeFx = {}

local random = Random.new()
local FRAMES = 16
local MAX_FRAMERATE = 30 -- Roblox plays a flipbook at 30 frames a second at most
local FADE_IN = 0.1 -- share of a puff's life it fades in over (Smoke rule 2)
local GROWN = 0.2 -- share of its life by which it has done three quarters of its growing (rule 3)
local LIGHT_INFLUENCE = 0.9 -- lit by the world, never glowing (rule 7)
local SPIN = 20 -- degrees a second either way
local LINGER = 0.5 -- seconds an emitter outlives its longest puff before it is removed
local NEAR_UP = 0.99 -- a way this close to straight up needs another up hint to aim along

local function sizes(size: { number }, k: number): NumberSequence
	local grown = size[1] + (size[2] - size[1]) * 0.75
	return NumberSequence.new({
		NumberSequenceKeypoint.new(0, size[1] * k),
		NumberSequenceKeypoint.new(GROWN, grown * k),
		NumberSequenceKeypoint.new(1, size[2] * k),
	})
end

local function fades(opacity: number, fadeFrom: number): NumberSequence
	local hold = 1 - opacity
	return NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(FADE_IN, hold),
		NumberSequenceKeypoint.new(fadeFrom, hold),
		NumberSequenceKeypoint.new(1, 1),
	})
end

-- The shared look: the wisp flipbook, played once over the shortest life.
local function look(e: ParticleEmitter, shortestLife: number)
	e.Texture = VfxArt.SMOKE.wisp
	e.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
	e.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
	e.FlipbookFramerate = NumberRange.new(math.min(MAX_FRAMERATE, FRAMES / shortestLife))
	e.LightEmission = 0
	e.LightInfluence = LIGHT_INFLUENCE
	e.Rotation = NumberRange.new(-180, 180)
	e.RotSpeed = NumberRange.new(-SPIN, SPIN)
	e.Orientation = Enum.ParticleOrientation.FacingCamera
end

local function emitter(name: string, at: Vector3, seconds: number): (Attachment, ParticleEmitter)
	local attachment = Instance.new("Attachment")
	attachment.Name = name
	attachment.WorldPosition = at
	local e = Instance.new("ParticleEmitter")
	e.Rate = 0
	e.EmissionDirection = Enum.NormalId.Front
	e.SpreadAngle = Vector2.zero -- each puff's way comes from turning the attachment
	e.Parent = attachment
	attachment.Parent = Workspace.Terrain
	Debris:AddItem(attachment, seconds + LINGER)
	return attachment, e
end

-- Emits one puff from `from` along `way`.
local function emitAlong(attachment: Attachment, e: ParticleEmitter, from: Vector3, way: Vector3)
	local hint = if math.abs(way.Unit.Y) > NEAR_UP then Vector3.zAxis else Vector3.yAxis
	attachment.WorldCFrame = CFrame.lookAt(from, from + way, hint)
	e:Emit(1)
end

-- A random way within `spread` degrees of `centre`.
local function within(centre: Vector3, spread: number): Vector3
	local hint = if math.abs(centre.Unit.Y) > NEAR_UP then Vector3.zAxis else Vector3.yAxis
	local spin = CFrame.lookAt(Vector3.zero, centre, hint)
	local tilt = math.rad(spread) * math.sqrt(random:NextNumber())
	local around = random:NextNumber(0, 2 * math.pi)
	return (spin * CFrame.Angles(0, 0, around) * CFrame.Angles(tilt, 0, 0)).LookVector
end

-- Where puff `i` of `count` starts and which way it goes.
local function aim(preset: Smoke.Preset, at: Vector3, options: Options, i: number, count: number): (Vector3, Vector3)
	if preset.pattern == "cone" then
		return at, within(options.direction or Vector3.yAxis, preset.spread)
	elseif preset.pattern == "ring" then
		local angle = 2 * math.pi * (i + random:NextNumber(-0.3, 0.3)) / count
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local tilt = math.rad(random:NextNumber(0, preset.spread))
		return at + out * (options.radius or 0), out * math.cos(tilt) + Vector3.yAxis * math.sin(tilt)
	elseif preset.pattern == "spray" then
		-- Scattered over a disc `radius` across the ground round `at`.
		local angle = random:NextNumber(0, 2 * math.pi)
		local reach = (options.radius or 0) * math.sqrt(random:NextNumber())
		local from = at + Vector3.new(math.cos(angle), 0, math.sin(angle)) * reach
		return from, within(Vector3.yAxis, preset.spread)
	end
	error(`Smoke preset pattern {preset.pattern} is not one of cone, ring, spray`)
end

function SmokeFx.burst(name: string, at: Vector3, options: Options?)
	local preset = Smoke.PRESETS[name]
	assert(preset, `no smoke preset called {name}`)
	local o: Options = options or {}
	local k = o.scale or 1
	local lifeScale = math.sqrt(k)
	local shortest, longest = preset.life[1] * lifeScale, preset.life[2] * lifeScale
	local haze = preset.haze
	local lasts = if haze then math.max(longest, haze.life * lifeScale) else longest
	local attachment, e = emitter(`Smoke_{name}`, at, lasts)
	look(e, shortest)
	e.Color = ColorSequence.new(o.colour or preset.colour)
	e.Lifetime = NumberRange.new(shortest, longest)
	e.Speed = NumberRange.new(preset.speed[1] * k, preset.speed[2] * k)
	e.Size = sizes(preset.size, k)
	e.Transparency = fades(preset.opacity, preset.fadeFrom)
	e.Drag = preset.drag
	e.Acceleration = Vector3.new(0, preset.rise, 0)
	local lift = Vector3.new(0, (preset.lift or 0) * k, 0)
	local count = o.count or preset.count
	for i = 1, count do
		local from, way = aim(preset, at, o, i, count)
		emitAlong(attachment, e, from + lift, way)
	end
	if haze then
		-- The faint haze left hanging where the shot was fired: the same emitter, retuned.
		e.Lifetime = NumberRange.new(haze.life * lifeScale)
		e.Speed = NumberRange.new(haze.speed * k)
		e.Size = sizes(haze.size, k)
		e.Transparency = fades(haze.opacity, preset.fadeFrom)
		emitAlong(attachment, e, at + lift, o.direction or Vector3.yAxis)
	end
end

function SmokeFx.dust(colour: Color3): Color3
	local _, saturation, brightness = colour:ToHSV()
	if brightness < Smoke.DARK_TONE or saturation > Smoke.VIVID_TONE then
		return colour
	end
	return Smoke.DUST:Lerp(colour, Smoke.TONE_KEPT)
end

function SmokeFx.cloud(at: Vector3, size: number, colour: Color3, life: number?)
	local c = Smoke.CLOUD
	local count = math.clamp(math.round(size / c.studsPerPuff), c.fewest, c.most)
	local seconds = math.max(c.shortest, (life or 0.8) * c.longer)
	local attachment, e = emitter("Smoke_cloud", at, seconds * 1.15)
	look(e, seconds * 0.85)
	e.Color = ColorSequence.new(colour)
	e.Lifetime = NumberRange.new(seconds * 0.85, seconds * 1.15)
	e.Speed = NumberRange.new(size * c.speed[1], size * c.speed[2])
	e.Size = sizes({ size * c.size[1], size * c.size[2] }, 1)
	e.Transparency = fades(c.opacity, c.fadeFrom)
	e.Drag = c.drag
	e.Acceleration = Vector3.new(0, c.rise, 0)
	for _ = 1, count do
		local scatter = Vector3.new(random:NextNumber(-1, 1), random:NextNumber(-0.3, 0.5), random:NextNumber(-1, 1))
		emitAlong(attachment, e, at + scatter * size * c.offset, within(Vector3.yAxis, 70))
	end
end

function SmokeFx.style(e: ParticleEmitter, colour: Color3?)
	local first = e.Transparency.Keypoints[1].Value
	look(e, e.Lifetime.Min)
	e.Transparency = fades(math.clamp(1 - first, 0.3, 0.9), 0.45)
	if colour then
		e.Color = ColorSequence.new(colour)
	end
end

return SmokeFx
