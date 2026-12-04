--!strict
--[[
	ScorpionRenderer.Look: one scorpion drawn on this device, posed every
	frame by code (no animation clips), from the Blender shell pieces
	(tools/monsters/scorpion.py; ReplicatedStorage.Art.scorpion once
	ArtService has loaded them, plain blocks of the same sizes until then):

	  Legs   eight, each a thigh and shin solved by two-bone IK to a foot
	         planted in the world. A foot steps when the body has moved it
	         too far from where it would rest, in two alternating sets
	         (front-left, 2nd-right, 3rd-left, back-right, and the rest), so
	         it scuttles in any direction, sideways included. Moving
	         faster, it lets a foot drift further before stepping (longer
	         strides, not a blur of tiny ones), and the body rises a touch
	         and rolls toward the planted side with each set's step, so it
	         carries its weight on its feet instead of gliding (user
	         2026-12-02).
	  Tail   one smooth curl (Scorpion.solveTail) that puts the stinger on a
	         point: curled over the back at rest, reared back for the sting,
	         then on the kind's sting point, where the server deals the damage.
	         Each segment's ridged back faces the inside of the curl.
	  Claws  two-bone IK arms with an opening pincer: snapping at rest,
	         around the boulder when the mother carries one.
	  Body   rears up, ducks and leans with each move. Digging, it hunkers
	         down and shakes its whole body in the sand (`shake`) while the
	         boulders come up, then reaches for the one in front.

	Every shape is at scale 1 (Scorpion, ScorpionMesh) and the kind scales it
	(the model's `Variant` attribute: Mother or Small). What it is doing comes
	from the server model's attributes (State, StateAt, CarrySeed, CarryFrom);
	the timings are the kind's. The parts sit inside the server's model, so
	the hit flash covers them; none of them collide or answer raycasts (the
	hitboxes do that).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Boulder = require(ReplicatedStorage.Shared.Monsters.Boulder)
local Scorpion = require(ReplicatedStorage.Shared.Monsters.Scorpion)
local GroundRay = require(ReplicatedStorage.Shared.Util.GroundRay)
local ScorpionMesh = require(ReplicatedStorage.Shared.Tables.ScorpionMesh)

local Look = {}

local MESH = ScorpionMesh.pieces
local PIVOT = Vector3.new(0, 2.2, -0.6) -- the body rears and ducks about this
local STEP_REACH = 1.25 -- studs a foot may drift from rest before it steps (scale 1)
local STEP_HEIGHT = 0.9
local CROUCH = -0.6 -- the body hangs this much lower than the hull's height: low and heavy, knees up
local STEP_REACH_MAX = 2.1 -- moving fast, a foot drifts up to this far (scale 1) before it steps
local STEP_BOB = 0.12 -- the body rises this much (scale 1) mid-step
local STEP_ROLL = 0.035 -- and rolls this far (radians) toward the planted set
local GROUPS = { [1] = 1, [2] = 2, [3] = 1, [4] = 2 } -- right legs; the left take the other set
local BODY_PIECES = {
	{ name = "Prosoma", role = "shell" },
	{ name = "Eyes", role = "eye" },
	{ name = "Chelicerae", role = "plate" },
	{ name = "Mesosoma", role = "plate" },
	{ name = "Crest", role = "accent" }, -- the raised ridge down its back
	{ name = "BackSpikes", role = "tip", only = "spikes" }, -- the mother's thorns
	{ name = "Belly", role = "belly" },
}
local TAIL_PIECES = { "Tail1", "Tail2", "Tail3", "Tail4", "Tail5", "Tail6", "Vesicle", "Aculeus" }

type Leg = {
	hip: Vector3, -- body frame, scale 1
	rest: Vector3, -- base frame, scale 1
	side: number,
	group: number,
	foot: Vector3, -- world
	from: Vector3,
	to: Vector3,
	stepT: number?, -- 0 to 1 while stepping
	thigh: BasePart,
	shin: BasePart,
}

type Claw = {
	side: number,
	upper: BasePart,
	fore: BasePart,
	hand: BasePart,
	outer: BasePart,
	inner: BasePart,
	wrist: Vector3, -- smoothed, base frame, scale 1
	aim: Vector3,
	open: number,
}

export type Look = {
	model: Model,
	root: BasePart,
	kind: Scorpion.Kind,
	meshes: boolean, -- built from the Blender pieces (else blocks)
	folder: Model,
	shown: boolean,
	static: { { part: BasePart, offset: CFrame } },
	tail: { BasePart },
	legs: { Leg },
	claws: { Claw },
	rock: Model?, -- the boulder in her claws
	rockSeed: number?,
	-- smoothed pose (scale 1)
	lift: number,
	pitch: number,
	tip: Vector3, -- base frame
	bend0: number,
	curl: number,
	hold: Vector3?, -- the carried boulder's centre (base frame)
	lastBase: Vector3?,
	velocity: Vector3,
	lastStep: number,
	stepBob: number, -- 0..1: how far through a step the stepping set is (last frame)
	stepRoll: number, -- -1..1: which set is stepping, eased (the body rolls off it)
	shake: number, -- 0..1: the dig's body shake, eased
	ground: GroundRay.GroundRay, -- finds solid ground under a foot
	-- for RockArt: where things happen this frame
	baseCFrame: CFrame,
	state: string,
	stateT: number,
}

-- Building -----------------------------------------------------------------

local function art(): Instance?
	local folder = ReplicatedStorage:FindFirstChild("Art")
	return folder and folder:FindFirstChild("scorpion")
end

-- Whether the Blender pieces have arrived (the controller rebuilds a block
-- scorpion once they have).
function Look.meshesReady(): boolean
	return art() ~= nil
end

local function piece(parent: Instance, name: string, color: Color3): BasePart
	local source = art()
	local template = source and source:FindFirstChild(name)
	local p: BasePart
	if template and template:IsA("MeshPart") then
		p = template:Clone()
	else
		p = Instance.new("Part")
		p.Size = MESH[name].size
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
	end
	p.Name = name
	-- With the Blender pieces this is the colour under the chitin texture
	-- (its SurfaceAppearance overlays grime, wear, bumps and gloss on it).
	p.Color = color
	p.Material = if template then Enum.Material.Plastic else Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = true
	p.Massless = true
	p.Parent = parent
	return p
end

local function between(a: Vector3, b: Vector3, up: Vector3): (CFrame, number)
	local length = (b - a).Magnitude
	local dir = if length > 1e-4 then (b - a) / length else Vector3.new(0, 0, -1)
	if math.abs(dir:Dot(up.Unit)) > 0.98 then
		up = Vector3.new(1, 0, 0)
	end
	return CFrame.lookAt((a + b) / 2, (a + b) / 2 + dir, up), length
end

local function approach(current: number, want: number, rate: number, dt: number): number
	return current + (want - current) * (1 - math.exp(-rate * dt))
end

local function approachV(current: Vector3, want: Vector3, rate: number, dt: number): Vector3
	return current + (want - current) * (1 - math.exp(-rate * dt))
end

local function phase(t: number, a: number, b: number): number
	return math.clamp((t - a) / (b - a), 0, 1)
end

local function smooth(x: number): number
	return x * x * (3 - 2 * x)
end

local function mirror(v: Vector3): Vector3
	return Vector3.new(-v.X, v.Y, v.Z)
end

function Look.new(model: Model, root: BasePart): Look
	local kind = Scorpion.kind(model:GetAttribute("Variant") :: string?)
	local colors = kind.colors
	local s = kind.scale
	local folder = Instance.new("Model")
	folder.Name = "Look"

	local static = {}
	for _, body in BODY_PIECES do
		if body.only and not (kind :: any)[body.only] then
			continue
		end
		local p = piece(folder, body.name, colors[body.role] or kind.eyeGlow)
		if body.name == "Eyes" then
			p.Material = Enum.Material.Neon -- they glow
			p.Color = kind.eyeGlow
		end
		p.Size = MESH[body.name].size * s
		table.insert(static, { part = p, offset = CFrame.new(MESH[body.name].at * s) })
	end

	local tail = {}
	for i, name in TAIL_PIECES do
		local role = if name == "Aculeus" then "tip" elseif name == "Vesicle" then "bulb" elseif i % 2 == 0 then "plate" else "shell"
		tail[i] = piece(folder, name, colors[role])
	end

	local legs = {}
	for i, hip in Scorpion.HIPS do
		for _, side in { 1, -1 } do
			local leg: Leg = {
				hip = if side == 1 then hip else mirror(hip),
				rest = if side == 1 then Scorpion.FEET[i] else mirror(Scorpion.FEET[i]),
				side = side,
				group = if side == 1 then GROUPS[i] else 3 - GROUPS[i],
				foot = Vector3.zero,
				from = Vector3.zero,
				to = Vector3.zero,
				stepT = nil,
				thigh = piece(folder, "Thigh", colors.limb),
				shin = piece(folder, "Shin", colors.limb),
			}
			table.insert(legs, leg)
		end
	end

	local claws = {}
	for _, side in { 1, -1 } do
		local hand = piece(folder, "Hand", colors.limb)
		hand.Size = MESH.Hand.size * s
		-- The outer finger curves in toward the middle, the inner one out to meet it.
		local outer = piece(folder, if side == 1 then "FingerToMinusX" else "FingerToPlusX", colors.tip)
		local inner = piece(folder, if side == 1 then "FingerToPlusX" else "FingerToMinusX", colors.tip)
		outer.Size = MESH.FingerToMinusX.size * s
		inner.Size = MESH.FingerToMinusX.size * s * Vector3.new(0.85, 0.85, 0.92)
		table.insert(claws, {
			side = side,
			upper = piece(folder, "ArmUpper", colors.limb),
			fore = piece(folder, "ArmFore", colors.shell),
			hand = hand,
			outer = outer,
			inner = inner,
			wrist = Vector3.new(2.2 * side, 2.2, -7.9),
			aim = Vector3.new(2.4 * side, 2.2, -9),
			open = 0.25,
		})
	end


	local look: Look = {
		model = model,
		root = root,
		kind = kind,
		meshes = art() ~= nil,
		folder = folder,
		shown = true,
		static = static,
		tail = tail,
		legs = legs,
		claws = claws,
		rock = nil,
		rockSeed = nil,
		lift = 0,
		pitch = 0,
		tip = Vector3.new(0, 6.9, 0.4),
		bend0 = 1.0,
		curl = 0.5,
		hold = nil,
		lastBase = nil,
		velocity = Vector3.zero,
		lastStep = 0,
		stepBob = 0,
		stepRoll = 0,
		shake = 0,
		ground = GroundRay.new(model),
		baseCFrame = Scorpion.base(root.CFrame, kind),
		state = "roam",
		stateT = 0,
	}
	Look.plantFeet(look)
	folder.Parent = model
	return look
end

-- Every foot straight to where it rests (on first sight, and coming back).
function Look.plantFeet(look: Look)
	local base = Scorpion.base(look.root.CFrame, look.kind)
	for _, leg in look.legs do
		leg.foot = base:PointToWorldSpace(leg.rest * look.kind.scale)
		leg.stepT = nil
	end
	look.lastBase = base.Position
end

function Look.destroy(look: Look)
	look.folder:Destroy()
	if look.rock then
		look.rock:Destroy()
	end
end

-- The pose for the state (scale 1) -------------------------------------------

type Want = {
	lift: number,
	pitch: number,
	tip: Vector3,
	tipRate: number,
	wrist: Vector3, -- right claw; the left mirrors unless wristL is given
	aim: Vector3,
	open: number,
	wristL: Vector3?,
	aimL: Vector3?,
	openL: number?,
	clawRate: number,
	hold: Vector3?, -- boulder centre while carried
	folded: boolean,
	shake: number, -- 0..1: the dig's whole-body shake
}

local IDLE_TIP = Vector3.new(0, 7.4, -0.3) -- arched well forward over the back
local REARED_TIP = Vector3.new(0, 9.4, 3.2)
local GRIP = Vector3.new(3.0, 0, 1.6) -- wrist from the boulder's centre (right claw)
local GRIP_AIM = Vector3.new(0.9, 0, -0.6)

local function holding(want: Want, centre: Vector3, open: number)
	want.hold = centre
	want.wrist = centre + GRIP
	want.aim = centre + GRIP_AIM
	want.wristL = centre + mirror(GRIP)
	want.aimL = centre + mirror(GRIP_AIM)
	want.open = open
	want.openL = open
end

local function wanted(kind: Scorpion.Kind, state: string, t: number, now: number, carryFrom: Vector3?): Want
	local tempo = kind.tempo
	local sway = Vector3.new(math.sin(now * 1.3 * tempo) * 0.35, math.sin(now * 2.1 * tempo) * 0.25, 0)
	-- Now and then the tail jerks forward, as if about to strike.
	local twitch = math.max(0, math.sin(now * 0.8 * tempo + 1)) ^ 40
	local snapRate = 1.9 * tempo
	local want: Want = {
		lift = math.sin(now * 2.4) * 0.05,
		pitch = 0,
		tip = IDLE_TIP + sway + Vector3.new(0, 0.5, -1.2) * twitch,
		tipRate = 6 * tempo,
		-- Pincers held out wide and angled in, in front of the face, snapping.
		wrist = Vector3.new(3.8, 2.8 + math.sin(now * 2) * 0.12, -6.4),
		aim = Vector3.new(1.6, 2.7, -9.0),
		open = 0.32 + 0.45 * math.max(0, math.sin(now * snapRate)) ^ 10,
		wristL = Vector3.new(-3.8, 2.8 + math.sin(now * 2 + 1.3) * 0.12, -6.4),
		aimL = Vector3.new(-1.6, 2.7, -9.0),
		openL = 0.32 + 0.45 * math.max(0, math.sin(now * snapRate + 2.2)) ^ 10,
		clawRate = 8 * tempo,
		hold = nil,
		folded = false,
		shake = 0,
	}

	if state == "sting" then
		local s = kind.sting
		local point = Scorpion.STING.point
		local spread = phase(t, 0, 0.3 / tempo)
		want.wrist = Vector3.new(4.4, 3.2, -5.4)
		want.aim = Vector3.new(6.0, 3.2, -6.8)
		want.wristL, want.aimL = mirror(want.wrist), mirror(want.aim)
		want.open, want.openL = 0.55 * spread + 0.2, 0.55 * spread + 0.2
		if t < s.strike then
			-- Rear back, trembling as it holds.
			local tremble = if t > s.strike - 0.3 / tempo then math.sin(now * 45) * 0.1 else 0
			want.tip = REARED_TIP + Vector3.new(tremble, 0, 0)
			want.tipRate = 9 * tempo
			want.pitch = -0.09 * smooth(phase(t, 0, s.strike))
			want.lift = 0.2 * smooth(phase(t, 0, s.strike))
		elseif t < s.hit then
			-- The stab: straight onto the point, nothing smoothed.
			local p = phase(t, s.strike, s.hit)
			want.tip = REARED_TIP:Lerp(point, p * p)
			want.tipRate = 1000
			want.pitch = 0.1
			want.lift = -0.15
		elseif t < s.pullOut then
			-- Stuck in the sand, tugging.
			want.tip = point + Vector3.new(math.sin(now * 22) * 0.1, 0, 0)
			want.tipRate = 1000
			want.pitch = 0.1 + math.sin(now * 22) * 0.015
			want.lift = -0.15
		else
			want.tipRate = 7 * tempo
		end
	elseif state == "grab" then
		local g = kind.grab
		want.clawRate = 14
		if t < g.take then
			local reach = smooth(phase(t, 0, g.take))
			holding(want, Scorpion.GRAB_POINT, 0.65 - 0.5 * reach)
			want.hold = nil
			want.pitch = 0.13 * reach
			want.lift = -0.3 * reach
		else
			local p = smooth(phase(t, g.take, g.done))
			local from = carryFrom or Scorpion.GRAB_POINT
			holding(want, from:Lerp(Scorpion.HOLD, p), 0.12)
			want.pitch = 0.13 * (1 - p)
			want.lift = -0.3 * (1 - p)
			want.clawRate = 30
		end
	elseif state == "dig" then
		local d = kind.dig
		if t < d.shakeTo then
			-- Hunkered down, pincers spread and pressed into the sand, tail
			-- high and quivering, the whole body shaking.
			local settle = smooth(phase(t, 0, d.shakeFrom))
			local ramp = 0.12 / tempo
			want.shake = phase(t, d.shakeFrom, d.shakeFrom + ramp) * (1 - phase(t, d.shakeTo - ramp, d.shakeTo))
			want.wrist = Vector3.new(4.6, 0.35, -5.6)
			want.aim = Vector3.new(6.4, 0.1, -7.0)
			want.wristL, want.aimL = mirror(want.wrist), mirror(want.aim)
			want.open, want.openL = 0.55, 0.55
			want.clawRate = 14
			want.pitch = 0.08 * settle
			want.lift = -0.55 * settle
			want.tip = IDLE_TIP + Vector3.new(math.sin(now * 41) * 0.35 * want.shake, 0.7, 0.4)
			want.tipRate = 30
		elseif t < d.take then
			-- Reach down to the boulder that came up in front.
			local reach = smooth(phase(t, d.shakeTo, d.take))
			holding(want, Scorpion.GRAB_POINT, 0.65 - 0.5 * reach)
			want.hold = nil
			want.clawRate = 14
			want.pitch = 0.08 + 0.05 * reach
			want.lift = -0.55 + 0.25 * reach
		else
			local p = smooth(phase(t, d.take, d.done))
			local from = carryFrom or Scorpion.GRAB_POINT
			holding(want, from:Lerp(Scorpion.HOLD, p), 0.12)
			want.clawRate = 30
			want.pitch = 0.13 * (1 - p)
			want.lift = -0.3 * (1 - p)
		end
	elseif state == "throw" then
		local w = kind.throw
		local th = Scorpion.THROW
		if t < w.turnUntil then
			holding(want, Scorpion.HOLD, 0.12)
		elseif t < w.windup then
			local p = smooth(phase(t, w.turnUntil, w.windup))
			holding(want, Scorpion.HOLD:Lerp(th.back, p), 0.12)
			want.pitch = -0.1 * p
			want.lift = 0.15 * p
		elseif t < w.release then
			local p = phase(t, w.windup, w.release)
			holding(want, th.back:Lerp(th.release_at, p * p), 0.12)
			want.pitch = 0.12
			want.lift = 0.05
		else
			-- Let go: the pincers spring open and follow through.
			want.wrist = Vector3.new(3.4, 3.4, -7.4)
			want.aim = Vector3.new(4.2, 3.2, -9.6)
			want.wristL, want.aimL = mirror(want.wrist), mirror(want.aim)
			want.open, want.openL = 0.7, 0.7
			want.pitch = 0.12 * (1 - phase(t, w.release, w.done))
		end
		want.clawRate = 30
		want.tip = IDLE_TIP + Vector3.new(0, 0.6, 0.6)
	elseif state == "down" then
		want.folded = true
		want.lift = -1.15
		want.pitch = 0.04
		want.tip = Vector3.new(0.4, 5.2, 2.2) -- slumped, curled low
		want.tipRate = 5
		want.wrist = Vector3.new(3.4, 0.7, -6.0)
		want.aim = Vector3.new(3.0, 0.5, -8.5)
		want.wristL, want.aimL = mirror(want.wrist), mirror(want.aim)
		want.open, want.openL = 0.75, 0.75
		want.clawRate = 6
	end
	return want
end

-- Every frame --------------------------------------------------------------

local function groundY(look: Look, point: Vector3): number
	return look.ground:y(point)
end

local function stepLegs(look: Look, base: CFrame, bodyCF: CFrame, folded: boolean, dt: number, now: number)
	local s = look.kind.scale
	local flatVelocity = Vector3.new(look.velocity.X, 0, look.velocity.Z)
	local speed = flatVelocity.Magnitude
	-- Small legs take quicker steps.
	local stepTime = math.clamp(0.22 * math.sqrt(s) - speed * 0.006, 0.07, 0.24)
	local stepping = { false, false }
	for _, leg in look.legs do
		if leg.stepT then
			stepping[leg.group] = true
		end
	end
	for _, leg in look.legs do
		if folded then
			-- Knocked out: legs curl in under the body.
			local curled = bodyCF:PointToWorldSpace((leg.hip + Vector3.new(leg.side * 1.3, -1.3, 0)) * s)
			leg.foot = approachV(leg.foot, curled, 6, dt)
			leg.stepT = nil
			continue
		end
		if leg.stepT then
			leg.stepT = math.min(1, (leg.stepT :: number) + dt / stepTime)
			local t = leg.stepT :: number
			leg.foot = leg.from:Lerp(leg.to, smooth(t)) + Vector3.new(0, math.sin(math.pi * t) * STEP_HEIGHT * s, 0)
			if t >= 1 then
				leg.stepT = nil
				leg.foot = leg.to
			end
			continue
		end
		local rest = base:PointToWorldSpace(leg.rest * s)
		local drift = Vector3.new(rest.X - leg.foot.X, 0, rest.Z - leg.foot.Z).Magnitude
		local settle = speed < 0.4 and drift > 0.3 * s and now - look.lastStep > 0.25
		local reach = math.clamp(STEP_REACH + speed / s * 0.07, STEP_REACH, STEP_REACH_MAX)
		if (drift > reach * s or settle) and not stepping[3 - leg.group] then
			local target = rest + flatVelocity * stepTime * 0.9
			target = Vector3.new(target.X, groundY(look, target), target.Z)
			leg.from = leg.foot
			leg.to = target
			leg.stepT = 0
			stepping[leg.group] = true
			look.lastStep = now
		end
	end
	-- The body's weight: up a touch mid-step, rolled off the stepping set.
	local bob, roll = 0, 0
	for _, leg in look.legs do
		if leg.stepT then
			local lifted = math.sin(math.pi * (leg.stepT :: number))
			bob = math.max(bob, lifted)
			roll += (if leg.group == 1 then 1 else -1) * lifted * 0.25
		end
	end
	look.stepBob = bob
	look.stepRoll = approach(look.stepRoll, math.clamp(roll, -1, 1), 14, dt)
end

-- A piece spanning two joints, stretched in proportion to the joint distance
-- it was made for (its chord); its box centre sits `at` off the joint axis.
local function stretch(p: BasePart, name: string, a: Vector3, b: Vector3, up: Vector3, s: number, parts: { BasePart }, frames: { CFrame })
	local cf, length = between(a, b, up)
	local mesh = MESH[name]
	local size, at = mesh.size, mesh.at
	local along = length / ((mesh.chord or length) * s)
	p.Size = Vector3.new(size.X * s, size.Y * s, size.Z * s * along)
	table.insert(parts, p)
	table.insert(frames, cf * CFrame.new(at.X * s, at.Y * s, at.Z * s * along))
end

local function poseLeg(leg: Leg, bodyCF: CFrame, s: number, parts: { BasePart }, frames: { CFrame })
	local hip = bodyCF:PointToWorldSpace(leg.hip * s)
	local pole = bodyCF:VectorToWorldSpace(Vector3.new(leg.side, 2.2, 0))
	local knee, foot = Scorpion.ik2(hip, leg.foot, Scorpion.LEG[1] * s, Scorpion.LEG[2] * s, pole)
	stretch(leg.thigh, "Thigh", hip, knee, pole, s, parts, frames)
	stretch(leg.shin, "Shin", knee, foot, pole, s, parts, frames)
end

local function poseClaw(claw: Claw, base: CFrame, bodyCF: CFrame, s: number, parts: { BasePart }, frames: { CFrame })
	local side = claw.side
	local shoulder = bodyCF:PointToWorldSpace((if side == 1 then Scorpion.SHOULDER else mirror(Scorpion.SHOULDER)) * s)
	local pole = bodyCF:VectorToWorldSpace(Vector3.new(side, 0.9, 0.5))
	local elbow, wrist = Scorpion.ik2(shoulder, base:PointToWorldSpace(claw.wrist * s), Scorpion.ARM[1] * s, Scorpion.ARM[2] * s, pole)
	local up = bodyCF.UpVector
	stretch(claw.upper, "ArmUpper", shoulder, elbow, up, s, parts, frames)
	stretch(claw.fore, "ArmFore", elbow, wrist, up, s, parts, frames)

	local aim = base:PointToWorldSpace(claw.aim * s)
	local dir = aim - wrist
	dir = if dir.Magnitude > 1e-3 then dir.Unit else bodyCF.LookVector
	local handLength = ScorpionMesh.handLength * s
	table.insert(parts, claw.hand)
	table.insert(frames, CFrame.lookAt(wrist + dir * (handLength / 2 - 0.2 * s), wrist + dir * handLength, up) * CFrame.new(MESH.Hand.at * s))
	-- Both fingers hinge at the end of the palm; the outer one barely moves,
	-- the inner one swings open toward the middle.
	local tip = CFrame.lookAt(wrist + dir * (handLength - 0.35 * s), wrist + dir * (handLength + 1), up)
	local reach = (ScorpionMesh.fingerLength / 2 - 0.15) * s
	local spread = ScorpionMesh.fingerSpread * s
	table.insert(parts, claw.outer)
	local outerAt = MESH[claw.outer.Name].at * s
	local innerAt = MESH[claw.inner.Name].at * s * 0.9
	table.insert(frames, tip * CFrame.new(side * spread, 0, 0) * CFrame.Angles(0, -side * claw.open * 0.35, 0) * CFrame.new(0, 0, -reach) * CFrame.new(outerAt))
	table.insert(parts, claw.inner)
	table.insert(frames, tip * CFrame.new(-side * spread * 0.9, -0.05 * s, 0) * CFrame.Angles(0, side * claw.open, 0) * CFrame.new(0, 0, -reach * 0.92) * CFrame.new(innerAt))
end

function Look.update(look: Look, now: number, dt: number)
	local model = look.model
	local kind = look.kind
	local s = kind.scale
	local state = (model:GetAttribute("State") :: string?) or "roam"
	local stateAt = (model:GetAttribute("StateAt") :: number?) or now
	local t = now - stateAt
	look.state, look.stateT = state, t

	-- Hidden while it is gone; on coming back the feet start under it.
	if state == "gone" then
		if look.shown then
			look.shown = false
			look.folder.Parent = nil
			if look.rock then
				look.rock:Destroy()
				look.rock = nil
			end
		end
		return
	elseif not look.shown then
		look.shown = true
		look.folder.Parent = model
		look.lift, look.pitch = 0, 0
		Look.plantFeet(look)
	end

	local base = Scorpion.base(look.root.CFrame, kind)
	look.baseCFrame = base
	if look.lastBase and dt > 0 then
		local moved = (base.Position - look.lastBase) / dt
		look.velocity = approachV(look.velocity, moved, 12, dt)
		if moved.Magnitude > 60 then -- placed somewhere new (it came back): plant again
			Look.plantFeet(look)
		end
	end
	look.lastBase = base.Position

	local carryFromValue = model:GetAttribute("CarryFrom")
	local carryFrom = if typeof(carryFromValue) == "Vector3" then base:PointToObjectSpace(carryFromValue) / s else nil
	local want = wanted(kind, state, t, now, carryFrom)

	look.lift = approach(look.lift, want.lift, 8, dt)
	look.pitch = approach(look.pitch, want.pitch, 8, dt)
	look.shake = approach(look.shake, want.shake, 14, dt)
	look.tip = approachV(look.tip, want.tip, want.tipRate, dt)
	for _, claw in look.claws do
		local right = claw.side == 1
		local wrist = if right then want.wrist else want.wristL or mirror(want.wrist)
		local aim = if right then want.aim else want.aimL or mirror(want.aim)
		local open = if right then want.open else want.openL or want.open
		claw.wrist = approachV(claw.wrist, wrist, want.clawRate, dt)
		claw.aim = approachV(claw.aim, aim, want.clawRate, dt)
		claw.open = approach(claw.open, open, 18, dt)
	end
	if want.hold then
		look.hold = if look.hold then approachV(look.hold :: Vector3, want.hold, want.clawRate, dt) else want.hold
	else
		look.hold = nil
	end

	local crouch = if want.folded then 0 else CROUCH
	-- The dig's shake: fast twists and rolls, the body shimmying in the sand.
	local shake = look.shake
	-- (the slide and the twist on their own rhythms: on one they cancelled
	-- at the head, which stood still while only the rear swung)
	local twist = math.sin(now * 34 * kind.tempo) * 0.08 * shake
	local rollBy = math.sin(now * 27 * kind.tempo + 1.1) * 0.09 * shake + look.stepRoll * STEP_ROLL
	local sideways = math.sin(now * 23 * kind.tempo + 2.3) * 0.24 * shake
	local bob = if want.folded then 0 else look.stepBob * STEP_BOB
	local bodyCF = base
		* CFrame.new(PIVOT * s)
		* CFrame.Angles(-look.pitch, twist, rollBy)
		* CFrame.new(-PIVOT * s)
		* CFrame.new(sideways * s, (look.lift + crouch + bob) * s, 0)

	stepLegs(look, base, bodyCF, want.folded, dt, now)

	local parts: { BasePart } = {}
	local frames: { CFrame } = {}
	for _, item in look.static do
		table.insert(parts, item.part)
		table.insert(frames, bodyCF * item.offset)
	end

	-- The tail, solved at scale 1 in the body's frame (it rears with the body).
	local tipBody = bodyCF:PointToObjectSpace(base:PointToWorldSpace(look.tip * s)) / s
	local yaw
	look.bend0, look.curl, yaw = Scorpion.solveTail(tipBody, look.bend0, look.curl)
	local points = Scorpion.tailPoints(look.bend0, look.curl, yaw)
	for i, segment in look.tail do
		local a = bodyCF:PointToWorldSpace(points[i] * s)
		local b = bodyCF:PointToWorldSpace(points[i + 1] * s)
		local dorsal = bodyCF:VectorToWorldSpace(Scorpion.tailDorsal(look.bend0, look.curl, yaw, i))
		local name = TAIL_PIECES[i]
		stretch(segment, name, a, b, dorsal, s, parts, frames)
	end

	for _, leg in look.legs do
		poseLeg(leg, bodyCF, s, parts, frames)
	end
	for _, claw in look.claws do
		poseClaw(claw, base, bodyCF, s, parts, frames)
	end

	Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)

	-- The boulder in her claws (from the moment she takes one until she lets go).
	local seed = model:GetAttribute("CarrySeed") :: number?
	local releasing = state == "throw" and t >= kind.throw.release
	if seed and look.hold and not releasing then
		if look.rock == nil or look.rockSeed ~= seed then
			if look.rock then
				look.rock:Destroy()
			end
			look.rock = Boulder.build(seed, false, kind.boulderRadius, Boulder.THROW_LOOK)
			look.rockSeed = seed
			look.rock.Parent = look.folder
		end
		local spin = if state == "throw" then CFrame.Angles(t * 2, 0, 0) else CFrame.new()
		look.rock:PivotTo(base * CFrame.new((look.hold :: Vector3) * s) * spin)
	elseif look.rock then
		look.rock:Destroy()
		look.rock = nil
		look.rockSeed = nil
	end
end

return Look
