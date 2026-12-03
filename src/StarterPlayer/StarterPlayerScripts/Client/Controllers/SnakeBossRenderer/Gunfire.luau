--!strict
--[[
	Gunfire: what Old Rattlebarrel's gun looks like while it fires (user,
	2026-12-03: "add the gun fire effect when the gun fires"). Realistic, as
	the game's weapons are (user, 2026-12-01: no star flashes, no slash
	trails; like the long guns' flame and gunsmoke, EffectsHud LongGunArt),
	at a gatling's size and rate:
	  Flame   every round (SnakeBoss.AUTO.rate a second) a short orange flame
	          out of the muzzle with a pale core, for a frame or two, each a
	          little longer or shorter and turned a little differently
	  Light   a warm light at the muzzle, flickering with the flame
	  Smoke   grey gunsmoke rolling off the muzzle as it fires, rising and
	          thinning; a thin wisp keeps curling off it a moment after
	  Brass   a spent case thrown out of the gun's right side every round,
	          tumbling down to the sand, one bounce, and gone
	The barrels spinning is Look's. The server's bullets still draw their
	tracers (EffectsHud), but not the pistols' flash: this is the gun's.

	Everything is made once and moved every frame, never a part a round.

	  Gunfire.new(): State
	  Gunfire.update(g, fx, firing, muzzle, along, side, ground, now, dt)
	      firing: whether the gun fires now (Look's firingAt); muzzle: where
	      the rounds leave (nil: the gun is down); along: out of the barrels
	      (unit); side: the gun's right; ground: the sand's height under it
	  Gunfire.hide(g)       everything off at once (the boss hidden)
	  Gunfire.destroy(g)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local SnakeBoss = require(ReplicatedStorage.Shared.Monsters.SnakeBoss)

local Gunfire = {}

local S = SnakeBoss.SCALE
local UP = Vector3.new(0, 1, 0)
local SMOKE_TEXTURE = "rbxasset://textures/particles/smoke_main.dds" -- Roblox's own smoke, as MovementController's dust

local LOOK = {
	-- Studs at scale 1 (times SnakeBoss.SCALE).
	flame = {
		length = { 0.7, 1.2 }, -- about twice its width, as the long guns' (LongGunArt)
		width = 0.4,
		seconds = 0.03, -- a frame or two (two at 60 fps)
		colour = Color3.fromRGB(255, 170, 66),
		core = Color3.fromRGB(255, 232, 176),
	},
	light = { colour = Color3.fromRGB(255, 186, 110), bright = 2.2, dim = 0.5, range = 12 }, -- a warm blink, not a lamp on its body
	smoke = { rate = 24, wisp = 6, linger = 1.2, colour = Color3.fromRGB(178, 174, 166) },
	brass = {
		count = 20, -- cases in flight at most (AUTO.rate x life)
		size = Vector3.new(0.13, 0.13, 0.34),
		colour = Color3.fromRGB(206, 160, 70),
		back = 3.0, -- studs back from the muzzle they leave (the gun's breech)
		out = { 9, 14 }, -- studs a second out of its right side ...
		up = { 6, 10 }, -- ... and up
		spin = 22, -- radians a second, tumbling
		fall = 110, -- studs a second each second
		bounce = 0.3,
		life = 1.5, -- seconds, then gone
	},
}

type Case = {
	part: Part,
	at: Vector3,
	vel: Vector3,
	rot: CFrame,
	spin: Vector3,
	born: number,
	bounced: boolean,
	live: boolean,
}

export type State = {
	folder: Folder,
	outer: Part,
	core: Part,
	glow: Attachment,
	light: PointLight,
	puffAt: Attachment,
	smoke: ParticleEmitter,
	cases: { Case },
	nextCase: number,
	round: number,
	was: boolean, -- firing last frame
	flameUntil: number,
	flameLength: number,
	flameRoll: number,
	linger: number, -- seconds of wisp left after it stops
}

local rng = Random.new()

local function piece(name: string, shape: Enum.PartType, colour: Color3, material: Enum.Material, parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape
	p.Size = Vector3.one * 0.2
	p.Color = colour
	p.Material = material
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Transparency = 1
	p.Parent = parent
	return p
end

function Gunfire.new(): State
	local folder = Instance.new("Folder")
	folder.Name = "SnakeBossGunfire"
	local F = LOOK.flame
	local outer = piece("Flame", Enum.PartType.Block, F.colour, Enum.Material.Neon, folder)
	local core = piece("FlameCore", Enum.PartType.Block, F.core, Enum.Material.Neon, folder)

	local glow = Instance.new("Attachment")
	glow.Name = "SnakeBossGunLight"
	local light = Instance.new("PointLight")
	light.Color = LOOK.light.colour
	light.Range = LOOK.light.range
	light.Brightness = LOOK.light.bright
	light.Shadows = false
	light.Enabled = false
	light.Parent = glow
	glow.Parent = Workspace.Terrain

	local puffAt = Instance.new("Attachment")
	puffAt.Name = "SnakeBossGunSmoke"
	local smoke = Instance.new("ParticleEmitter")
	smoke.Texture = SMOKE_TEXTURE
	smoke.Color = ColorSequence.new(LOOK.smoke.colour)
	smoke.LightInfluence = 0.6
	smoke.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.5),
		NumberSequenceKeypoint.new(0.4, 0.7),
		NumberSequenceKeypoint.new(1, 1),
	})
	smoke.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.5 * S),
		NumberSequenceKeypoint.new(1, 2.4 * S),
	})
	smoke.Lifetime = NumberRange.new(1.0, 1.8)
	smoke.Speed = NumberRange.new(3, 7)
	smoke.SpreadAngle = Vector2.new(18, 18)
	smoke.EmissionDirection = Enum.NormalId.Top
	smoke.Acceleration = Vector3.new(0, 2.5, 0)
	smoke.Drag = 2
	smoke.Rotation = NumberRange.new(0, 360)
	smoke.RotSpeed = NumberRange.new(-40, 40)
	smoke.Rate = 0
	smoke.Parent = puffAt
	puffAt.Parent = Workspace.Terrain

	local B = LOOK.brass
	local cases: { Case } = {}
	for i = 1, B.count do
		local part = piece("Brass", Enum.PartType.Block, B.colour, Enum.Material.Metal, folder)
		part.Size = B.size * S
		table.insert(cases, {
			part = part,
			at = Vector3.zero,
			vel = Vector3.zero,
			rot = CFrame.identity,
			spin = Vector3.zero,
			born = 0,
			bounced = false,
			live = false,
		})
	end

	return {
		folder = folder,
		outer = outer,
		core = core,
		glow = glow,
		light = light,
		puffAt = puffAt,
		smoke = smoke,
		cases = cases,
		nextCase = 1,
		round = -1,
		was = false,
		flameUntil = -math.huge,
		flameLength = F.length[1],
		flameRoll = 0,
		linger = 0,
	}
end

-- A frame with its up along `up` and its right as near `right` as it can be.
local function frameUp(at: Vector3, up: Vector3, right: Vector3): CFrame
	local x = right - up * right:Dot(up)
	if x.Magnitude < 1e-3 then
		x = up:Cross(Vector3.zAxis)
		if x.Magnitude < 1e-3 then
			x = Vector3.xAxis
		end
	end
	return CFrame.fromMatrix(at, x.Unit, up)
end

-- A frame looking along `along` (its -Z), its right as near `side` as it
-- can be (CFrame.lookAt has no right way round when the gun points
-- straight up: Cloudburst).
local function frameAlong(at: Vector3, along: Vector3, side: Vector3): CFrame
	local right = side - along * side:Dot(along)
	if right.Magnitude < 1e-3 then
		right = along:Cross(UP)
		if right.Magnitude < 1e-3 then
			right = Vector3.xAxis
		end
	end
	right = right.Unit
	return CFrame.fromMatrix(at, right, (-along):Cross(right))
end

local function eject(g: State, muzzle: Vector3, along: Vector3, side: Vector3, now: number)
	local B = LOOK.brass
	local case = g.cases[g.nextCase]
	g.nextCase = g.nextCase % #g.cases + 1
	local right = side - along * side:Dot(along)
	right = if right.Magnitude > 1e-3 then right.Unit else UP:Cross(along)
	case.at = muzzle - along * (B.back * S) + right * (0.3 * S)
	case.vel = right * rng:NextNumber(B.out[1], B.out[2]) + UP * rng:NextNumber(B.up[1], B.up[2]) + along * rng:NextNumber(-2, 2)
	case.rot = CFrame.fromAxisAngle(rng:NextUnitVector(), rng:NextNumber(0, math.pi))
	case.spin = rng:NextUnitVector() * B.spin
	case.born = now
	case.bounced = false
	case.live = true
	case.part.Transparency = 0
end

function Gunfire.update(g: State, fx: Instance, firing: boolean, muzzle: Vector3?, along: Vector3, side: Vector3, ground: number, now: number, dt: number)
	if g.folder.Parent ~= fx then
		g.folder.Parent = fx
	end
	dt = math.min(dt, 0.05)
	local F = LOOK.flame
	local on = firing and muzzle ~= nil

	-- A round this frame: the first frame it fires, then AUTO.rate a second.
	local round = math.floor(now * SnakeBoss.AUTO.rate)
	if on and (round ~= g.round or not g.was) then
		g.round = round
		g.flameUntil = now + F.seconds
		g.flameLength = rng:NextNumber(F.length[1], F.length[2]) * S
		g.flameRoll = rng:NextNumber(0, math.pi)
		eject(g, muzzle :: Vector3, along, side, now)
	end
	g.was = on

	local parts: { BasePart } = {}
	local frames: { CFrame } = {}

	-- The flame, a frame or two each round.
	local flame = on and now < g.flameUntil
	if flame then
		local at = muzzle :: Vector3
		local base = frameAlong(at, along, side) * CFrame.Angles(0, 0, g.flameRoll)
		local length, width = g.flameLength, F.width * S
		g.outer.Size = Vector3.new(width, width, length)
		g.core.Size = Vector3.new(width * 0.5, width * 0.5, length * 0.55)
		table.insert(parts, g.outer)
		table.insert(frames, base * CFrame.new(0, 0, -length / 2))
		table.insert(parts, g.core)
		table.insert(frames, base * CFrame.new(0, 0, -length * 0.275))
		g.outer.Transparency = 0.15
		g.core.Transparency = 0.05
	else
		g.outer.Transparency = 1
		g.core.Transparency = 1
	end

	-- The light, flickering with it.
	g.light.Enabled = on
	if on then
		local at = muzzle :: Vector3
		g.glow.WorldPosition = at + along * (0.6 * S)
		g.light.Brightness = if flame then LOOK.light.bright else LOOK.light.dim
	end

	-- The smoke: rolling off while it fires, a wisp a moment after.
	if on then
		g.linger = LOOK.smoke.linger
	else
		g.linger = math.max(g.linger - dt, 0)
	end
	if muzzle and (on or g.linger > 0) then
		g.puffAt.WorldCFrame = frameUp(muzzle, along, side)
		g.smoke.Rate = if on then LOOK.smoke.rate else LOOK.smoke.wisp * g.linger / LOOK.smoke.linger
	else
		g.smoke.Rate = 0
	end

	-- The brass, tumbling down to the sand.
	local B = LOOK.brass
	local rest = ground + B.size.X * S * 0.5
	for _, case in g.cases do
		if not case.live then
			continue
		end
		if now - case.born >= B.life then
			case.live = false
			case.part.Transparency = 1
			continue
		end
		case.vel -= UP * (B.fall * dt)
		case.at += case.vel * dt
		if case.at.Y <= rest then
			case.at = Vector3.new(case.at.X, rest, case.at.Z)
			if not case.bounced and case.vel.Y < -4 then
				case.bounced = true
				case.vel = Vector3.new(case.vel.X * 0.4, -case.vel.Y * B.bounce, case.vel.Z * 0.4)
				case.spin *= 0.5
			else
				case.vel = Vector3.zero
				case.spin = Vector3.zero
			end
		end
		if case.spin.Magnitude > 1e-3 then
			case.rot = CFrame.fromAxisAngle(case.spin.Unit, case.spin.Magnitude * dt) * case.rot
		end
		table.insert(parts, case.part)
		table.insert(frames, CFrame.new(case.at) * case.rot)
	end

	if #parts > 0 then
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

function Gunfire.hide(g: State)
	g.was = false
	g.linger = 0
	g.outer.Transparency = 1
	g.core.Transparency = 1
	g.light.Enabled = false
	g.smoke.Rate = 0
	for _, case in g.cases do
		case.live = false
		case.part.Transparency = 1
	end
end

function Gunfire.destroy(g: State)
	g.folder:Destroy()
	g.glow:Destroy()
	g.puffAt:Destroy()
end

return Gunfire
