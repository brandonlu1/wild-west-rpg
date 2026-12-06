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
	  - each strike steps in: the feet move (Feet) and the legs take the
	    weight, so the spine bends little and the head stays up (Gaze)
	  - the tail swings against the body to balance it
	  - its jaw snaps open on each strike, and it sinks into the landing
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
local Limb = require(script.Parent.Limb)

local Combo = {}

local CO = Armadillo.COMBO
local smoothstep = Ease.smoothstep

type Turn = { number } -- x, y, z radians
type Pose = { [string]: Turn } -- by bone; "body" = the whole body's offset (studs: x, y, z)

-- Seconds each part runs ahead of the beat (negative: behind it). The feet
-- and hips lead each strike, the claws land on it, the forearm, paw and
-- tail trail after.
local LEADS: { [string]: number } = {
	stepL = 0.2,
	stepR = 0.2,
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
	Tail1 = -0.04,
	Tail2 = -0.08,
	Tail3 = -0.12,
	Tail4 = -0.16,
	Tail5 = -0.2,
	body = 0.06,
}

-- Not turns: where the body is ("body") and where each foot stands
-- ("stepL", "stepR"), studs in the ground's frame from rest (forward -Z).
local OFFSETS = { body = true, stepL = true, stepR = true }

-- The key poses. The spine bends little; the hips twist and drive and the
-- legs carry the weight (Feet bends them to the planted feet).
local POSES: { [string]: Pose } = {
	rest = {},
	-- Coiled for the rake: the right foot back to brace, weight sunk back
	-- onto it, the hips turned left side back, claws drawn up and back, the
	-- tail swung the other way.
	coil = {
		Hips = { 0, 0.32, 0 },
		Spine = { 0.04, 0.18, 0.04 },
		Chest = { 0.06, 0.22, 0.06 },
		Neck = { 0, -0.15, 0 },
		UpperArmL = { -0.2, 0.8, -1.5 },
		ForearmL = { 0.7, 0, 0 },
		PawL = { 0.3, 0, 0 },
		Tail1 = { 0, -0.25, 0 },
		Tail2 = { 0, -0.2, 0 },
		Tail3 = { 0, -0.2, 0 },
		body = { 0.4, -0.9, 0.9 },
		stepR = { 0.5, 0, 1.2 },
	},
	-- The rake lands: the left foot stamped forward, weight thrown low onto
	-- it, the hips driven round past square, claws down across the front.
	rake = {
		Hips = { -0.05, -0.42, 0 },
		Spine = { -0.06, -0.22, -0.03 },
		Chest = { -0.08, -0.24, -0.05 },
		Neck = { 0, 0.1, 0 },
		Jaw = { -0.45, 0, 0 },
		UpperArmL = { 0.9, -1.0, -0.6 },
		ForearmL = { 0.15, 0, 0 },
		PawL = { -0.2, 0, 0 },
		Tail1 = { 0, 0.3, 0 },
		Tail2 = { 0, 0.25, 0 },
		Tail3 = { 0, 0.25, 0 },
		body = { -0.3, -1.3, -1.8 },
		stepL = { -0.5, 0, -2.8 },
		stepR = { 0.5, 0, 1.2 },
	},
	-- Followed through: the claws carried on across, held a moment.
	rakeThrough = {
		Hips = { -0.04, -0.46, 0 },
		Spine = { -0.05, -0.25, -0.04 },
		Chest = { -0.07, -0.27, -0.06 },
		Neck = { 0, 0.15, 0 },
		Jaw = { -0.3, 0, 0 },
		UpperArmL = { 0.7, -1.45, -0.5 },
		ForearmL = { 0.35, 0, 0 },
		Tail1 = { 0, 0.4, 0 },
		Tail2 = { 0, 0.35, 0 },
		Tail3 = { 0, 0.3, 0 },
		body = { -0.2, -1.2, -1.9 },
		stepL = { -0.5, 0, -2.8 },
		stepR = { 0.5, 0, 1.2 },
	},
	-- Coiled the other way for the backhand: hips turned right side back,
	-- claws drawn across to the right and up, still on the front foot.
	backCoil = {
		Hips = { 0, -0.45, 0 },
		Spine = { 0.04, -0.3, -0.04 },
		Chest = { 0.06, -0.35, -0.06 },
		Neck = { 0, 0.2, 0 },
		UpperArmL = { 0.4, -1.6, -0.9 },
		ForearmL = { 0.8, 0, 0 },
		PawL = { 0.3, 0, 0 },
		Tail1 = { 0, 0.35, 0 },
		Tail2 = { 0, 0.3, 0 },
		body = { -0.3, -1.0, -1.2 },
		stepL = { -0.5, 0, -2.8 },
		stepR = { 0.5, 0, 1.2 },
	},
	-- The backhand lands: a long step in with the right foot (the server
	-- moves it COMBO.step forward too), turned through to the left.
	backhand = {
		Hips = { -0.05, 0.42, 0 },
		Spine = { -0.06, 0.22, 0.03 },
		Chest = { -0.08, 0.26, 0.05 },
		Neck = { 0, -0.15, 0 },
		Jaw = { -0.45, 0, 0 },
		UpperArmL = { 0.85, 0.95, -1.0 },
		ForearmL = { 0.1, 0, 0 },
		PawL = { -0.2, 0, 0 },
		Tail1 = { 0, -0.35, 0 },
		Tail2 = { 0, -0.3, 0 },
		Tail3 = { 0, -0.25, 0 },
		body = { 0.3, -1.3, -0.9 },
		stepL = { -0.5, 0, 0.2 },
		stepR = { 0.6, 0, -1.8 },
	},
	backThrough = {
		Hips = { -0.04, 0.46, 0 },
		Spine = { -0.05, 0.25, 0.04 },
		Chest = { -0.07, 0.28, 0.06 },
		Neck = { 0, -0.2, 0 },
		Jaw = { -0.25, 0, 0 },
		UpperArmL = { 0.6, 1.25, -1.15 },
		ForearmL = { 0.3, 0, 0 },
		Tail1 = { 0, -0.4, 0 },
		Tail2 = { 0, -0.35, 0 },
		body = { 0.3, -1.2, -1.0 },
		stepL = { -0.5, 0, 0.2 },
		stepR = { 0.6, 0, -1.8 },
	},
	-- Reared up in a wide stance, arched back, the claws high over its head, jaw wide.
	raise = {
		Hips = { 0.1, 0, 0 },
		Spine = { 0.15, 0, 0 },
		Chest = { 0.2, 0, 0 },
		Neck = { 0.1, 0, 0 },
		Head = { 0.15, 0, 0 },
		Jaw = { -0.6, 0, 0 },
		UpperArmL = { 2.3, 0.1, -0.5 },
		ForearmL = { 0.5, 0, 0 },
		Tail1 = { -0.25, 0, 0 },
		Tail2 = { -0.2, 0, 0 },
		body = { 0, 0.3, 0.6 },
		stepL = { -1.0, 0, -0.6 },
		stepR = { 1.0, 0, -0.6 },
	},
	-- Slammed down with all its weight: dropped into a deep squat, the
	-- claws driven into the sand ahead (Arms), the head up on its target.
	slam = {
		Hips = { -0.1, 0, 0 },
		Spine = { -0.18, 0, 0 },
		Chest = { -0.22, 0, 0 },
		Neck = { 0.05, 0, 0 },
		Jaw = { -0.5, 0, 0 },
		UpperArmL = { 0.9, 0, -0.3 },
		ForearmL = { 0.1, 0, 0 },
		Tail1 = { 0.3, 0, 0 },
		Tail2 = { 0.25, 0, 0 },
		body = { 0, -2.3, -1.2 },
		stepL = { -1.0, 0, -0.6 },
		stepR = { 1.0, 0, -0.6 },
	},
	slamLow = {
		Hips = { -0.08, 0, 0 },
		Spine = { -0.15, 0, 0 },
		Chest = { -0.18, 0, 0 },
		Jaw = { -0.2, 0, 0 },
		UpperArmL = { 0.8, 0, -0.3 },
		body = { 0, -2.0, -1.1 },
		stepL = { -1.0, 0, -0.6 },
		stepR = { 1.0, 0, -0.6 },
	},
}

-- The same pose for the other side: left and right swapped, turns about Y
-- and Z reversed, offsets across X.
local function mirror(pose: Pose): Pose
	local out: Pose = {}
	for part, turn in pose do
		local last = string.sub(part, -1)
		local name = if last == "L" then string.sub(part, 1, -2) .. "R" elseif last == "R" then string.sub(part, 1, -2) .. "L" else part
		out[name] = if OFFSETS[part] then { -turn[1], turn[2], turn[3] } else { turn[1], -turn[2], -turn[3] }
	end
	return out
end

-- The pose with both arms doing what the left one does.
local function bothArms(pose: Pose): Pose
	local out: Pose = table.clone(pose)
	for part, turn in mirror(pose) do
		if not OFFSETS[part] and string.sub(part, -1) == "R" then
			out[part] = turn
		end
	end
	return out
end

-- The other hand's strike on the feet of `like`: it keeps stepping forward
-- through the combo instead of shuffling back to swap feet.
local function otherHand(pose: Pose, like: Pose): Pose
	local out = mirror(pose)
	out.stepL, out.stepR = like.stepL, like.stepR
	return out
end

-- Bare-handed (the cannon thrown): a rake with each hand in turn, and both fists slammed down.
POSES.coilR = otherHand(POSES.coil, POSES.backCoil)
POSES.rakeR = otherHand(POSES.rake, POSES.backhand)
POSES.rakeThroughR = otherHand(POSES.rakeThrough, POSES.backThrough)
POSES.raise2 = bothArms(POSES.raise)
POSES.slam2 = bothArms(POSES.slam)
POSES.slamLow2 = bothArms(POSES.slamLow)

-- Which poses are strikes: the move into them accelerates (snaps into the hit).
local STRIKES = { rake = true, backhand = true, slam = true, rakeR = true, slam2 = true }

local STRIKE_SINK = 0.45 -- studs it sinks into each strike as it lands (Ease.bounce) ...
local SLAM_SINK = 0.9 -- ... and into the slam
local STRIKE_SHUDDER = 0.06 -- radians its chest shudders with it
local SLAM_PAW = Vector3.new(2.8, 2.4, -9.5) -- where the slam drives the right wrist (ground frame; the left's mirrored)
local TREMBLE = 0.015 -- radians it trembles holding the claws up for the slam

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

local function vector(turn: Turn): Vector3
	return Vector3.new(turn[1], turn[2], turn[3])
end

export type Add = (name: string, turn: CFrame) -> ()

export type ComboPose = {
	body: CFrame, -- the whole body's offset
	steps: { L: Vector3, R: Vector3 }, -- where each foot stands (Feet)
	paws: { L: Vector3?, R: Vector3? }, -- the slam: where the wrists are driven (ground frame) ...
	grip: number, -- ... this much (0..1)
}

-- Its pose `t` seconds into a combo of `count` strikes, the slam held `hold`
-- (`armed`: the cannon under its arm; else both hands): turns through
-- `add`, where the body and feet go, and the claws in the sand.
function Combo.pose(add: Add, t: number, count: number, hold: number, armed: boolean, now: number): ComboPose
	local keys = timeline(count, hold, armed)
	for part, lead in LEADS do
		if not OFFSETS[part] then
			local turn = sample(keys, part, t + lead)
			if turn[1] ~= 0 or turn[2] ~= 0 or turn[3] ~= 0 then
				add(part, CFrame.Angles(turn[1], turn[2], turn[3]))
			end
		end
	end
	local body = vector(sample(keys, "body", t + LEADS.body))

	-- Each strike lands with its weight: the body sinks in and settles, the chest shudders.
	local hits = Armadillo.comboHits(count, hold)
	for i, at in hits do
		local bounce = Ease.bounce(t - at)
		if bounce ~= 0 then
			body -= Vector3.new(0, (if i == 3 then SLAM_SINK else STRIKE_SINK) * bounce, 0)
			add("Chest", CFrame.Angles(-STRIKE_SHUDDER * bounce, 0, 0))
		end
	end

	-- Straining, the claws held up for the slam: a tremble through the chest and arms.
	local grip = 0
	if count >= 3 then
		local strain = Ease.window(t, hits[2] + CO.raise, hits[2] + CO.raise + 0.1, hits[3] - 0.1, hits[3] - 0.05)
		if strain > 0 then
			add("Chest", CFrame.Angles(TREMBLE * math.sin(now * 33) * strain, 0, TREMBLE * math.sin(now * 29) * strain))
			add("UpperArmL", CFrame.Angles(2 * TREMBLE * math.sin(now * 37) * strain, 0, 0))
			add("UpperArmR", CFrame.Angles(2 * TREMBLE * math.sin(now * 41) * strain, 0, 0))
		end
		grip = Ease.window(t, hits[3] - 0.04, hits[3], hits[3] + 0.35, hits[3] + 0.6)
	end
	return {
		body = CFrame.new(body),
		steps = { L = vector(sample(keys, "stepL", t + LEADS.stepL)), R = vector(sample(keys, "stepR", t + LEADS.stepR)) },
		paws = { L = Vector3.new(-SLAM_PAW.X, SLAM_PAW.Y, SLAM_PAW.Z), R = if armed then nil else SLAM_PAW },
		grip = grip,
	}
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

local FREE_UPPER = Limb.between(boneDir("UpperArmR"), mirrorX(boneDir("UpperArmL")))
local FREE_FORE = Limb.between(FREE_UPPER:VectorToWorldSpace(boneDir("ForearmR")), mirrorX(boneDir("ForearmL")))

-- The paws' claws as modelled (tools/monsters/armadillo.py): the right's
-- hook up round the barrel's underside, the left's curl down into the sand.
local CLAW_CURL_R, CLAW_CURL_L = Vector3.yAxis, -Vector3.yAxis

-- A paw's frame from its length and the way its claws curl.
local function pawFrame(along: Vector3, curl: Vector3): CFrame
	local d = along.Unit
	return CFrame.fromMatrix(Vector3.zero, d, (curl - d * curl:Dot(d)).Unit)
end

-- The right paw turned to lie and curl as the left one does (mirrored),
-- relative to the freed forearm.
local FREE_PAW = pawFrame(mirrorX(boneDir("PawL")), mirrorX(CLAW_CURL_L)) * pawFrame(boneDir("PawR"), CLAW_CURL_R):Inverse() * (FREE_FORE * FREE_UPPER):Inverse()

-- `share` (0..1) of the way from holding the cannon to free, as the left
-- one is: the arm hanging the same, the paw's claws turned from hooking up
-- to curling down (user, 2026-12-05: "his claw ... like the other claw when
-- he releases the cannon"). Added after every other turn of that arm, so
-- they turn the free arm.
function Combo.freeRightArm(add: Add, share: number)
	if share <= 0 then
		return
	end
	add("UpperArmR", CFrame.identity:Lerp(FREE_UPPER, share))
	add("ForearmR", CFrame.identity:Lerp(FREE_FORE, share))
	add("PawR", CFrame.identity:Lerp(FREE_PAW, share))
end

return Combo
