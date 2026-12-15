--!strict
--[[
	Scorpion: the shape, the timings and the pose maths of the scorpions
	(user, 2026-12-01: "a scorpion monster that the player will fight ... has
	a melee attack, and picks up and throws boulders"; then "a smaller
	scorpion and a mother scorpion, only the mother throws boulders").

	Shared so the server (Server Npc/Scorpions: where hits land) and every
	device (Client ScorpionRenderer: what it looks like) agree on the same
	numbers: the stinger lands on the sting point and the boulder leaves the
	claws at the release point, which is where the server checks the hit and
	starts the throw.

	Two kinds (VARIANTS), one body: every shape below is at scale 1 and a
	kind scales all of it evenly. Scorpion.kind(name) gives a kind with its
	numbers worked out (scaled sizes and points, timings sped up by its
	tempo); the model's `Variant` attribute names it.
	  Mother  big; keeps her distance, throws boulders, stings up close
	  Small   her brood: small and quick, runs at you and stings; no boulders

	Positions are in the scorpion's BASE frame: the ground point under its
	root, facing where the root faces (-Z ahead, +X right, +Y up). The root
	sits kind.rootY above it: Scorpion.base(root.CFrame, kind) converts.

	States (the model's `State` attribute; `StateAt` is
	workspace:GetServerTimeNow() when it began):
	  roam   walking or standing: wandering the den, or after a player
	  sting  the melee: the tail rears up, stabs the ground in front, sticks
	         in the sand for a moment (the opening to punish it), pulls out
	  grab   (mother) reaches down and lifts a boulder lying in front of her
	  dig    (mother) no boulder near: plants her legs and shakes her whole
	         body in the sand (DIG.shakeFrom..shakeTo) while boulders push up
	         out of the ground round her (DIG.rises at DIG_SPOTS), then picks
	         up the one in front (user 2026-12-02: "a dig "shake" animation
	         ... where it shakes its body in the sand its on, and boulders
	         surface from the ground"); the others stay in the den
	  throw  (mother) turns to the target, pulls the boulder back over her
	         head, flings it
	  down   knocked out: legs fold, belly to the ground
	  gone   hidden until it comes back
]]

local Scorpion = {}

Scorpion.TAG = "Scorpion" -- on every scorpion model (clients draw it)
Scorpion.BOULDER_TAG = "ScorpionBoulder" -- on boulders lying in a den

-- The den (Server Scorpions): its home in WorldMap.Homes and the circle the
-- brood keeps to. A player within `aggro` of one is a target unless further
-- than `leash` from the den's centre, where a chase gives up too.
local DEN_RADIUS = 34
Scorpion.DEN = { home = "Scorpions", radius = DEN_RADIUS, aggro = 60, leash = DEN_RADIUS + 30 }

-- Shapes at scale 1 ------------------------------------------------------

-- The physics hull (invisible): a box the Humanoid walks around.
Scorpion.HULL = Vector3.new(6, 3, 10)
Scorpion.HIP_HEIGHT = 1.2

-- Fixed hitboxes (root space), for Entities.add. "Head" takes headshots:
-- the face between the claws.
Scorpion.HITBOXES = {
	{ name = "Body", size = Vector3.new(7.4, 3.8, 11.6), offset = CFrame.new(0, -0.2, 0.4) },
	{ name = "Head", size = Vector3.new(4.0, 2.8, 2.4), offset = CFrame.new(0, -0.4, -5.1) },
	{ name = "Body", size = Vector3.new(3.6, 7.6, 8.4), offset = CFrame.new(0, 4.4, 3.0) }, -- the curled tail
	{ name = "Body", size = Vector3.new(3.6, 2.6, 5.2), offset = CFrame.new(3.6, -0.4, -8.4) }, -- the pincers
	{ name = "Body", size = Vector3.new(3.6, 2.6, 5.2), offset = CFrame.new(-3.6, -0.4, -8.4) },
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
}

-- Picking up a boulder: it lies with its centre at GRAB_POINT when the
-- mother stands to take it.
Scorpion.GRAB_POINT = Vector3.new(0, 1.35, -7.4)
Scorpion.GRAB = { turnUntil = 0.35, take = 0.5, done = 1.05 }
Scorpion.DIG = {
	shakeFrom = 0.2, -- the body shakes from here ...
	shakeTo = 1.35, -- ... to here
	rises = { 0.5, 0.8, 1.05 }, -- each boulder breaks out of the sand (DIG_SPOTS in order)
	take = 1.6, -- the claws close on the front one
	done = 2.15,
}
-- Where the dug boulders come up (base frame, scale 1): the first in front,
-- where she picks it up (the grab point), the others to the sides.
Scorpion.DIG_SPOTS = {
	Vector3.new(0, 0, -7.4),
	Vector3.new(7.2, 0, -4.2),
	Vector3.new(-7.2, 0, -4.6),
}

-- The boulder over her head (carried), pulled back (windup), let go (release).
Scorpion.HOLD = Vector3.new(0, 5.4, -5.6)
Scorpion.THROW = {
	turnUntil = 0.5,
	windup = 0.55, -- pulled all the way back
	release = 0.68, -- leaves the claws here: the server starts the boulder's flight
	done = 1.05,
	back = Vector3.new(0, 6.3, -3.2),
	release_at = Vector3.new(0, 4.4, -8.6),
}

Scorpion.TAIL_BASE = Vector3.new(0, 3.15, 5.3)
-- Tail segments from the body out, then the venom bulb and the barb.
Scorpion.TAIL = { 2.5, 2.3, 2.15, 2.0, 1.85, 1.7, 1.4, 1.15 }

Scorpion.SHOULDER = Vector3.new(1.75, 2.55, -4.3) -- right claw; the left mirrors x
Scorpion.ARM = { 2.5, 2.3 } -- upper arm, forearm

-- Right legs front to back; the left mirror x.
Scorpion.HIPS = {
	Vector3.new(2.0, 2.2, -3.4),
	Vector3.new(2.25, 2.2, -2.2),
	Vector3.new(2.25, 2.2, -1.0),
	Vector3.new(2.1, 2.2, 0.2),
}
Scorpion.FEET = { -- set wide, so the knees stand up high (spidery)
	Vector3.new(5.4, 0, -5.8),
	Vector3.new(6.2, 0, -3.0),
	Vector3.new(6.2, 0, -0.2),
	Vector3.new(5.5, 0, 2.9),
}
Scorpion.LEG = { 2.7, 3.2 } -- thigh, shin

-- The kinds -----------------------------------------------------------------

export type Variant = {
	npcType: string, -- its row in Tables.NpcTypes
	scale: number, -- every shape times this
	tempo: number, -- every move this many times as fast
	throws: boolean, -- picks up and throws boulders
	keepAway: boolean, -- keeps its distance (else runs straight in)
	stingDamage: number,
	throwDamage: number?, -- a direct boulder hit
	splashDamage: number?, -- everyone else near where it lands
	splashRadius: number?,
	speed: number, -- studs a second after a player
	wander: number, -- and ambling about
	keep: { near: number, far: number }?, -- the distance it fights from (keepAway)
	respawn: number,
	spikes: boolean, -- thorns down its back (the BackSpikes piece)
	eyeGlow: Color3,
	colors: { [string]: Color3 }, -- shell, plate, limb, belly, tip, bulb, accent (the crest down its back)
}

Scorpion.VARIANTS = {
	Mother = {
		npcType = "MotherScorpion",
		scale = 1.3,
		tempo = 1,
		throws = true,
		keepAway = true,
		stingDamage = 35,
		throwDamage = 35,
		splashDamage = 12,
		splashRadius = 8,
		speed = 9,
		wander = 4,
		keep = { near = 18, far = 36 },
		respawn = 20,
		spikes = true,
		eyeGlow = Color3.fromRGB(255, 40, 24),
		-- Dark umber shell with an ember crest.
		colors = {
			shell = Color3.fromRGB(84, 56, 44),
			plate = Color3.fromRGB(70, 46, 38),
			limb = Color3.fromRGB(98, 66, 52),
			belly = Color3.fromRGB(128, 90, 68),
			tip = Color3.fromRGB(34, 24, 22),
			bulb = Color3.fromRGB(104, 64, 48),
			accent = Color3.fromRGB(220, 88, 34),
		},
	} :: Variant,
	Small = {
		npcType = "Scorpion",
		scale = 0.45,
		tempo = 1.6,
		throws = false,
		keepAway = false,
		stingDamage = 12,
		speed = 15,
		wander = 6,
		respawn = 10,
		spikes = false,
		eyeGlow = Color3.fromRGB(255, 150, 40),
		-- Pale sand with a dark crest.
		colors = {
			shell = Color3.fromRGB(184, 140, 78),
			plate = Color3.fromRGB(160, 118, 62),
			limb = Color3.fromRGB(204, 164, 102),
			belly = Color3.fromRGB(226, 196, 144),
			tip = Color3.fromRGB(70, 46, 28),
			bulb = Color3.fromRGB(206, 152, 82),
			accent = Color3.fromRGB(112, 70, 36),
		},
	} :: Variant,
}

export type Kind = Variant & {
	name: string,
	hull: Vector3,
	hipHeight: number,
	rootY: number,
	barHeight: number,
	hitboxes: { { name: string, size: Vector3, offset: CFrame } },
	boulderRadius: number,
	stingReach: number, -- root to target: close enough for the sting to land
	sting: { turnUntil: number, strike: number, hit: number, pullOut: number, done: number, point: Vector3, radius: number },
	grab: { turnUntil: number, take: number, done: number, point: Vector3 },
	dig: { shakeFrom: number, shakeTo: number, rises: { number }, take: number, done: number },
	throw: { turnUntil: number, windup: number, release: number, done: number, releaseAt: Vector3 },
}

local kinds: { [string]: Kind } = {}

-- A kind with its numbers worked out. Unknown names get the mother.
function Scorpion.kind(name: string?): Kind
	local key = if name and Scorpion.VARIANTS[name] then name else "Mother"
	local cached = kinds[key]
	if cached then
		return cached
	end
	local v = Scorpion.VARIANTS[key]
	local s, pace = v.scale, 1 / v.tempo
	local hitboxes = {}
	for _, box in Scorpion.HITBOXES do
		table.insert(hitboxes, { name = box.name, size = box.size * s, offset = CFrame.new(box.offset.Position * s) })
	end
	local kind = table.clone(v) :: any
	kind.name = key
	kind.hull = Scorpion.HULL * s
	kind.hipHeight = Scorpion.HIP_HEIGHT * s
	kind.rootY = (Scorpion.HIP_HEIGHT + Scorpion.HULL.Y / 2) * s
	kind.barHeight = Scorpion.BAR_HEIGHT * s
	kind.hitboxes = hitboxes
	kind.boulderRadius = Scorpion.BOULDER_RADIUS * s
	kind.stingReach = 10.5 * s
	local st = Scorpion.STING
	kind.sting = {
		turnUntil = st.turnUntil * pace,
		strike = st.strike * pace,
		hit = st.hit * pace,
		pullOut = st.pullOut * pace,
		done = st.done * pace,
		point = st.point * s,
		radius = math.max(st.radius * s, 2.5),
	}
	kind.grab = {
		turnUntil = Scorpion.GRAB.turnUntil * pace,
		take = Scorpion.GRAB.take * pace,
		done = Scorpion.GRAB.done * pace,
		point = Scorpion.GRAB_POINT * s,
	}
	local dg = Scorpion.DIG
	local rises = {}
	for i, at in dg.rises do
		rises[i] = at * pace
	end
	kind.dig = { shakeFrom = dg.shakeFrom * pace, shakeTo = dg.shakeTo * pace, rises = rises, take = dg.take * pace, done = dg.done * pace }
	local th = Scorpion.THROW
	kind.throw = {
		turnUntil = th.turnUntil * pace,
		windup = th.windup * pace,
		release = th.release * pace,
		done = th.done * pace,
		releaseAt = th.release_at * s,
	}
	kinds[key] = kind
	return kind
end

-- Maths -------------------------------------------------------------------

-- The base frame for a root CFrame.
function Scorpion.base(rootCFrame: CFrame, kind: Kind): CFrame
	return rootCFrame * CFrame.new(0, -kind.rootY, 0)
end

-- Where the stinger lands and the boulder leaves the claws, in the world.
function Scorpion.stingPoint(rootCFrame: CFrame, kind: Kind): Vector3
	return Scorpion.base(rootCFrame, kind):PointToWorldSpace(kind.sting.point)
end

function Scorpion.releasePoint(rootCFrame: CFrame, kind: Kind): Vector3
	return Scorpion.base(rootCFrame, kind):PointToWorldSpace(kind.throw.releaseAt)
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
-- back, pi/2 = straight up). Returns every joint, base first (scale 1).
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

-- The back (dorsal) side of tail segment i: it faces the inside of the curl.
function Scorpion.tailDorsal(bend0: number, curl: number, yaw: number, i: number): Vector3
	local back = Vector3.new(math.sin(yaw), 0, math.cos(yaw))
	local angle = bend0 + (i - 1) * curl
	return back * -math.sin(angle) + Vector3.new(0, math.cos(angle), 0)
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

-- Solves the curl that puts the stinger's tip on `target` (scale 1),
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
