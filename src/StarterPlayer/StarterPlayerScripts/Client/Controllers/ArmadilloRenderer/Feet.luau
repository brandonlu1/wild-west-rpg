--!strict
--[[
	ArmadilloRenderer.Feet: Ironsides standing on its own feet (user,
	2026-12-05, on why it looked off: its feet never moved, every move was
	its body bending over them). Each foot stays where it was put down on
	the sand until the body has moved off it or turned away, then steps:
	lifted, carried and put down again, one foot at a time. The legs bend
	to reach them (Limb), so a body that drops or lunges bends its knees.

	A move can ask for each foot somewhere other than where it stands at
	rest (`steps`: studs in the ground's frame, forward -Z), as a step in
	with a strike. `plant` (0..1) is how much the feet stand on the ground;
	at 0 the legs keep the pose's own turns (walking, tucked in the air,
	sitting with its legs out).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Armadillo = require(ReplicatedStorage.Shared.Monsters.Armadillo)
local ArmadilloMesh = require(ReplicatedStorage.Shared.Tables.ArmadilloMesh)
local Ease = require(script.Parent.Ease)
local Limb = require(script.Parent.Limb)

local Feet = {}

local MESH = ArmadilloMesh :: any
local S = Armadillo.SCALE
local smoothstep = Ease.smoothstep

local STEP_AT = 1.1 -- studs a foot is left behind before it steps
local TURN_AT = 0.6 -- radians the body turns away from a foot before it steps
local STEP_TIME = 0.2 -- seconds a step takes
local STEP_LIFT = 1.1 -- studs a foot is lifted at the middle of a step
local KNEE_PULL = 0.5 -- how much the knees are pulled forward of where the pose bends them

export type Side = "L" | "R"
export type Steps = { L: Vector3, R: Vector3 }

type Leg = {
	thigh: string,
	shin: string,
	foot: string,
	hip: Vector3, -- its joints at rest, in the model's frame
	knee: Vector3,
	ankle: Vector3,
	upper: number,
	lower: number,
	thighDir: Vector3, -- its bones' directions at rest
	shinDir: Vector3,
}

type Foot = {
	at: Vector3, -- the ankle where it was put down (world)
	facing: CFrame, -- its turn as it was put down (world)
	from: Vector3?, -- stepping: lifted from here ...
	fromFacing: CFrame,
	stepAt: number, -- ... at this time
}

export type Feet = { L: Foot?, R: Foot? }

local function leg(side: Side): Leg
	local thigh, shin, foot = "Thigh" .. side, "Shin" .. side, "Foot" .. side
	local hip = (MESH.bones[thigh].head :: Vector3) * S
	local knee = (MESH.bones[shin].head :: Vector3) * S
	local ankle = (MESH.bones[foot].head :: Vector3) * S
	return {
		thigh = thigh,
		shin = shin,
		foot = foot,
		hip = hip,
		knee = knee,
		ankle = ankle,
		upper = (knee - hip).Magnitude,
		lower = (ankle - knee).Magnitude,
		thighDir = (knee - hip).Unit,
		shinDir = (ankle - knee).Unit,
	}
end

local LEGS: { [Side]: Leg } = { L = leg("L"), R = leg("R") }
local SIDES: { Side } = { "L", "R" }
local FORWARD = Vector3.new(0, 0, -1)

function Feet.new(): Feet
	return {}
end

-- Both feet lifted off the ground (it is a ball): they are put down afresh where the pose has them.
function Feet.lift(feet: Feet)
	feet.L = nil
	feet.R = nil
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function turnedAway(foot: Foot, base: CFrame): number
	local a, b = flat(foot.facing.LookVector), flat(base.LookVector)
	if a.Magnitude < 1e-4 or b.Magnitude < 1e-4 then
		return 0
	end
	return math.acos(math.clamp(a.Unit:Dot(b.Unit), -1, 1))
end

-- Where a foot is on the ground (world) and how it is turned: put down, or
-- part way through a step to `home`.
local function standing(foot: Foot, home: Vector3, base: CFrame, now: number): (Vector3, CFrame)
	local from = foot.from
	if from == nil then
		return foot.at, foot.facing
	end
	local u = smoothstep((now - foot.stepAt) / STEP_TIME)
	return from:Lerp(home, u) + Vector3.yAxis * (STEP_LIFT * math.sin(math.pi * u)), foot.fromFacing:Lerp(base.Rotation, u)
end

-- Lays the legs: turns the thighs, shins and feet (`deltas`, as Look's
-- poseFor, whose first solve gave `moves`) so each foot stands where it is
-- on the ground, `plant` of the way from where the pose put it. Steps a
-- foot the body has left behind. Returns where feet were put down this
-- frame (world), for their dust and thud.
function Feet.stand(feet: Feet, deltas: { [string]: CFrame }, moves: { [string]: CFrame }, modelFrame: CFrame, base: CFrame, plant: number, steps: Steps?, now: number): { Vector3 }
	local landed: { Vector3 } = {}
	local homes: { [Side]: Vector3 } = {}
	local posed: { [Side]: Vector3 } = {}
	for _, side in SIDES do
		local info = LEGS[side]
		local wanted = info.ankle + (if steps then steps[side] else Vector3.zero)
		homes[side] = base * wanted
		posed[side] = modelFrame * ((moves[info.shin] or CFrame.identity) * info.ankle)
		local foot = feet[side]
		if foot == nil or plant <= 0 then
			-- Not standing on it: it goes where the pose has it, put down from there when it stands again.
			feet[side] = {
				at = Vector3.new(posed[side].X, homes[side].Y, posed[side].Z),
				facing = base.Rotation,
				from = nil,
				fromFacing = base.Rotation,
				stepAt = now,
			}
		end
	end
	if plant <= 0 then
		return landed
	end

	-- A step finishing; else the foot furthest behind steps (one at a time).
	local stepping = false
	for _, side in SIDES do
		local foot = feet[side] :: Foot
		if foot.from then
			if now - foot.stepAt >= STEP_TIME then
				foot.at, foot.facing, foot.from = homes[side], base.Rotation, nil
				table.insert(landed, homes[side])
			else
				stepping = true
			end
		end
	end
	if not stepping then
		local worst: Side? = nil
		local worstBy = 0
		for _, side in SIDES do
			local foot = feet[side] :: Foot
			local by = math.max(flat(homes[side] - foot.at).Magnitude / STEP_AT, turnedAway(foot, base) / TURN_AT)
			if by > 1 and by > worstBy then
				worst, worstBy = side, by
			end
		end
		if worst then
			local foot = feet[worst] :: Foot
			foot.from, foot.fromFacing, foot.stepAt = foot.at, foot.facing, now
		end
	end

	-- The legs reach down to the feet.
	local hips = moves.Hips or CFrame.identity
	local toModel = modelFrame.Rotation:Inverse()
	for _, side in SIDES do
		local info = LEGS[side]
		local foot = feet[side] :: Foot
		local onGround, facing = standing(foot, homes[side], base, now)
		local target = modelFrame:PointToObjectSpace(posed[side]:Lerp(onGround, plant))
		local footTurn = toModel * facing
		local hip = hips * info.hip
		local kneePosed = (moves[info.thigh] or CFrame.identity) * info.knee
		local pole = (kneePosed - hip).Unit + hips:VectorToWorldSpace(FORWARD) * KNEE_PULL
		local knee, ankle = Limb.bend(hip, target, info.upper, info.lower, pole)
		local thighTurn = Limb.between(hips:VectorToWorldSpace(info.thighDir), (knee - hip).Unit)
		local thighR = thighTurn * hips.Rotation
		local shinTurn = Limb.between(thighR:VectorToWorldSpace(info.shinDir), (ankle - knee).Unit)
		local shinR = shinTurn * thighR
		local footPosed = deltas[info.foot] or CFrame.identity
		deltas[info.thigh] = thighTurn
		deltas[info.shin] = shinTurn
		deltas[info.foot] = footPosed:Lerp(footTurn * shinR:Inverse(), plant)
	end
	return landed
end

return Feet
