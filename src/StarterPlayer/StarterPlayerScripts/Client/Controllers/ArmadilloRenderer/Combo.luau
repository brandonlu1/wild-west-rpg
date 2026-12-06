--!strict
--[[
	ArmadilloRenderer.Combo: Ironsides' claw combo as a whole-body motion
	(user, 2026-12-05: "i want the arm and body to fully look like its
	winding up to swipe ... look online at melee final bosses and see how
	dynamic their movements are").

	Built the way heavy melee attacks are animated:
	  - each strike has a wind-up (its weight sinks back onto one leg, the
	    body coils away, the claws drawn back), a fast strike, a
	    follow-through past the hit, a held pose, and a recovery
	  - the turn runs up the body: the hips lead, the spine, chest, neck and
	    shoulder follow, the claws land on the beat, and the forearm, paw
	    and tail trail behind it (LEADS), so the arm drags and whips through
	  - the head and tail swing against the body to balance it
	  - its jaw snaps open on each strike
	Strikes land when Shared Monsters/Armadillo comboHits says (the
	server's timing), so the claws meet the hit.

	Turns are about each joint in the model's axes (+X tips a hanging limb
	forward and a body back; +Y turns the left side back; -Z lifts the
	left arm out to the side), as Look's poseFor. The left arm swings: the
	right one holds the cannon.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Armadillo = require(ReplicatedStorage.Shared.Monsters.Armadillo)
local ArmadilloMesh = require(ReplicatedStorage.Shared.Tables.ArmadilloMesh)
local Ease = require(script.Parent.Ease)

local Combo = {}

local CO = Armadillo.COMBO
local smoothstep = Ease.smoothstep

type Turn = { number } -- x, y, z radians
type Pose = { [string]: Turn } -- by bone; "body" = the whole body's offset (studs: x, y, z)

-- Seconds each part runs ahead of the beat (negative: behind it). The hips
-- and the weight lead each strike, the claws land on it, the forearm, paw
-- and tail trail after.
local LEADS: { [string]: number } = {
	Hips = 0.09,
	Spine = 0.06,
	Chest = 0.04,
	Neck = 0.02,
	Head = 0,
	Jaw = 0.02,
	UpperArmL = 0,
	ForearmL = -0.03,
	PawL = -0.05,
	UpperArmR = 0,
	ForearmR = -0.03,
	PawR = -0.05,
	ThighL = 0.09,
	ThighR = 0.09,
	ShinL = 0.07,
	ShinR = 0.07,
	Tail1 = -0.04,
	Tail2 = -0.08,
	Tail3 = -0.12,
	Tail4 = -0.16,
	Tail5 = -0.2,
	body = 0.06,
}

-- The key poses.
local POSES: { [string]: Pose } = {
	rest = {},
	-- Coiled for the rake: weight back on the right leg, body turned left
	-- side back, claws drawn out and back, head held on its target, tail
	-- swung the other way.
	coil = {
		Hips = { 0, 0.22, 0 },
		Spine = { 0.05, 0.2, 0.04 },
		Chest = { 0.1, 0.25, 0.06 },
		Neck = { 0, -0.25, 0 },
		Head = { -0.05, -0.2, 0 },
		UpperArmL = { -0.4, 0.7, -1.15 },
		ForearmL = { 0.7, 0, 0 },
		PawL = { 0.3, 0, 0 },
		ThighR = { 0.2, 0, 0 },
		ShinR = { -0.3, 0, 0 },
		ThighL = { -0.1, 0, 0 },
		Tail1 = { 0, -0.25, 0 },
		Tail2 = { 0, -0.2, 0 },
		Tail3 = { 0, -0.2, 0 },
		body = { 0.3, -0.7, 0.7 },
	},
	-- The rake lands: weight thrown forward onto the left leg, the body
	-- uncoiled past square, claws through the front, jaw open.
	rake = {
		Hips = { -0.08, -0.28, 0 },
		Spine = { -0.1, -0.25, -0.03 },
		Chest = { -0.12, -0.3, -0.05 },
		Neck = { 0, 0.15, 0 },
		Head = { -0.05, 0.1, 0 },
		Jaw = { -0.45, 0, 0 },
		UpperArmL = { 0.9, -1.0, -0.6 },
		ForearmL = { 0.15, 0, 0 },
		PawL = { -0.2, 0, 0 },
		ThighL = { 0.35, 0, 0 },
		ShinL = { -0.2, 0, 0 },
		ThighR = { -0.25, 0, 0 },
		Tail1 = { 0, 0.3, 0 },
		Tail2 = { 0, 0.25, 0 },
		Tail3 = { 0, 0.25, 0 },
		body = { -0.3, -0.9, -1.3 },
	},
	-- Followed through: the claws carried on across, held a moment.
	rakeThrough = {
		Hips = { -0.06, -0.3, 0 },
		Spine = { -0.08, -0.28, -0.04 },
		Chest = { -0.1, -0.32, -0.06 },
		Neck = { 0, 0.2, 0 },
		Head = { 0, 0.15, 0 },
		Jaw = { -0.3, 0, 0 },
		UpperArmL = { 0.7, -1.45, -0.5 },
		ForearmL = { 0.35, 0, 0 },
		ThighL = { 0.3, 0, 0 },
		ShinL = { -0.2, 0, 0 },
		ThighR = { -0.2, 0, 0 },
		Tail1 = { 0, 0.4, 0 },
		Tail2 = { 0, 0.35, 0 },
		Tail3 = { 0, 0.3, 0 },
		body = { -0.2, -0.8, -1.4 },
	},
	-- Coiled the other way for the backhand: turned right side back, claws
	-- drawn across to the right and up.
	backCoil = {
		Hips = { 0, -0.4, 0 },
		Spine = { 0.05, -0.38, -0.04 },
		Chest = { 0.1, -0.45, -0.06 },
		Neck = { 0, 0.3, 0 },
		Head = { -0.05, 0.25, 0 },
		UpperArmL = { 0.4, -1.6, -0.9 },
		ForearmL = { 0.8, 0, 0 },
		PawL = { 0.3, 0, 0 },
		ThighL = { 0.25, 0, 0 },
		ShinL = { -0.3, 0, 0 },
		Tail1 = { 0, 0.35, 0 },
		Tail2 = { 0, 0.3, 0 },
		body = { -0.2, -0.7, -1.1 },
	},
	-- The backhand lands: a step in with the right leg, turned through to the left.
	backhand = {
		Hips = { -0.06, 0.3, 0 },
		Spine = { -0.08, 0.28, 0.03 },
		Chest = { -0.1, 0.35, 0.05 },
		Neck = { 0, -0.2, 0 },
		Head = { -0.05, -0.15, 0 },
		Jaw = { -0.45, 0, 0 },
		UpperArmL = { 0.85, 0.95, -1.0 },
		ForearmL = { 0.1, 0, 0 },
		PawL = { -0.2, 0, 0 },
		ThighR = { 0.35, 0, 0 },
		ShinR = { -0.2, 0, 0 },
		ThighL = { -0.2, 0, 0 },
		Tail1 = { 0, -0.35, 0 },
		Tail2 = { 0, -0.3, 0 },
		Tail3 = { 0, -0.25, 0 },
		body = { 0.2, -0.9, -1.6 },
	},
	backThrough = {
		Hips = { -0.05, 0.3, 0 },
		Spine = { -0.06, 0.3, 0.04 },
		Chest = { -0.08, 0.36, 0.06 },
		Neck = { 0, -0.25, 0 },
		Jaw = { -0.25, 0, 0 },
		UpperArmL = { 0.6, 1.25, -1.15 },
		ForearmL = { 0.3, 0, 0 },
		ThighR = { 0.3, 0, 0 },
		ShinR = { -0.2, 0, 0 },
		ThighL = { -0.15, 0, 0 },
		Tail1 = { 0, -0.4, 0 },
		Tail2 = { 0, -0.35, 0 },
		body = { 0.2, -0.8, -1.6 },
	},
	-- Reared up, arched back, the claws high over its head, jaw wide.
	raise = {
		Hips = { 0.12, 0, 0 },
		Spine = { 0.18, 0, 0 },
		Chest = { 0.25, 0, 0 },
		Neck = { 0.15, 0, 0 },
		Head = { 0.2, 0, 0 },
		Jaw = { -0.6, 0, 0 },
		UpperArmL = { 2.3, 0.1, -0.5 },
		ForearmL = { 0.5, 0, 0 },
		ThighL = { -0.1, 0, 0 },
		ThighR = { -0.1, 0, 0 },
		Tail1 = { -0.25, 0, 0 },
		Tail2 = { -0.2, 0, 0 },
		body = { 0, 0.5, 0.6 },
	},
	-- Slammed down with all its weight: folded over, claws into the sand.
	slam = {
		Hips = { -0.15, 0, 0 },
		Spine = { -0.3, 0, 0 },
		Chest = { -0.42, 0, 0 },
		Neck = { -0.2, 0, 0 },
		Head = { -0.1, 0, 0 },
		Jaw = { -0.5, 0, 0 },
		UpperArmL = { -0.3, 0, -0.3 },
		ForearmL = { -0.1, 0, 0 },
		ThighL = { 0.45, 0, 0 },
		ThighR = { 0.45, 0, 0 },
		ShinL = { -0.5, 0, 0 },
		ShinR = { -0.5, 0, 0 },
		Tail1 = { 0.3, 0, 0 },
		Tail2 = { 0.25, 0, 0 },
		body = { 0, -1.6, -1.6 },
	},
	slamLow = {
		Hips = { -0.12, 0, 0 },
		Spine = { -0.26, 0, 0 },
		Chest = { -0.36, 0, 0 },
		Neck = { -0.15, 0, 0 },
		Jaw = { -0.2, 0, 0 },
		UpperArmL = { -0.2, 0, -0.3 },
		ThighL = { 0.4, 0, 0 },
		ThighR = { 0.4, 0, 0 },
		ShinL = { -0.45, 0, 0 },
		ShinR = { -0.45, 0, 0 },
		body = { 0, -1.4, -1.6 },
	},
}

-- The same pose for the other side: left and right swapped, turns about Y and Z reversed.
local function mirror(pose: Pose): Pose
	local out: Pose = {}
	for part, turn in pose do
		if part == "body" then
			out.body = { -turn[1], turn[2], turn[3] }
		else
			local last = string.sub(part, -1)
			local name = if last == "L" then string.sub(part, 1, -2) .. "R" elseif last == "R" then string.sub(part, 1, -2) .. "L" else part
			out[name] = { turn[1], -turn[2], -turn[3] }
		end
	end
	return out
end

-- The pose with both arms doing what the left one does.
local function bothArms(pose: Pose): Pose
	local out: Pose = table.clone(pose)
	for part, turn in mirror(pose) do
		if string.sub(part, -1) == "R" then
			out[part] = turn
		end
	end
	return out
end

-- Bare-handed (the cannon thrown): a rake with each hand in turn, the
-- left's follow-through already the right's coil, and both fists slammed down.
POSES.coilR = mirror(POSES.coil)
POSES.rakeR = mirror(POSES.rake)
POSES.rakeThroughR = mirror(POSES.rakeThrough)
POSES.raise2 = bothArms(POSES.raise)
POSES.slam2 = bothArms(POSES.slam)
POSES.slamLow2 = bothArms(POSES.slamLow)

-- Which poses are strikes: the move into them accelerates (snaps into the hit).
local STRIKES = { rake = true, backhand = true, slam = true, rakeR = true, slam2 = true }

type Key = { t: number, pose: string }

-- The combo's timeline: the key poses at their times (bare-handed: both hands).
local function timeline(count: number, hold: number, armed: boolean): { Key }
	local hits = Armadillo.comboHits(count, hold)
	local keys: { Key } = {
		{ t = 0, pose = "rest" },
		{ t = hits[1] - 0.14, pose = "coil" },
		{ t = hits[1], pose = "rake" },
		{ t = hits[1] + 0.12, pose = "rakeThrough" },
		{ t = hits[2] - 0.16, pose = if armed then "backCoil" else "coilR" },
		{ t = hits[2], pose = if armed then "backhand" else "rakeR" },
		{ t = hits[2] + 0.12, pose = if armed then "backThrough" else "rakeThroughR" },
	}
	if count >= 3 then
		local raise, slam, low = if armed then "raise" else "raise2", if armed then "slam" else "slam2", if armed then "slamLow" else "slamLow2"
		table.insert(keys, { t = hits[2] + CO.raise, pose = raise })
		table.insert(keys, { t = hits[3] - 0.07, pose = raise })
		table.insert(keys, { t = hits[3], pose = slam })
		table.insert(keys, { t = hits[3] + 0.3, pose = low })
	end
	table.insert(keys, { t = Armadillo.comboDone(count, hold), pose = "rest" })
	return keys
end

local ZERO: Turn = { 0, 0, 0 }

local function sample(keys: { Key }, part: string, t: number): Turn
	if t <= keys[1].t then
		return POSES[keys[1].pose][part] or ZERO
	end
	for k = 1, #keys - 1 do
		local a, b = keys[k], keys[k + 1]
		if t <= b.t then
			local u = math.clamp((t - a.t) / math.max(b.t - a.t, 1e-3), 0, 1)
			u = if STRIKES[b.pose] then u * u else smoothstep(u) -- snapping into a strike, easing elsewhere
			local from, to = POSES[a.pose][part] or ZERO, POSES[b.pose][part] or ZERO
			return { from[1] + (to[1] - from[1]) * u, from[2] + (to[2] - from[2]) * u, from[3] + (to[3] - from[3]) * u }
		end
	end
	return POSES[keys[#keys].pose][part] or ZERO
end

export type Add = (name: string, turn: CFrame) -> ()

-- Its pose `t` seconds into a combo of `count` strikes, the slam held `hold`
-- (`armed`: the cannon under its arm; else both hands): turns through `add`,
-- and the whole body's offset.
function Combo.pose(add: Add, t: number, count: number, hold: number, armed: boolean): CFrame
	local keys = timeline(count, hold, armed)
	for part, lead in LEADS do
		if part ~= "body" then
			local turn = sample(keys, part, t + lead)
			if turn[1] ~= 0 or turn[2] ~= 0 or turn[3] ~= 0 then
				add(part, CFrame.Angles(turn[1], turn[2], turn[3]))
			end
		end
	end
	local body = sample(keys, "body", t + LEADS.body)
	return CFrame.new(body[1], body[2], body[3])
end

-- The right arm free of the cannon: turned from holding it to hang as the
-- left one does (mirrored), so the bare-handed poses fit it.
local MESH = ArmadilloMesh :: any

local function boneDir(name: string): Vector3
	local bone = MESH.bones[name]
	return ((bone.tail :: Vector3) - (bone.head :: Vector3)).Unit
end

local function mirrorX(v: Vector3): Vector3
	return Vector3.new(-v.X, v.Y, v.Z)
end

local function between(from: Vector3, to: Vector3): CFrame
	local axis = from:Cross(to)
	local s = axis.Magnitude
	if s < 1e-6 then
		return CFrame.identity
	end
	return CFrame.fromAxisAngle(axis / s, math.atan2(s, from:Dot(to)))
end

local FREE_UPPER = between(boneDir("UpperArmR"), mirrorX(boneDir("UpperArmL")))
local FREE_FORE = between(FREE_UPPER:VectorToWorldSpace(boneDir("ForearmR")), mirrorX(boneDir("ForearmL")))

-- `share` (0..1) of the way from holding the cannon to hanging free. Added
-- after the pose's own turns of that arm, so they turn the free arm.
function Combo.freeRightArm(add: Add, share: number)
	if share <= 0 then
		return
	end
	add("UpperArmR", CFrame.identity:Lerp(FREE_UPPER, share))
	add("ForearmR", CFrame.identity:Lerp(FREE_FORE, share))
end

return Combo
