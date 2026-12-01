--!strict
--[[
	ScorpionRenderer.Look: one Giant Scorpion drawn on this device, built from
	plain parts and posed every frame by code (no animation clips):

	  Legs   eight, each a thigh and shin solved by two-bone IK to a foot
	         planted in the world. A foot steps when the body has moved it
	         too far from where it would rest, in two alternating sets
	         (front-left, 2nd-right, 3rd-left, back-right, and the rest), so
	         it scuttles in any direction, sideways included.
	  Tail   one smooth curl (Scorpion.solveTail) that puts the stinger on a
	         point: curled over the back at rest, reared back for the sting,
	         then on Scorpion.STING.point, where the server deals the damage.
	  Claws  two-bone IK arms with an opening pincer: snapping at rest,
	         around the boulder when it carries one.
	  Body   rears up, ducks and leans with each move.

	What it is doing comes from the server model's attributes (State,
	StateAt, CarrySeed, CarryFrom); the timings are Shared.Monsters.Scorpion.
	The parts sit inside the server's model, so the hit flash covers them;
	none of them collide or answer raycasts (the hitboxes do that).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Boulder = require(ReplicatedStorage.Shared.Monsters.Boulder)
local Scorpion = require(ReplicatedStorage.Shared.Monsters.Scorpion)

local Look = {}

-- Flat colours.
local SHELL = Color3.fromRGB(150, 72, 40)
local SHELL_DARK = Color3.fromRGB(104, 48, 30)
local LIMB = Color3.fromRGB(186, 98, 54)
local BELLY = Color3.fromRGB(214, 160, 100)
local TIP = Color3.fromRGB(48, 26, 22)
local BULB = Color3.fromRGB(212, 112, 54)
local EYE = Color3.fromRGB(20, 16, 16)
local GLINT = Color3.fromRGB(255, 255, 255)

local PIVOT = Vector3.new(0, 2.2, -0.6) -- the body rears and ducks about this
local STEP_REACH = 1.25 -- studs a foot may drift from rest before it steps
local STEP_HEIGHT = 0.9
local GROUPS = { [1] = 1, [2] = 2, [3] = 1, [4] = 2 } -- right legs; the left take the other set

type Leg = {
	hip: Vector3, -- body frame
	rest: Vector3, -- base frame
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
	wrist: Vector3, -- smoothed, base frame
	aim: Vector3,
	open: number,
}

export type Look = {
	model: Model,
	root: BasePart,
	folder: Model,
	shown: boolean,
	static: { { part: BasePart, offset: CFrame } },
	tail: { BasePart },
	legs: { Leg },
	claws: { Claw },
	rock: Model?, -- the boulder in its claws
	rockSeed: number?,
	-- smoothed pose
	lift: number,
	pitch: number,
	tip: Vector3, -- base frame
	bend0: number,
	curl: number,
	hold: Vector3?, -- the carried boulder's centre (base frame)
	lastBase: Vector3?,
	velocity: Vector3,
	lastStep: number,
	params: RaycastParams,
	-- for RockArt: where things happen this frame
	baseCFrame: CFrame,
	state: string,
	stateT: number,
}

local function part(parent: Instance, size: Vector3, color: Color3): BasePart
	local p = Instance.new("Part")
	p.Size = size
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.Parent = parent
	return p
end

-- A part stretched from a to b (thickness from its size's X and Y).
local function between(a: Vector3, b: Vector3, up: Vector3, extra: number?): (CFrame, number)
	local length = (b - a).Magnitude
	local dir = if length > 1e-4 then (b - a) / length else Vector3.new(0, 0, -1)
	if math.abs(dir:Dot(up.Unit)) > 0.98 then
		up = Vector3.new(1, 0, 0)
	end
	return CFrame.lookAt((a + b) / 2, (a + b) / 2 + dir, up), length + (extra or 0)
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

-- Building -----------------------------------------------------------------

function Look.new(model: Model, root: BasePart): Look
	local folder = Instance.new("Model")
	folder.Name = "Look"

	local static = {}
	local function body(size: Vector3, color: Color3, offset: CFrame)
		table.insert(static, { part = part(folder, size, color), offset = offset })
	end
	-- The front shell, its ridge, the face, the mouth and the eyes.
	body(Vector3.new(3.6, 1.2, 4.4), SHELL, CFrame.new(0, 2.45, -2.3))
	body(Vector3.new(2.3, 0.45, 3.4), SHELL_DARK, CFrame.new(0, 3.1, -2.3))
	body(Vector3.new(2.9, 0.95, 1.1), SHELL, CFrame.new(0, 2.3, -4.75) * CFrame.Angles(math.rad(-10), 0, 0))
	body(Vector3.new(0.55, 0.45, 0.8), SHELL_DARK, CFrame.new(0.45, 1.95, -5.35))
	body(Vector3.new(0.55, 0.45, 0.8), SHELL_DARK, CFrame.new(-0.45, 1.95, -5.35))
	for _, x in { 0.42, -0.42 } do
		body(Vector3.new(0.38, 0.32, 0.38), EYE, CFrame.new(x, 3.38, -3.55))
		body(Vector3.new(0.13, 0.13, 0.13), GLINT, CFrame.new(x * 0.8, 3.52, -3.68))
	end
	-- The belly and the five back plates.
	body(Vector3.new(3.3, 0.6, 9.4), BELLY, CFrame.new(0, 1.85, 0.4))
	local widths = { 4.0, 4.2, 4.0, 3.5, 2.8 }
	for i, width in widths do
		local z = -0.7 + i * 1.1
		body(
			Vector3.new(width, 1.3, 1.25),
			if i % 2 == 1 then SHELL else SHELL_DARK,
			CFrame.new(0, 2.35 + i * 0.07, z)
		)
	end

	-- The tail: segments, the venom bulb, the barb.
	local tail = {}
	for i, width in Scorpion.TAIL_WIDTH do
		local color = if i == #Scorpion.TAIL then TIP elseif i == #Scorpion.TAIL - 1 then BULB elseif i % 2 == 1 then SHELL else SHELL_DARK
		tail[i] = part(folder, Vector3.new(width * 0.9, width, 1), color)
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
				thigh = part(folder, Vector3.new(0.5, 0.5, 1), LIMB),
				shin = part(folder, Vector3.new(0.38, 0.38, 1), if i % 2 == 1 then LIMB else SHELL),
			}
			table.insert(legs, leg)
		end
	end

	local claws = {}
	for _, side in { 1, -1 } do
		table.insert(claws, {
			side = side,
			upper = part(folder, Vector3.new(0.6, 0.6, 1), LIMB),
			fore = part(folder, Vector3.new(0.78, 0.72, 1), SHELL),
			hand = part(folder, Vector3.new(1.25, 0.95, 1.35), LIMB),
			outer = part(folder, Vector3.new(0.42, 0.5, 1.15), TIP),
			inner = part(folder, Vector3.new(0.36, 0.42, 1.0), TIP),
			wrist = Vector3.new(2.2 * side, 2.2, -7.9),
			aim = Vector3.new(2.4 * side, 2.2, -9),
			open = 0.25,
		})
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { model }

	local look: Look = {
		model = model,
		root = root,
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
		bend0 = 0.6,
		curl = 0.5,
		hold = nil,
		lastBase = nil,
		velocity = Vector3.zero,
		lastStep = 0,
		params = params,
		baseCFrame = Scorpion.base(root.CFrame),
		state = "roam",
		stateT = 0,
	}
	Look.plantFeet(look)
	folder.Parent = model
	return look
end

-- Every foot straight to where it rests (on first sight, and coming back).
function Look.plantFeet(look: Look)
	local base = Scorpion.base(look.root.CFrame)
	for _, leg in look.legs do
		leg.foot = base:PointToWorldSpace(leg.rest)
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

-- The pose for the state ----------------------------------------------------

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
}

local IDLE_TIP = Vector3.new(0, 6.9, 0.4)
local REARED_TIP = Vector3.new(0, 9.4, 3.2)
local GRIP = Vector3.new(2.25, 0, 0.85) -- wrist from the boulder's centre (right claw)
local GRIP_AIM = Vector3.new(0.7, 0, -0.15)

local function holding(want: Want, centre: Vector3, open: number)
	want.hold = centre
	want.wrist = centre + GRIP
	want.aim = centre + GRIP_AIM
	want.wristL = centre + mirror(GRIP)
	want.aimL = centre + mirror(GRIP_AIM)
	want.open = open
	want.openL = open
end

local function wanted(look: Look, state: string, t: number, now: number, carryFrom: Vector3?): Want
	local sway = Vector3.new(math.sin(now * 1.3) * 0.35, math.sin(now * 2.1) * 0.25, 0)
	local snap = math.max(0, math.sin(now * 1.9)) ^ 10
	local want: Want = {
		lift = math.sin(now * 2.4) * 0.05,
		pitch = 0,
		tip = IDLE_TIP + sway,
		tipRate = 6,
		wrist = Vector3.new(2.2, 2.2 + math.sin(now * 2) * 0.12, -7.9),
		aim = Vector3.new(2.45, 2.25, -9.2),
		open = 0.22 + 0.4 * snap,
		wristL = Vector3.new(-2.2, 2.2 + math.sin(now * 2 + 1.3) * 0.12, -7.9),
		aimL = Vector3.new(-2.45, 2.25, -9.2),
		openL = 0.22 + 0.4 * math.max(0, math.sin(now * 1.9 + 2.2)) ^ 10,
		clawRate = 8,
		hold = nil,
		folded = false,
	}

	if state == "sting" then
		local s = Scorpion.STING
		local spread = phase(t, 0, 0.3)
		want.wrist = Vector3.new(3.6, 2.8, -6.2)
		want.aim = Vector3.new(5.0, 2.6, -7.6)
		want.wristL, want.aimL = mirror(want.wrist), mirror(want.aim)
		want.open, want.openL = 0.55 * spread + 0.2, 0.55 * spread + 0.2
		if t < s.strike then
			-- Rear back, trembling as it holds.
			local tremble = if t > s.strike - 0.3 then math.sin(now * 45) * 0.1 else 0
			want.tip = REARED_TIP + Vector3.new(tremble, 0, 0)
			want.tipRate = 9
			want.pitch = -0.09 * smooth(phase(t, 0, s.strike))
			want.lift = 0.2 * smooth(phase(t, 0, s.strike))
		elseif t < s.hit then
			-- The stab: straight onto the point, nothing smoothed.
			local p = phase(t, s.strike, s.hit)
			want.tip = REARED_TIP:Lerp(s.point, p * p)
			want.tipRate = 1000
			want.pitch = 0.1
			want.lift = -0.15
		elseif t < s.pullOut then
			-- Stuck in the sand, tugging.
			want.tip = s.point + Vector3.new(math.sin(now * 22) * 0.1, 0, 0)
			want.tipRate = 1000
			want.pitch = 0.1 + math.sin(now * 22) * 0.015
			want.lift = -0.15
		else
			want.tipRate = 7
		end
	elseif state == "grab" then
		local g = Scorpion.GRAB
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
		local d = Scorpion.DIG
		if t < d.take then
			local a, b = math.sin(t * 15), math.sin(t * 15 + math.pi)
			want.wrist = Vector3.new(2.0, -0.1 + 0.8 * math.max(0, a), -7.3 + 0.7 * a)
			want.aim = want.wrist + Vector3.new(-0.3, -0.6, -1)
			want.wristL = Vector3.new(-2.0, -0.1 + 0.8 * math.max(0, b), -7.3 + 0.7 * b)
			want.aimL = (want.wristL :: Vector3) + Vector3.new(0.3, -0.6, -1)
			want.open, want.openL = 0.45, 0.45
			want.clawRate = 22
			want.pitch = 0.15
			want.lift = -0.3
		else
			local p = smooth(phase(t, d.take, d.done))
			local low = Scorpion.GRAB_POINT - Vector3.new(0, 1.6, 0)
			holding(want, low:Lerp(Scorpion.HOLD, p), 0.12)
			want.clawRate = 30
			want.pitch = 0.15 * (1 - p)
			want.lift = -0.3 * (1 - p)
		end
	elseif state == "throw" then
		local w = Scorpion.THROW
		if t < w.turnUntil then
			holding(want, Scorpion.HOLD, 0.12)
		elseif t < w.windup then
			local p = smooth(phase(t, w.turnUntil, w.windup))
			holding(want, Scorpion.HOLD:Lerp(w.back, p), 0.12)
			want.pitch = -0.1 * p
			want.lift = 0.15 * p
		elseif t < w.release then
			local p = phase(t, w.windup, w.release)
			holding(want, w.back:Lerp(w.release_at, p * p), 0.12)
			want.pitch = 0.12
			want.lift = 0.05
		else
			-- Let go: the pincers spring open and follow through.
			want.wrist = Vector3.new(2.3, 3.4, -8.4)
			want.aim = Vector3.new(2.7, 3.2, -9.8)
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
		want.wrist = Vector3.new(2.3, 0.55, -6.8)
		want.aim = Vector3.new(2.7, 0.4, -8)
		want.wristL, want.aimL = mirror(want.wrist), mirror(want.aim)
		want.open, want.openL = 0.75, 0.75
		want.clawRate = 6
	end
	return want
end

-- Every frame --------------------------------------------------------------

local function groundY(look: Look, point: Vector3): number
	local result = Workspace:Raycast(point + Vector3.new(0, 6, 0), Vector3.new(0, -20, 0), look.params)
	return if result then result.Position.Y else point.Y
end

local function stepLegs(look: Look, base: CFrame, bodyCF: CFrame, folded: boolean, dt: number, now: number)
	local flatVelocity = Vector3.new(look.velocity.X, 0, look.velocity.Z)
	local speed = flatVelocity.Magnitude
	local stepTime = math.clamp(0.22 - speed * 0.009, 0.12, 0.22)
	local stepping = { false, false }
	for _, leg in look.legs do
		if leg.stepT then
			stepping[leg.group] = true
		end
	end
	for _, leg in look.legs do
		if folded then
			-- Knocked out: legs curl in under the body.
			local curled = bodyCF:PointToWorldSpace(leg.hip + Vector3.new(leg.side * 1.3, -1.3, 0))
			leg.foot = approachV(leg.foot, curled, 6, dt)
			leg.stepT = nil
			continue
		end
		if leg.stepT then
			leg.stepT = math.min(1, (leg.stepT :: number) + dt / stepTime)
			local s = leg.stepT :: number
			leg.foot = leg.from:Lerp(leg.to, smooth(s)) + Vector3.new(0, math.sin(math.pi * s) * STEP_HEIGHT, 0)
			if s >= 1 then
				leg.stepT = nil
				leg.foot = leg.to
			end
			continue
		end
		local rest = base:PointToWorldSpace(leg.rest)
		local drift = Vector3.new(rest.X - leg.foot.X, 0, rest.Z - leg.foot.Z).Magnitude
		local settle = speed < 0.4 and drift > 0.3 and now - look.lastStep > 0.25
		if (drift > STEP_REACH or settle) and not stepping[3 - leg.group] then
			local target = rest + flatVelocity * stepTime * 0.9
			target = Vector3.new(target.X, groundY(look, target), target.Z)
			leg.from = leg.foot
			leg.to = target
			leg.stepT = 0
			stepping[leg.group] = true
			look.lastStep = now
		end
	end
end

local function poseLeg(leg: Leg, bodyCF: CFrame, parts: { BasePart }, frames: { CFrame })
	local hip = bodyCF:PointToWorldSpace(leg.hip)
	local pole = bodyCF:VectorToWorldSpace(Vector3.new(leg.side, 1.5, 0))
	local knee, foot = Scorpion.ik2(hip, leg.foot, Scorpion.LEG[1], Scorpion.LEG[2], pole)
	local cf, length = between(hip, knee, pole, 0.25)
	leg.thigh.Size = Vector3.new(0.5, 0.5, length)
	table.insert(parts, leg.thigh)
	table.insert(frames, cf)
	cf, length = between(knee, foot, pole, 0.1)
	leg.shin.Size = Vector3.new(0.38, 0.38, length)
	table.insert(parts, leg.shin)
	table.insert(frames, cf)
end

local function poseClaw(claw: Claw, base: CFrame, bodyCF: CFrame, parts: { BasePart }, frames: { CFrame })
	local side = claw.side
	local shoulder = bodyCF:PointToWorldSpace(if side == 1 then Scorpion.SHOULDER else mirror(Scorpion.SHOULDER))
	local pole = bodyCF:VectorToWorldSpace(Vector3.new(side, 0.9, 0.5))
	local elbow, wrist = Scorpion.ik2(shoulder, base:PointToWorldSpace(claw.wrist), Scorpion.ARM[1], Scorpion.ARM[2], pole)
	local up = bodyCF.UpVector
	local cf, length = between(shoulder, elbow, up, 0.3)
	claw.upper.Size = Vector3.new(0.6, 0.6, length)
	table.insert(parts, claw.upper)
	table.insert(frames, cf)
	cf, length = between(elbow, wrist, up, 0.3)
	claw.fore.Size = Vector3.new(0.78, 0.72, length)
	table.insert(parts, claw.fore)
	table.insert(frames, cf)

	local aim = base:PointToWorldSpace(claw.aim)
	local dir = aim - wrist
	dir = if dir.Magnitude > 1e-3 then dir.Unit else bodyCF.LookVector
	local hand = CFrame.lookAt(wrist + dir * 0.55, wrist + dir * 2, up)
	table.insert(parts, claw.hand)
	table.insert(frames, hand)
	local tipCF = hand * CFrame.new(0, 0, -0.6)
	-- The outer finger barely moves; the inner one swings open toward the middle.
	table.insert(parts, claw.outer)
	table.insert(frames, tipCF * CFrame.new(side * 0.32, 0, 0) * CFrame.Angles(0, -side * claw.open * 0.35, 0) * CFrame.new(0, 0, -0.5))
	table.insert(parts, claw.inner)
	table.insert(frames, tipCF * CFrame.new(-side * 0.3, -0.05, 0) * CFrame.Angles(0, side * claw.open, 0) * CFrame.new(0, 0, -0.45))
end

function Look.update(look: Look, now: number, dt: number)
	local model = look.model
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

	local base = Scorpion.base(look.root.CFrame)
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
	local carryFrom = if typeof(carryFromValue) == "Vector3" then base:PointToObjectSpace(carryFromValue) else nil
	local want = wanted(look, state, t, now, carryFrom)

	look.lift = approach(look.lift, want.lift, 8, dt)
	look.pitch = approach(look.pitch, want.pitch, 8, dt)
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

	local bodyCF = base
		* CFrame.new(PIVOT)
		* CFrame.Angles(-look.pitch, 0, 0)
		* CFrame.new(-PIVOT)
		* CFrame.new(0, look.lift, 0)

	stepLegs(look, base, bodyCF, want.folded, dt, now)

	local parts: { BasePart } = {}
	local frames: { CFrame } = {}
	for _, item in look.static do
		table.insert(parts, item.part)
		table.insert(frames, bodyCF * item.offset)
	end

	-- The tail, solved in the body's frame (it rears with the body).
	local tipBody = bodyCF:PointToObjectSpace(base:PointToWorldSpace(look.tip))
	local yaw
	look.bend0, look.curl, yaw = Scorpion.solveTail(tipBody, look.bend0, look.curl)
	local points = Scorpion.tailPoints(look.bend0, look.curl, yaw)
	local sideAxis = bodyCF:VectorToWorldSpace(Vector3.new(math.cos(yaw), 0, -math.sin(yaw)))
	for i, segment in look.tail do
		local a = bodyCF:PointToWorldSpace(points[i])
		local b = bodyCF:PointToWorldSpace(points[i + 1])
		local extra = if i == #look.tail then 0 elseif i == #look.tail - 1 then 0.1 else 0.35
		local cf, length = between(a, b, sideAxis, extra)
		local width = Scorpion.TAIL_WIDTH[i]
		if i == #look.tail then
			segment.Size = Vector3.new(width, width, length)
		elseif i == #look.tail - 1 then
			segment.Size = Vector3.new(width, width * 1.05, length * 1.1)
		else
			segment.Size = Vector3.new(width * 0.95, width, length)
		end
		table.insert(parts, segment)
		table.insert(frames, cf)
	end

	for _, leg in look.legs do
		poseLeg(leg, bodyCF, parts, frames)
	end
	for _, claw in look.claws do
		poseClaw(claw, base, bodyCF, parts, frames)
	end

	Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)

	-- The boulder in its claws (from the moment it takes one until it lets go).
	local seed = model:GetAttribute("CarrySeed") :: number?
	local releasing = state == "throw" and t >= Scorpion.THROW.release
	if seed and look.hold and not releasing then
		if look.rock == nil or look.rockSeed ~= seed then
			if look.rock then
				look.rock:Destroy()
			end
			look.rock = Boulder.build(seed, false)
			look.rockSeed = seed
			look.rock.Parent = look.folder
		end
		local spin = if state == "throw" then CFrame.Angles(t * 2, 0, 0) else CFrame.new()
		look.rock:PivotTo(base * CFrame.new(look.hold :: Vector3) * spin)
	elseif look.rock then
		look.rock:Destroy()
		look.rock = nil
		look.rockSeed = nil
	end
end

return Look
