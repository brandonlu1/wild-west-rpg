--!strict
--[[
	TarantulaRenderer.Look: one Desert Tarantula drawn on this device, posed
	every frame by code (no animation clips), from the Blender pieces
	(tools/monsters/tarantula.py; ReplicatedStorage.Art.tarantula once
	ArtService has loaded them, plain blocks of the same sizes until then).

	  Legs    eight, each a femur, tibia and tarsus: two-bone IK to the ankle
	          and the foot part coming down at Tarantula.ANKLE
	          (Tarantula.legPoints), the same as the Blender renders. On the
	          ground the feet are planted in the world and step in two
	          alternating sets (right I, left II, right III, left IV and the
	          rest), stop-and-go like the real thing. Otherwise the pose puts
	          them: over the burrow's rim, thrown forward in a leap, wrapped
	          round a player, raised in the threat pose.
	  Palps   the two short front "legs" tap the ground ahead as it walks.
	  Fangs   folded back under the jaws; swung down and out to bite.
	  Body    rears (the threat pose before a bite), ducks into the strike,
	          crouches before a pounce; the abdomen swings at the waist.

	Where it is comes from the server model's attributes (Shared.Monsters
	.Tarantula has the list): the burrow pose from Burrow and Facing, the
	leaps from LeapFrom/LeapTo/LeapAt/LeapFor/LeapHeight (the same arc the
	server flies), the cling from the player's character on THIS device (so
	it sits on them, not a network step behind), and on the ground the
	server's root. Moving from one of those to another, it blends over BLEND
	seconds.

	Every shape is at scale 1 (Tarantula, TarantulaMesh) and the kind scales
	it. The parts sit inside the server's model, so the hit flash covers them;
	none of them collide or answer raycasts (the hitboxes do that). All of it
	is matte (Plaster) but the glossy eyes.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local GroundRay = require(ReplicatedStorage.Shared.Util.GroundRay)
local Tarantula = require(ReplicatedStorage.Shared.Monsters.Tarantula)
local TarantulaMesh = require(ReplicatedStorage.Shared.Tables.TarantulaMesh)

local Look = {}

local MESH = TarantulaMesh.pieces
local GROUPS = { 1, 2, 1, 2 } -- right legs I..IV; the left take the other set
local STEP_REACH = 1.0 -- studs (scale 1) a foot may drift from rest before it steps
local STEP_REACH_MAX = 2.0 -- moving fast, up to this far
local STEP_HEIGHT = 0.65
local STEP_BOB = 0.08
local STEP_ROLL = 0.03
local BLEND = 0.16 -- seconds from one way of placing it to another
local WHITE = Color3.new(1, 1, 1)
local WARN = Color3.fromRGB(214, 58, 46)
local PI = math.pi

-- The block stand-ins' colours (the meshes carry their own).
local BLOCK: { [string]: Color3 } = {
	Carapace = Color3.fromRGB(178, 150, 108),
	Eyes = Color3.fromRGB(24, 18, 18),
	Chelicerae = Color3.fromRGB(64, 48, 38),
	Sternum = Color3.fromRGB(38, 30, 26),
	Abdomen = Color3.fromRGB(56, 38, 30),
	Fang = Color3.fromRGB(22, 16, 14),
	Femur = Color3.fromRGB(46, 36, 31),
	Tibia = Color3.fromRGB(46, 36, 31),
	Tarsus = Color3.fromRGB(46, 36, 31),
}
local BODY_PIECES = { "Carapace", "Eyes", "Chelicerae", "Sternum" }

-- Poses, right legs I..IV at scale 1 (the left mirror x).
local LEAP_FEET = { -- body space: thrown forward and wide, fangs out
	Vector3.new(2.1, 2.2, -4.2),
	Vector3.new(3.4, 1.4, -2.8),
	Vector3.new(3.6, 0.2, -0.4),
	Vector3.new(2.4, -0.4, 2.4),
}
local LEAP_PALP = Vector3.new(0.6, 1.6, -3.6)
local TUCK_FEET = { -- body space: springing off backwards
	Vector3.new(2.0, -0.2, -3.6),
	Vector3.new(2.9, -0.3, -2.0),
	Vector3.new(3.0, -0.3, 0.2),
	Vector3.new(2.3, -0.3, 2.2),
}
local THREAT_FEET = { Vector3.new(1.9, 2.4, -5.0), Vector3.new(3.1, 1.9, -3.4) } -- body space: legs I up ahead of the face, II up and out
local THREAT_PALP = Vector3.new(0.9, 1.5, -4.0)
local THREAT = { lift = 0.3, pitch = -0.7, abdPitch = -0.55 } -- the front up ~40 degrees (tools/monsters/tarantula.py "threat")
local SLAM_FEET = { Vector3.new(1.7, 0, -5.0), Vector3.new(3.0, 0, -3.6) } -- base space: where they come down
local RIM_FEET = { -- hole frame: lurking, legs I and II out over the lip, III and IV braced inside (tools/monsters/tarantula.py "burrow")
	Vector3.new(1.4, 0.3, -2.3),
	Vector3.new(1.9, 0.12, -1.05),
	Vector3.new(1.45, -1.1, 0.35),
	Vector3.new(1.1, -1.9, 1.15),
}
local RIM_PALP = Vector3.new(0.5, 0.32, -2.05)
-- Into a hole (from a tunnel, a dive or a respawn): it comes up to the rim
-- from this much deeper (scale 1) over PEEK_UP seconds, legs and all.
local PEEK_SINK = 1.0
local PEEK_UP = 0.6

type Leg = {
	hip: Vector3, -- body frame, scale 1
	rest: Vector3, -- base frame, scale 1
	lengths: { number },
	side: number,
	group: number, -- 1 or 2; 0 = a pedipalp
	thick: number,
	ankle: number,
	foot: Vector3, -- world, as drawn
	held: Vector3, -- posed: the foot in the drawn base's space (so it rides along)
	from: Vector3,
	to: Vector3,
	stepT: number?,
	femur: BasePart,
	tibia: BasePart,
	tarsus: BasePart,
}

export type Event = { kind: string, at: Vector3 }

export type Look = {
	model: Model,
	root: BasePart,
	kind: Tarantula.Kind,
	meshes: boolean,
	folder: Model,
	shown: boolean,
	body: { { part: BasePart, at: Vector3 } },
	eyes: BasePart,
	abdomen: BasePart,
	fangs: { BasePart },
	legs: { Leg },
	lift: number,
	pitch: number,
	abdPitch: number,
	fang: number,
	roll: number,
	glow: number,
	facing: Vector3,
	planted: boolean,
	key: string,
	shownBase: CFrame,
	blendFrom: CFrame?,
	blendAt: number,
	lastBase: Vector3?,
	velocity: Vector3,
	lastStep: number,
	stepBob: number,
	stepRoll: number,
	ground: GroundRay.GroundRay,
	warn: BasePart?,
	fired: { [string]: boolean },
	-- for the controller, this frame
	state: string,
	stateT: number,
	stage: string, -- in a leaping state: "before", "air" or "landed"
	events: { Event },
}

-- Building -----------------------------------------------------------------

local function art(): Instance?
	local folder = ReplicatedStorage:FindFirstChild("Art")
	return folder and folder:FindFirstChild("tarantula")
end

-- Whether the Blender pieces have arrived (the controller rebuilds a block
-- tarantula once they have).
function Look.meshesReady(): boolean
	return art() ~= nil
end

local function piece(parent: Instance, name: string, s: number): BasePart
	local source = art()
	local template = source and source:FindFirstChild(name)
	local p: BasePart
	if template and template:IsA("MeshPart") then
		p = template:Clone()
		p.Color = WHITE -- the mesh carries its own colours
	else
		p = Instance.new("Part")
		p.Color = BLOCK[name] or WHITE
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
	end
	p.Name = name
	p.Size = MESH[name].size * s
	-- Plaster: matte, no shine off the sky (user, 2026-12-03: "make the spider
	-- matte instead of shiny", then picked Plaster over Fabric, Rubber,
	-- Leather, Carpet, Plastic and Concrete side by side in Studio). Only the
	-- eyes keep a gloss (Look.update sets theirs every frame).
	p.Material = Enum.Material.Plaster
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = true
	p.Massless = true
	p.Parent = parent
	return p
end

local function mirror(v: Vector3): Vector3
	return Vector3.new(-v.X, v.Y, v.Z)
end

local function sided(v: Vector3, side: number): Vector3
	return if side == 1 then v else mirror(v)
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function flatUnit(v: Vector3, fallback: Vector3): Vector3
	local f = flat(v)
	return if f.Magnitude > 1e-3 then f.Unit else fallback
end

local function approach(current: number, want: number, rate: number, dt: number): number
	return current + (want - current) * (1 - math.exp(-rate * dt))
end

local function approachV(current: Vector3, want: Vector3, rate: number, dt: number): Vector3
	return current + (want - current) * (1 - math.exp(-rate * dt))
end

local function phase(t: number, a: number, b: number): number
	return math.clamp((t - a) / math.max(b - a, 1e-4), 0, 1)
end

local function smooth(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

local function wrapAngle(a: number): number
	return (a + PI) % (2 * PI) - PI
end

local function leg(folder: Model, s: number, side: number, hip: Vector3, rest: Vector3, lengths: { number }, group: number, thick: number, ankle: number): Leg
	return {
		hip = sided(hip, side),
		rest = sided(rest, side),
		lengths = lengths,
		side = side,
		group = group,
		thick = thick,
		ankle = ankle,
		foot = Vector3.zero,
		held = Vector3.zero,
		from = Vector3.zero,
		to = Vector3.zero,
		stepT = nil,
		femur = piece(folder, "Femur", s),
		tibia = piece(folder, "Tibia", s),
		tarsus = piece(folder, "Tarsus", s),
	}
end

function Look.new(model: Model, root: BasePart): Look
	local kind = Tarantula.kind(model:GetAttribute("Variant") :: string?)
	local s = kind.scale
	local folder = Instance.new("Model")
	folder.Name = "Look"

	local body = {}
	local eyes: BasePart? = nil
	for _, name in BODY_PIECES do
		local p = piece(folder, name, s)
		if name == "Eyes" then
			eyes = p
		end
		table.insert(body, { part = p, at = MESH[name].at * s })
	end
	local abdomen = piece(folder, "Abdomen", s)
	local fangs = { piece(folder, "Fang", s), piece(folder, "Fang", s) }

	local legs = {}
	for _, side in { 1, -1 } do
		for i = 1, 4 do
			local group = if side == 1 then GROUPS[i] else 3 - GROUPS[i]
			table.insert(legs, leg(folder, s, side, Tarantula.HIPS[i], Tarantula.FEET[i], Tarantula.LEGS[i], group, 1, Tarantula.ANKLE))
		end
	end
	for _, side in { 1, -1 } do
		table.insert(legs, leg(folder, s, side, Tarantula.PALP_HIP, Tarantula.PALP_FOOT, Tarantula.PALP, 0, Tarantula.PALP_THICK, Tarantula.PALP_ANKLE))
	end

	local base = Tarantula.base(root.CFrame, kind)
	local look: Look = {
		model = model,
		root = root,
		kind = kind,
		meshes = art() ~= nil,
		folder = folder,
		shown = true,
		body = body,
		eyes = eyes :: BasePart,
		abdomen = abdomen,
		fangs = fangs,
		legs = legs,
		lift = 0,
		pitch = 0,
		abdPitch = 0,
		fang = 0,
		roll = 0,
		glow = 0,
		facing = Vector3.new(0, 0, -1),
		planted = false,
		key = "",
		shownBase = base,
		blendFrom = nil,
		blendAt = 0,
		lastBase = nil,
		velocity = Vector3.zero,
		lastStep = 0,
		stepBob = 0,
		stepRoll = 0,
		ground = GroundRay.new(model),
		warn = nil,
		fired = {},
		state = "",
		stateT = 0,
		stage = "",
		events = {},
	}
	for _, l in legs do
		l.foot = base:PointToWorldSpace(l.rest * s)
		l.held = l.rest * s
	end
	local facing = model:GetAttribute("Facing")
	if typeof(facing) == "Vector3" and facing.Magnitude > 1e-3 then
		look.facing = flatUnit(facing, look.facing)
	end
	folder.Parent = model
	return look
end

function Look.destroy(look: Look)
	look.folder:Destroy()
	if look.warn then
		look.warn:Destroy()
	end
end

-- Where it is ------------------------------------------------------------------

type Leap = { from: Vector3, to: Vector3, at: number, flight: number, height: number, face: Vector3? }

local function leapOf(model: Model): Leap?
	local from, to = model:GetAttribute("LeapFrom"), model:GetAttribute("LeapTo")
	local at, flight, height = model:GetAttribute("LeapAt"), model:GetAttribute("LeapFor"), model:GetAttribute("LeapHeight")
	if typeof(from) ~= "Vector3" or typeof(to) ~= "Vector3" or type(at) ~= "number" or type(flight) ~= "number" or type(height) ~= "number" then
		return nil
	end
	local face = model:GetAttribute("LeapFace")
	return { from = from, to = to, at = at, flight = math.max(flight, 1e-3), height = height, face = if typeof(face) == "Vector3" then face else nil }
end

-- On the ground where a leap came down, facing the way it flew (or `face`).
local function landedBase(leap: Leap): CFrame
	local ahead = flatUnit(leap.face or (leap.to - leap.from), Vector3.new(0, 0, -1))
	return CFrame.lookAt(leap.to, leap.to + ahead)
end

-- The player it clings to, on this device.
local function victimRoot(model: Model): BasePart?
	local id = model:GetAttribute("ClingOn")
	if type(id) ~= "number" then
		return nil
	end
	local player = Players:GetPlayerByUserId(id)
	local character = player and player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- The pose for the moment (scale 1) ------------------------------------------

type Want = {
	base: CFrame,
	key: string,
	lift: number,
	pitch: number,
	abdPitch: number,
	fang: number,
	roll: number,
	rollDirect: boolean, -- set it, don't ease it (the tumble)
	rate: number,
	feet: ((body: CFrame, base: CFrame) -> { Vector3 })?, -- world, legs then palps; nil = planted, walking
	footRate: number,
	glow: boolean,
	crouch: number,
}

local function want(base: CFrame, key: string, now: number): Want
	return {
		base = base,
		key = key,
		lift = 0,
		pitch = 0,
		abdPitch = math.sin(now * 1.3) * 0.03,
		fang = 0,
		roll = 0,
		rollDirect = false,
		rate = 10,
		feet = nil,
		footRate = 16,
		glow = false,
		crouch = 0,
	}
end

-- Points for all ten feet (right I..IV, left I..IV, palps) in a frame.
local function feetIn(frame: CFrame, legs4: { Vector3 }, palp: Vector3, k: number): { Vector3 }
	local out = table.create(10)
	for index, side in { 1, -1 } do
		for i = 1, 4 do
			out[(index - 1) * 4 + i] = frame:PointToWorldSpace(sided(legs4[i], side) * k)
		end
	end
	out[9] = frame:PointToWorldSpace(palp * k)
	out[10] = frame:PointToWorldSpace(mirror(palp) * k)
	return out
end

-- Every foot where it rests round `base`, on the ground.
local function restFeet(look: Look, base: CFrame): { Vector3 }
	local out = table.create(10)
	local s = look.kind.scale
	for i, l in look.legs do
		local p = base:PointToWorldSpace(l.rest * s)
		out[i] = Vector3.new(p.X, look.ground:y(p), p.Z)
	end
	return out
end

local function legIndex(side: number, i: number): number
	return if side == 1 then i else 4 + i
end

-- The lurk: in the hole, nose up, the top of its head and its glinting eyes
-- at the rim, front legs and palps out over it, tapping now and then as if
-- feeling for footsteps. `up` 0..1: coming up to the rim (1 = there).
local function lurking(look: Look, hole: Vector3, now: number, rise: number, up: number): Want
	local kind = look.kind
	local s = kind.scale
	local holeFrame = Tarantula.holeFrame(hole, look.facing)
	local below = (1 - up) * PEEK_SINK * s
	local base = CFrame.new(0, 0.95 * s * rise - below, 0) * Tarantula.lurkBase(hole, look.facing, kind)
	if rise > 0 then
		-- About to burst: trembling.
		base = base * CFrame.new(math.sin(now * 43) * 0.04 * s * rise, 0, math.cos(now * 37) * 0.03 * s * rise)
	end
	local w = want(base, "lurk", now)
	w.glow = true
	w.abdPitch = 0
	w.fang = 0.35 * rise
	w.footRate = 12
	w.feet = function()
		local out = feetIn(holeFrame, RIM_FEET, RIM_PALP, s)
		if below > 0 then
			for i = 1, 10 do
				out[i] -= Vector3.new(0, below, 0)
			end
		end
		for index, side in { 1, -1 } do
			local tap = math.max(0, math.sin(now * 1.7 + index * 2.1)) ^ 8
			local lifted = Vector3.new(0, 0.18 * tap + 0.6 * rise, -0.4 * rise) * s
			out[legIndex(side, 1)] += holeFrame:VectorToWorldSpace(lifted)
			out[8 + index] += holeFrame:VectorToWorldSpace(Vector3.new(0, 0.1 * tap + 0.4 * rise, 0) * s)
		end
		return out
	end
	return w
end

local function airFeet(legs4: { Vector3 }, palp: Vector3, s: number, flail: number, now: number)
	return function(body: CFrame): { Vector3 }
		local out = feetIn(body, legs4, palp, s)
		if flail > 0 then
			for i = 1, 10 do
				local wave = Vector3.new(0, math.sin(now * 17 + i * 1.9), math.cos(now * 13 + i * 2.3) * 0.6) * 0.5 * s * flail
				out[i] += body:VectorToWorldSpace(wave)
			end
		end
		return out
	end
end

-- A leap in the air: `u` 0..1 along it.
local function flying(look: Look, leap: Leap, u: number, now: number, how: string): Want
	local s = look.kind.scale
	local base = Tarantula.leapBase(leap.from, leap.to, leap.height, u, leap.face)
	local w = want(base, "air", now)
	w.rate = 18
	w.footRate = 22
	if how == "hop" then
		w.feet = airFeet(TUCK_FEET, Vector3.new(0.7, 0.2, -3.2), s, 0, now)
	elseif how == "flip" then
		-- Flung off: tumbling over and over, legs flailing; it lands on its back.
		w.roll = 3 * PI * u
		w.rollDirect = true
		w.feet = airFeet(TUCK_FEET, Vector3.new(0.7, 0.2, -3.2), s, 1, now)
	else
		-- Out of the burrow or a pounce: legs thrown forward, fangs out, and
		-- reaching for the ground as it comes down.
		w.fang = 1
		w.abdPitch = 0.15
		local landing = smooth(phase(u, 0.7, 1))
		local reach = airFeet(LEAP_FEET, LEAP_PALP, s, 0, now)
		local down = restFeet(look, landedBase(leap))
		w.feet = function(body: CFrame): { Vector3 }
			local out = reach(body)
			if landing > 0 then
				for i = 1, 10 do
					out[i] = out[i]:Lerp(down[i], landing)
				end
			end
			return out
		end
	end
	return w
end

-- On its back, legs waving (flung off) or curled in (knocked out).
local function onBack(w: Want, s: number, now: number, curled: boolean)
	w.roll = PI
	w.footRate = if curled then 6 else 14
	w.feet = function(body: CFrame): { Vector3 }
		local out = table.create(10)
		for index, side in { 1, -1 } do
			for i = 1, 4 do
				local z = Tarantula.HIPS[i].Z
				local point = if curled
					then Vector3.new(1.0, -0.4, z + 0.5)
					else Vector3.new(2.4, -1.4 + 0.5 * math.sin(now * 14 + i * 1.7 + index), z * 1.4 + 0.4 * math.cos(now * 11 + i))
				out[legIndex(side, i)] = body:PointToWorldSpace(sided(point, side) * s)
			end
			out[8 + index] = body:PointToWorldSpace(sided(Vector3.new(0.4, -0.3, -2.6), side) * s)
		end
		return out
	end
end

local function wanted(look: Look, state: string, t: number, now: number, hole: Vector3): Want
	local model = look.model
	local kind = look.kind
	local s = kind.scale
	local rootBase = Tarantula.base(look.root.CFrame, kind)
	look.stage = ""

	if state == "lurk" then
		return lurking(look, hole, now, 0, smooth(phase(t, 0, PEEK_UP)))
	elseif state == "burst" or state == "pounce" or state == "hop" or state == "flip" then
		local leap = leapOf(model)
		if leap == nil or now < leap.at then
			look.stage = "before"
			if state == "burst" then
				return lurking(look, hole, now, smooth(t / kind.burst.tell), 1)
			end
			-- The pounce's crouch: low, head down, quivering.
			local w = want(rootBase, "root", now)
			local k = smooth(phase(t, 0, kind.pounce.crouch * 0.6))
			w.crouch = -0.35 * k
			w.pitch = 0.1 * k + math.sin(now * 40) * 0.015 * k
			w.abdPitch = -0.12 * k
			w.fang = 0.3 * k
			return w
		end
		local u = (now - leap.at) / leap.flight
		if u < 1 then
			look.stage = "air"
			return flying(look, leap, u, now, state)
		end
		look.stage = "landed"
		local landedAt = leap.at + leap.flight
		local w = want(landedBase(leap), "landed", now)
		if state == "flip" then
			-- On its back until it rights itself (rolling on over, the way it fell).
			local righting = phase(now - landedAt, kind.flip.done - 0.35, kind.flip.done)
			onBack(w, s, now, false)
			w.rollDirect = true
			w.roll = PI + PI * smooth(righting)
			if righting > 0 then
				local down = restFeet(look, w.base)
				w.feet = function()
					return down
				end
			end
		end
		return w
	elseif state == "cling" then
		local victim = victimRoot(model)
		local base = if victim then Tarantula.clingBase(victim.CFrame, model:GetAttribute("ClingBack") == true) else rootBase
		local w = want(base, "cling", now)
		local C = Tarantula.CLING
		-- Each bite: the fangs drive in and the body jerks with them.
		local tick = kind.cling.tick
		local pulse = 1 - smooth(((t % tick) / tick) * 3)
		w.lift = C.lift
		w.pitch = C.pitch + 0.1 * pulse
		w.abdPitch = C.abdPitch + 0.05 * math.sin(now * 9)
		w.fang = 0.55 + 0.45 * pulse
		w.rate = 24
		w.footRate = 30
		w.feet = function()
			return feetIn(base, C.feet, C.palp, 1)
		end
		return w
	elseif state == "bite" then
		local b = kind.bite
		local w = want(rootBase, "root", now)
		local k, strike, recover = smooth(phase(t, 0, b.rear)), phase(t, b.strike, b.hit), smooth(phase(t, b.hit, b.done))
		if t < b.strike then
			-- Reared up in the threat pose: front legs high, fangs bared, trembling.
			local hold = if t > b.rear then 1 else 0
			w.lift = THREAT.lift * k
			w.pitch = THREAT.pitch * k + math.sin(now * 38) * 0.02 * hold
			w.abdPitch = THREAT.abdPitch * k
			w.fang = k
		elseif t < b.hit then
			-- The strike: down and forward, hard.
			local p = strike * strike
			w.lift = THREAT.lift + (-0.2 - THREAT.lift) * p
			w.pitch = THREAT.pitch + (0.25 - THREAT.pitch) * p
			w.abdPitch = THREAT.abdPitch * (1 - p)
			w.fang = 1
			w.rate = 60
		else
			w.lift = -0.2 * (1 - recover)
			w.pitch = 0.25 * (1 - recover)
			w.fang = 1 - recover
		end
		w.footRate = if t >= b.strike and t < b.hit then 40 else 14
		local rest = restFeet(look, rootBase)
		w.feet = function(body: CFrame): { Vector3 }
			local out = table.clone(rest)
			for index, side in { 1, -1 } do
				for i = 1, 2 do
					local up = body:PointToWorldSpace(sided(THREAT_FEET[i], side) * s)
					local slam = rootBase:PointToWorldSpace(sided(SLAM_FEET[i], side) * s)
					local n = legIndex(side, i)
					out[n] = if t < b.strike then rest[n]:Lerp(up, k)
						elseif t < b.hit then up:Lerp(slam, strike * strike)
						else slam:Lerp(rest[n], recover)
				end
				local palpUp = body:PointToWorldSpace(sided(THREAT_PALP, side) * s)
				out[8 + index] = if t < b.hit then rest[8 + index]:Lerp(palpUp, k) else palpUp:Lerp(rest[8 + index], recover)
			end
			return out
		end
		return w
	elseif state == "dive" then
		-- Over the hole, then head first down into it.
		local from = model:GetAttribute("DiveFrom")
		local start = if typeof(from) == "CFrame" then from else rootBase
		local p = phase(t, 0, kind.dive)
		local ahead = flatUnit(hole - start.Position, flatUnit(start.LookVector, Vector3.new(0, 0, -1)))
		local frame = Tarantula.holeFrame(hole, ahead)
		local over = frame * CFrame.new(0, 0, 0.9 * s)
		local down = frame * CFrame.new(0, -3.2 * s, 0.2 * s) * CFrame.Angles(-1.25, 0, 0)
		local base = if p < 0.35 then start:Lerp(over, smooth(p / 0.35)) else over:Lerp(down, smooth((p - 0.35) / 0.65))
		local w = want(base, "dive", now)
		w.pitch = 0.2 * smooth(p / 0.35)
		local sink = smooth(phase(p, 0.3, 1))
		w.feet = function(body: CFrame): { Vector3 }
			local out = restFeet(look, over)
			for i = 1, 10 do
				local l = look.legs[i]
				local into = frame:PointToWorldSpace(Vector3.new(l.side * 0.55, -2.2, l.rest.Z * 0.2) * s)
				out[i] = out[i]:Lerp(into, sink)
			end
			return out
		end
		return w
	elseif state == "emerge" then
		-- Up out of the hole: front legs reach onto the ground, the back
		-- legs push off the rim.
		local p = phase(t, 0, kind.emerge)
		local holeFrame = Tarantula.holeFrame(hole, look.facing)
		local from = Tarantula.lurkBase(hole, look.facing, kind)
		local mid = holeFrame * CFrame.new(0, -0.5 * s, -0.9 * s) * CFrame.Angles(0.45, 0, 0)
		local to = Tarantula.emergeBase(hole, look.facing, kind)
		local base = if p < 0.55 then from:Lerp(mid, smooth(p / 0.55)) else mid:Lerp(to, smooth((p - 0.55) / 0.45))
		local w = want(base, "emerge", now)
		w.glow = p < 0.4
		w.footRate = 12
		local out = restFeet(look, to)
		local rim = feetIn(holeFrame, RIM_FEET, RIM_PALP, s)
		w.feet = function(): { Vector3 }
			local feet = table.clone(out)
			if p < 0.6 then
				for _, side in { 1, -1 } do
					for i = 3, 4 do
						feet[legIndex(side, i)] = rim[legIndex(side, i)]
					end
				end
			end
			return feet
		end
		return w
	elseif state == "down" then
		local w = want(rootBase, "root", now)
		onBack(w, s, now, true)
		w.rate = 6
		return w
	end
	-- roam: on its feet, walking.
	return want(rootBase, "root", now)
end

-- Walking -------------------------------------------------------------------

local function plant(look: Look, base: CFrame)
	local s = look.kind.scale
	for i = 1, 8 do
		local l = look.legs[i]
		local rest = base:PointToWorldSpace(l.rest * s)
		rest = Vector3.new(rest.X, look.ground:y(rest), rest.Z)
		if (l.foot - rest).Magnitude > 0.3 * s then
			l.from, l.to, l.stepT = l.foot, rest, 0
		else
			l.foot, l.stepT = rest, nil
		end
	end
	look.planted = true
end

local function stepLegs(look: Look, base: CFrame, dt: number, now: number)
	local s = look.kind.scale
	local flatVelocity = Vector3.new(look.velocity.X, 0, look.velocity.Z)
	local speed = flatVelocity.Magnitude
	local stepTime = math.clamp(0.15 * math.sqrt(s) - speed * 0.003, 0.055, 0.17)
	local stepping = { false, false }
	for i = 1, 8 do
		local l = look.legs[i]
		if l.stepT then
			stepping[l.group] = true
		end
	end
	for i = 1, 8 do
		local l = look.legs[i]
		if l.stepT then
			l.stepT = math.min(1, (l.stepT :: number) + dt / stepTime)
			local p = l.stepT :: number
			l.foot = l.from:Lerp(l.to, smooth(p)) + Vector3.new(0, math.sin(PI * p) * STEP_HEIGHT * s, 0)
			if p >= 1 then
				l.stepT = nil
				l.foot = l.to
			end
			continue
		end
		local rest = base:PointToWorldSpace(l.rest * s)
		local drift = flat(rest - l.foot).Magnitude
		local settle = speed < 0.4 and drift > 0.25 * s and now - look.lastStep > 0.2
		local reach = math.clamp(STEP_REACH + speed / s * 0.06, STEP_REACH, STEP_REACH_MAX)
		if (drift > reach * s or settle) and not stepping[3 - l.group] then
			local target = rest + flatVelocity * stepTime * 0.9
			l.from = l.foot
			l.to = Vector3.new(target.X, look.ground:y(target), target.Z)
			l.stepT = 0
			stepping[l.group] = true
			look.lastStep = now
		end
	end
	-- The palps tap the ground ahead: quickly on the move, now and then at rest.
	for i = 9, 10 do
		local l = look.legs[i]
		local tap = math.max(0, math.sin(now * (if speed > 1 then 12 else 2.5) + l.side * 1.7)) ^ 2
		local point = base:PointToWorldSpace(l.rest * s)
		l.foot = Vector3.new(point.X, look.ground:y(point) + 0.3 * tap * s, point.Z)
	end
	local bob, roll = 0, 0
	for i = 1, 8 do
		local l = look.legs[i]
		if l.stepT then
			local lifted = math.sin(PI * (l.stepT :: number))
			bob = math.max(bob, lifted)
			roll += (if l.group == 1 then 1 else -1) * lifted * 0.25
		end
	end
	look.stepBob = bob
	look.stepRoll = approach(look.stepRoll, math.clamp(roll, -1, 1), 14, dt)
end

-- Drawing -------------------------------------------------------------------

-- A limb part from joint a to joint b, stretched in proportion to the joint
-- distance it was made for (its chord); `thick` times its made width.
local function stretch(p: BasePart, name: string, a: Vector3, b: Vector3, up: Vector3, thick: number, parts: { BasePart }, frames: { CFrame })
	local length = (b - a).Magnitude
	local dir = if length > 1e-4 then (b - a) / length else Vector3.new(0, 0, -1)
	if up.Magnitude < 1e-4 or math.abs(dir:Dot(up.Unit)) > 0.98 then
		up = if math.abs(dir.Y) < 0.9 then Vector3.new(0, 1, 0) else Vector3.new(1, 0, 0)
	end
	local mid = (a + b) / 2
	local mesh = MESH[name]
	local along = length / (mesh.chord or math.max(length, 1e-3))
	p.Size = Vector3.new(mesh.size.X * thick, mesh.size.Y * thick, math.max(mesh.size.Z * along, 0.05))
	table.insert(parts, p)
	table.insert(frames, CFrame.lookAt(mid, mid + dir, up) * CFrame.new(mesh.at.X * thick, mesh.at.Y * thick, mesh.at.Z * along))
end

local function poseLeg(l: Leg, body: CFrame, s: number, parts: { BasePart }, frames: { CFrame })
	local hip = body:PointToWorldSpace(l.hip * s)
	local up = body.UpVector
	local L = l.lengths
	local knee, ankle, foot, out = Tarantula.legPoints(hip, l.foot, L[1] * s, L[2] * s, L[3] * s, up, l.ankle)
	local pole = up + out * 0.35
	local thick = s * l.thick
	stretch(l.femur, "Femur", hip, knee, pole, thick, parts, frames)
	stretch(l.tibia, "Tibia", knee, ankle, pole, thick, parts, frames)
	stretch(l.tarsus, "Tarsus", ankle, foot, pole + out * 0.6, thick, parts, frames)
end

local function warning(look: Look, state: string, t: number)
	local to = look.model:GetAttribute("PounceTo")
	if state == "pounce" and look.stage == "before" and typeof(to) == "Vector3" then
		local p = math.clamp(t / look.kind.pounce.crouch, 0.1, 1)
		local d = 4.5 * p
		local part = look.warn
		if part == nil then
			local made = Instance.new("Part")
			made.Name = "TarantulaPounce"
			made.Shape = Enum.PartType.Cylinder
			made.Color = WARN
			made.Transparency = 0.45
			made.Material = Enum.Material.SmoothPlastic
			made.Anchored = true
			made.CanCollide = false
			made.CanQuery = false
			made.CanTouch = false
			made.CastShadow = false
			made.Parent = Workspace
			look.warn = made
			part = made
		end
		local shown = part :: BasePart
		shown.Size = Vector3.new(0.12, d, d)
		shown.CFrame = CFrame.new(to + Vector3.new(0, 0.15, 0)) * CFrame.Angles(0, 0, PI / 2)
	elseif look.warn then
		look.warn:Destroy()
		look.warn = nil
	end
end

-- Once per state: the moments the controller puts sand up for.
local function fire(look: Look, key: string, kind: string, at: Vector3)
	if not look.fired[key] then
		look.fired[key] = true
		table.insert(look.events, { kind = kind, at = at })
	end
end

function Look.update(look: Look, now: number, dt: number)
	local model = look.model
	local kind = look.kind
	local s = kind.scale
	local state = (model:GetAttribute("State") :: string?) or "lurk"
	local stateAt = (model:GetAttribute("StateAt") :: number?) or now
	local t = now - stateAt
	if state ~= look.state then
		table.clear(look.fired)
	end
	look.state, look.stateT = state, t
	table.clear(look.events)

	local facing = model:GetAttribute("Facing")
	if typeof(facing) == "Vector3" and facing.Magnitude > 1e-3 then
		look.facing = flatUnit(approachV(look.facing, flatUnit(facing, look.facing), 6, dt), look.facing)
	end
	local burrow = model:GetAttribute("Burrow")
	local hole = if typeof(burrow) == "Vector3" then burrow else flat(look.root.Position)

	-- Underground and moving, or gone: nothing to see.
	if state == "gone" or state == "tunnel" then
		if look.shown then
			look.shown = false
			look.folder.Parent = nil
		end
		look.key = "hidden"
		look.stage = ""
		warning(look, state, t)
		return
	elseif not look.shown then
		look.shown = true
		look.folder.Parent = model
	end

	local w = wanted(look, state, t, now, hole)
	warning(look, state, t)

	-- Blend from the way it was placed to a new one.
	if w.key ~= look.key then
		look.blendFrom = if look.key == "" or look.key == "hidden" then nil else look.shownBase
		look.blendAt = now
		look.key = w.key
	end
	local base = w.base
	if look.blendFrom then
		local k = (now - look.blendAt) / BLEND
		if k >= 1 then
			look.blendFrom = nil
		else
			base = (look.blendFrom :: CFrame):Lerp(base, smooth(k))
		end
	end
	look.shownBase = base

	if look.lastBase and dt > 0 then
		look.velocity = approachV(look.velocity, (base.Position - look.lastBase) / dt, 12, dt)
	end
	look.lastBase = base.Position

	-- The sand: out of the hole, landing, digging in.
	if state == "burst" and look.stage == "air" then
		fire(look, "out", "burst", hole)
	end
	if look.stage == "landed" then
		local leap = leapOf(model)
		if leap then
			fire(look, "land", "land", leap.to)
		end
	end
	if state == "dive" and t > kind.dive * 0.4 then
		fire(look, "dig", "dig", hole)
	end
	if state == "emerge" then
		fire(look, "dig", "dig", hole)
	end

	look.lift = approach(look.lift, w.lift + w.crouch, w.rate, dt)
	look.pitch = approach(look.pitch, w.pitch, w.rate, dt)
	look.abdPitch = approach(look.abdPitch, w.abdPitch, w.rate, dt)
	look.fang = approach(look.fang, w.fang, math.max(w.rate, 14), dt)
	if w.rollDirect then
		look.roll = w.roll
	else
		look.roll = approach(wrapAngle(look.roll), w.roll, 8, dt)
	end
	look.glow = approach(look.glow, if w.glow then 1 else 0, 6, dt)

	local pivot = Tarantula.BODY_PIVOT * s
	local bob = if look.planted then look.stepBob * STEP_BOB else 0
	local rollBy = look.roll + (if look.planted then look.stepRoll * STEP_ROLL else 0)
	local body = base * CFrame.new(0, (look.lift + bob) * s, 0) * CFrame.new(pivot) * CFrame.Angles(-look.pitch, 0, rollBy) * CFrame.new(-pivot)

	-- The feet: planted and stepping on the ground, else where the pose puts them.
	if w.feet == nil then
		if not look.planted then
			plant(look, base)
		end
		stepLegs(look, base, dt, now)
	else
		if look.planted then
			look.planted = false
			for _, l in look.legs do
				l.stepT = nil
				l.held = base:PointToObjectSpace(l.foot)
			end
		end
		local targets = (w.feet :: (CFrame, CFrame) -> { Vector3 })(body, base)
		for i, l in look.legs do
			local target = targets[i]
			if target then
				l.held = approachV(l.held, base:PointToObjectSpace(target), w.footRate, dt)
			end
			l.foot = base:PointToWorldSpace(l.held)
		end
	end

	local parts: { BasePart } = {}
	local frames: { CFrame } = {}
	for _, item in look.body do
		table.insert(parts, item.part)
		table.insert(frames, body * CFrame.new(item.at))
	end
	table.insert(parts, look.abdomen)
	table.insert(frames, body * CFrame.new(Tarantula.PEDICEL * s) * CFrame.Angles(look.abdPitch, 0, 0) * CFrame.new(MESH.Abdomen.at * s))
	for index, side in { 1, -1 } do
		local at = body:PointToWorldSpace(sided(Tarantula.FANG_BASE, side) * s)
		local folded = Vector3.new(-side * 0.25, 0.15, 1)
		local biting = Vector3.new(side * 0.05, -1, -0.45)
		local dir = body:VectorToWorldSpace(folded:Lerp(biting, look.fang).Unit)
		local up = body:VectorToWorldSpace(Vector3.new(0, -1, 0):Lerp(Vector3.new(0, 0, -1), look.fang))
		table.insert(parts, look.fangs[index])
		table.insert(frames, CFrame.lookAt(at, at + dir, up) * CFrame.new(MESH.Fang.at * s))
	end
	for _, l in look.legs do
		poseLeg(l, body, s, parts, frames)
	end
	Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)

	-- Eyes: glossy black in the open, a glint of amber down in the dark.
	local eyes = look.eyes
	local glowing = look.glow > 0.5
	eyes.Material = if glowing then Enum.Material.Neon else Enum.Material.SmoothPlastic
	eyes.Color = kind.eyeIdle:Lerp(kind.eyeGlow, look.glow)
end

return Look
