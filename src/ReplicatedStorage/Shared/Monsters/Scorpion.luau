--!strict
--[[
	Scorpion: the shape, the timings and the pose maths of the Giant Scorpion
	(user, 2026-12-01: "a scorpion monster that the player will fight ... has
	a melee attack, and picks up and throws boulders").

	Shared so the server (Server Npc/Scorpions: where hits land) and every
	device (Client ScorpionRenderer: what it looks like) agree on the same
	numbers: the stinger lands on STING.point and the boulder leaves the claws
	at THROW.release, which is where the server checks the hit and starts the
	throw.

	Positions here are in the scorpion's BASE frame: the ground point under its
	root, facing where the root faces (-Z ahead, +X right, +Y up). The root
	itself sits ROOT_Y above it: Scorpion.base(root.CFrame) converts.

	States (the model's `State` attribute; `StateAt` is
	workspace:GetServerTimeNow() when it began):
	  roam   walking or standing: wandering the den, or chasing a player
	  sting  the melee: the tail rears up, stabs the ground in front, sticks
	         in the sand for a moment (the opening to punish it), pulls out
	  grab   reaches down and lifts a boulder lying in front of it
	  dig    no boulder near: claws a new one out of the sand
	  throw  turns to the target, pulls the boulder back over its head, flings it
	  down   knocked out: legs fold, belly to the ground
	  gone   hidden until it comes back
]]

local Scorpion = {}

Scorpion.TAG = "Scorpion" -- on every scorpion model (clients draw it)
Scorpion.BOULDER_TAG = "ScorpionBoulder" -- on boulders lying in a den

-- The physics hull (invisible): a box the Humanoid walks around.
Scorpion.HULL = Vector3.new(6, 3, 10)
Scorpion.HIP_HEIGHT = 1.2
Scorpion.ROOT_Y = Scorpion.HIP_HEIGHT + Scorpion.HULL.Y / 2 -- root centre above the ground

-- Fixed hitboxes (root space), for Entities.add. "Head" takes headshots:
-- the face between the claws.
Scorpion.HITBOXES = {
	{ name = "Body", size = Vector3.new(6.6, 3.4, 11), offset = CFrame.new(0, 0, 0.4) },
	{ name = "Head", size = Vector3.new(3.4, 2.2, 2.0), offset = CFrame.new(0, -0.1, -4.9) },
	{ name = "Body", size = Vector3.new(2.6, 6.8, 7.6), offset = CFrame.new(0, 4.3, 3.7) }, -- the curled tail
}
-- An invisible part named "Head" this far over the root: the health bar sits on it.
Scorpion.BAR_HEIGHT = 6.4

Scorpion.BOULDER_RADIUS = 1.8
Scorpion.GRAVITY = 70 -- studs/s², for thrown boulders (snappier than the world's)

-- The melee: the stinger stabs the ground at `point`.
Scorpion.STING = {
	turnUntil = 0.55, -- turns to face its target until then
	strike = 0.8, -- the tail starts coming down
	hit = 0.95, -- the stinger meets the ground: damage here
	pullOut = 1.65, -- stuck in the sand until here
	done = 2.15,
	point = Vector3.new(0, 0.35, -6.8),
	radius = 4.5,
	damage = 30,
}

-- Picking up a boulder: it lies with its centre at GRAB_POINT when the
-- scorpion stands to take it.
Scorpion.GRAB_POINT = Vector3.new(0, 1.35, -7.4)
Scorpion.GRAB = { turnUntil = 0.35, take = 0.5, done = 1.05 }
Scorpion.DIG = { take = 1.15, done = 1.7 }

-- The boulder over its head (carried), pulled back (windup), let go (release).
Scorpion.HOLD = Vector3.new(0, 5.4, -5.6)
Scorpion.THROW = {
	turnUntil = 0.5,
	windup = 0.55, -- pulled all the way back
	release = 0.68, -- leaves the claws here: the server starts the boulder's flight
	done = 1.05,
	back = Vector3.new(0, 6.3, -3.2),
	release_at = Vector3.new(0, 4.4, -8.6),
	damage = 35, -- a direct hit
	splash = 12, -- everyone else near where it lands
	splashRadius = 7,
}

-- The body (base frame) -------------------------------------------------

Scorpion.TAIL_BASE = Vector3.new(0, 2.85, 5.3)
-- Tail segments from the body out, then the venom bulb and the barb.
Scorpion.TAIL = { 2.5, 2.3, 2.15, 2.0, 1.85, 1.7, 1.4, 1.15 }
Scorpion.TAIL_WIDTH = { 1.35, 1.25, 1.15, 1.05, 0.95, 0.88, 1.15, 0.45 }

Scorpion.SHOULDER = Vector3.new(1.45, 2.35, -4.1) -- right claw; the left mirrors x
Scorpion.ARM = { 2.5, 2.3 } -- upper arm, forearm
Scorpion.HAND = 1.7 -- the pincer, wrist to finger tips

-- Right legs front to back; the left mirror x.
Scorpion.HIPS = {
	Vector3.new(1.7, 2.05, -3.3),
	Vector3.new(1.9, 2.05, -2.2),
	Vector3.new(1.9, 2.05, -1.1),
	Vector3.new(1.75, 2.05, 0.0),
}
Scorpion.FEET = {
	Vector3.new(4.6, 0, -5.5),
	Vector3.new(5.4, 0, -3.0),
	Vector3.new(5.4, 0, -0.4),
	Vector3.new(4.7, 0, 2.5),
}
Scorpion.LEG = { 2.7, 3.2 } -- thigh, shin

-- Maths -------------------------------------------------------------------

-- The base frame for a root CFrame.
function Scorpion.base(rootCFrame: CFrame): CFrame
	return rootCFrame * CFrame.new(0, -Scorpion.ROOT_Y, 0)
end

-- Where the stinger lands and the boulder leaves the claws, in the world.
function Scorpion.stingPoint(rootCFrame: CFrame): Vector3
	return Scorpion.base(rootCFrame):PointToWorldSpace(Scorpion.STING.point)
end

function Scorpion.releasePoint(rootCFrame: CFrame): Vector3
	return Scorpion.base(rootCFrame):PointToWorldSpace(Scorpion.THROW.release_at)
end

-- The launch velocity that carries a boulder from `from` to `to` in `seconds`.
function Scorpion.launch(from: Vector3, to: Vector3, seconds: number): Vector3
	return (to - from) / seconds + Vector3.new(0, 0.5 * Scorpion.GRAVITY * seconds, 0)
end

function Scorpion.flightAt(origin: Vector3, velocity: Vector3, t: number): Vector3
	return origin + velocity * t + Vector3.new(0, -0.5 * Scorpion.GRAVITY * t * t, 0)
end

-- Two-bone IK: the joint between `a` and the end, `l1` and `l2` long, bending
-- toward `pole` (a direction). Returns the joint and the reached end.
function Scorpion.ik2(a: Vector3, target: Vector3, l1: number, l2: number, pole: Vector3): (Vector3, Vector3)
	local offset = target - a
	local distance = math.clamp(offset.Magnitude, math.abs(l1 - l2) + 1e-3, l1 + l2 - 1e-3)
	local dir = if offset.Magnitude > 1e-4 then offset.Unit else Vector3.new(0, -1, 0)
	local along = (l1 * l1 - l2 * l2 + distance * distance) / (2 * distance)
	local out = math.sqrt(math.max(0, l1 * l1 - along * along))
	local side = pole - dir * pole:Dot(dir)
	if side.Magnitude < 1e-4 then
		side = Vector3.new(0, 1, 0) - dir * dir.Y
		if side.Magnitude < 1e-4 then
			side = Vector3.new(1, 0, 0)
		end
	end
	return a + dir * along + side.Unit * out, a + dir * distance
end

-- The tail is one smooth curl: segment i heads at angle (bend0 + i x curl)
-- in a vertical plane turned `yaw` about the tail base (angle 0 = straight
-- back, pi/2 = straight up). Returns every joint, base first (base frame).
function Scorpion.tailPoints(bend0: number, curl: number, yaw: number): { Vector3 }
	local back = Vector3.new(math.sin(yaw), 0, math.cos(yaw))
	local points = { Scorpion.TAIL_BASE }
	local h, v = 0, 0
	for i, length in Scorpion.TAIL do
		local angle = bend0 + (i - 1) * curl
		h += math.cos(angle) * length
		v += math.sin(angle) * length
		table.insert(points, Scorpion.TAIL_BASE + back * h + Vector3.new(0, v, 0))
	end
	return points
end

local function tailTip(bend0: number, curl: number): (number, number)
	local h, v = 0, 0
	for i, length in Scorpion.TAIL do
		local angle = bend0 + (i - 1) * curl
		h += math.cos(angle) * length
		v += math.sin(angle) * length
	end
	return h, v
end

-- Solves the curl that puts the stinger's tip on `target` (base frame),
-- starting from the last answer so the tail moves smoothly. Returns
-- bend0, curl, yaw. An unreachable target gets as close as it can.
function Scorpion.solveTail(target: Vector3, bend0: number, curl: number): (number, number, number)
	local offset = target - Scorpion.TAIL_BASE
	-- The plane turns a little toward a target off to the side (never more
	-- than 40 degrees, and never flips round for one behind the base); the
	-- tail reaches over the back by curling past straight up.
	local across = if offset.Z <= 0 then -offset.X else offset.X
	local yaw = math.clamp(math.atan2(across, math.abs(offset.Z) + 1e-3), -0.7, 0.7)
	local back = Vector3.new(math.sin(yaw), 0, math.cos(yaw))
	local wantH, wantV = offset:Dot(back), offset.Y
	for _ = 1, 8 do
		local h, v = tailTip(bend0, curl)
		local eh, ev = wantH - h, wantV - v
		if eh * eh + ev * ev < 1e-4 then
			break
		end
		local step = 1e-3
		local h1, v1 = tailTip(bend0 + step, curl)
		local h2, v2 = tailTip(bend0, curl + step)
		local a, b = (h1 - h) / step, (h2 - h) / step
		local c, d = (v1 - v) / step, (v2 - v) / step
		local det = a * d - b * c
		if math.abs(det) < 1e-6 then
			break
		end
		local d0 = (d * eh - b * ev) / det
		local d1 = (-c * eh + a * ev) / det
		local scale = math.min(1, 0.6 / math.max(math.abs(d0), math.abs(d1) * 4, 1e-6))
		bend0 = math.clamp(bend0 + d0 * scale, -0.6, 3.0)
		curl = math.clamp(curl + d1 * scale, -0.1, 0.62)
	end
	return bend0, curl, yaw
end

return Scorpion
