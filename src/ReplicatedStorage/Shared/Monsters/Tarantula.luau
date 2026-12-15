--!strict
--[[
	Tarantula: the shape, the timings and the pose maths of the Desert
	Tarantula (user, 2026-12-03: "a desert tarantula monster that the player
	can fight ... look like an actual tarantula ... a special attack where it
	will hide in a burrow in the ground and then pounce out at the player
	doing damage and clinging on to them").

	Shared so the server (Server Npc/Tarantulas: where hits land) and every
	device (Client TarantulaRenderer: what it looks like) agree on the same
	numbers: the leap's arc, where it grabs a player and how it hangs on them.

	Every shape below is at scale 1, made with tools/monsters/tarantula.py
	(the same skeleton), and a kind scales all of it evenly
	(Tarantula.kind(name)); the model's `Variant` attribute names it.

	Positions are in the BASE frame: the ground point under its root, facing
	where the root faces (-Z ahead, +X right, +Y up); the root sits kind.rootY
	above it (Tarantula.base).

	States (the model's `State` attribute; `StateAt` is
	workspace:GetServerTimeNow() when it began):
	  lurk     in a burrow (`Burrow` = the hole's centre on the ground,
	           `Facing` = which way it looks out), sticking out a little: the
	           top of its head with the eyes glinting at the rim, its front
	           legs and pedipalps out over it (user, 2026-12-03: "make them
	           stick out slightly from their little holes as the default")
	  burst    THE SPECIAL: out of the burrow at a player. BURST.tell seconds
	           of warning (it rises in the hole, sand trembles off the rim, the
	           front legs lift), then a leap (`LeapFrom`, `LeapTo`, `LeapAt`,
	           `LeapFor`: the arc, the same on every device). Its jaws meeting a
	           player in flight: it clings on
	  cling    wrapped round a player (`ClingOn` = their UserId, `ClingBack` =
	           on their back, else their chest): fangs in every CLING.tick,
	           their speed down to CLING.slow (the character's `SpeedScale`),
	           until CLING.hold runs out (it springs off: `hop`), or they dash
	           or roll, or enough damage knocks it off (flung: `flip`)
	  hop      springs off backwards and lands on its feet (a leap)
	  flip     flung off: tumbles through the air (a leap), lands on its back
	           and struggles until FLIP.done, then rights itself: the opening
	  roam     in the open: scuttling in bursts, stopping, scuttling (stop and
	           go, like the real thing)
	  bite     rears up in the threat pose (front legs up, fangs out), then
	           strikes down and forward
	  pounce   in the open: crouches (a red circle where it lands), leaps;
	           can cling too
	  dive     back into a burrow, head first
	  tunnel   underground to another hole (`Burrow` = where it will come up,
	           `TunnelEnd` = when): sand trickles into that hole just before
	  emerge   climbs out of a burrow to fight in the open
	  down     knocked out: on its back, legs curled in
	  gone     hidden until it comes back (in a burrow)
]]

local Tarantula = {}

Tarantula.TAG = "Tarantula" -- on every tarantula model (clients draw it)
Tarantula.BURROW_TAG = "TarantulaBurrow" -- on each burrow marker (a Part at the hole's centre)

-- The nest (Server Tarantulas): its home in WorldMap.Homes and the circle
-- round its burrows. A player within `aggro` of one is a target unless
-- further than `leash` from the nest's centre, where a chase gives up too.
local NEST_RADIUS = 26
Tarantula.NEST = { home = "Tarantulas", radius = NEST_RADIUS, aggro = 48, leash = NEST_RADIUS + 26 }

-- Shapes at scale 1 ------------------------------------------------------

-- The physics hull (invisible): a box the Humanoid walks around.
Tarantula.HULL = Vector3.new(4.4, 2.0, 6.0)
Tarantula.HIP_HEIGHT = 0.4

-- Fixed hitboxes (root space), for Entities.add. "Head" takes headshots:
-- the jaws and the eyes.
Tarantula.HITBOXES = {
	{ name = "Body", size = Vector3.new(2.5, 1.8, 5.6), offset = CFrame.new(0, 0.05, 0.1) },
	{ name = "Head", size = Vector3.new(1.6, 1.3, 1.4), offset = CFrame.new(0, -0.15, -2.6) },
	{ name = "Body", size = Vector3.new(7.6, 1.3, 7.8), offset = CFrame.new(0, -0.65, -0.8) }, -- the legs
}
-- An invisible part named "Head" this far over the root: the health bar sits on it.
Tarantula.BAR_HEIGHT = 3.0

-- The skeleton (tools/monsters/tarantula.py uses the same numbers).
Tarantula.HIPS = { -- right legs I..IV (front to back); the left mirror x
	Vector3.new(0.62, 1.0, -2.05),
	Vector3.new(0.8, 1.0, -1.62),
	Vector3.new(0.82, 1.0, -1.18),
	Vector3.new(0.66, 1.0, -0.78),
}
-- Leg lengths after a measured adult female Aphonopelma chalcodes (Hamilton
-- et al. 2016, ZooKeys 560): leg IV the longest, then I, II, III.
Tarantula.LEGS = { -- femur (with trochanter), patella + tibia, metatarsus + tarsus
	{ 1.95, 1.8, 1.75 },
	{ 1.85, 1.7, 1.75 },
	{ 1.75, 1.55, 1.85 },
	{ 2.1, 2.0, 2.3 },
}
Tarantula.FEET = { -- where each right foot rests; legs I and II reach forward, III and IV back
	Vector3.new(2.75, 0, -4.9),
	Vector3.new(3.9, 0, -2.55),
	Vector3.new(4.0, 0, 0.35),
	Vector3.new(3.0, 0, 3.05),
}
Tarantula.PALP_HIP = Vector3.new(0.34, 0.95, -2.45)
Tarantula.PALP = { 0.85, 0.8, 0.75 }
Tarantula.PALP_FOOT = Vector3.new(0.95, 0, -3.8)
Tarantula.PALP_THICK = 0.78 -- the pedipalps are the leg parts made this much thinner
Tarantula.ANKLE = math.rad(65) -- the foot part comes down at this angle from level (the knees peak above the carapace)
Tarantula.PALP_ANKLE = math.rad(35)
Tarantula.PEDICEL = Vector3.new(0, 1.15, -0.42) -- the abdomen pivots at the waist
Tarantula.FANG_BASE = Vector3.new(0.25, 0.86, -2.88) -- the right fang's pivot; the left mirrors x
Tarantula.BODY_PIVOT = Vector3.new(0, 1.0, -1.4) -- the body rears and ducks about this
Tarantula.JAWS = Vector3.new(0, 1.0, -3.1) -- the front of the jaws (what grabs)

-- Moves --------------------------------------------------------------------

-- The bite: rears up in the threat pose, strikes at `point`.
Tarantula.BITE = {
	turnUntil = 0.35,
	rear = 0.45, -- reared all the way
	strike = 0.58, -- comes down
	hit = 0.64, -- the fangs land: damage here
	done = 1.15,
	point = Vector3.new(0, 0.6, -4.3),
	radius = 2.4,
	reach = 6.2, -- root to target (scale 1): close enough to bite
}

-- The leap out of a burrow (and the pounce, its flight too). Distances in
-- studs are absolute; "scale 1" ones grow with the kind.
Tarantula.BURST = {
	tell = 0.6, -- rising in the hole, the sand trembling: the warning
	speed = 38, -- studs a second across the ground
	minFlight = 0.34,
	maxFlight = 0.7,
	height = 2.0, -- arc peak (scale 1), plus heightPer a stud of distance
	heightPer = 0.06,
	past = 2.5, -- studs: aims this far past where the player will be (they are in its path)
	lead = 0.8, -- share of the player's travel it leads them by
	range = 24, -- studs from the hole: a player this close sets it off
	catch = 2.1, -- scale 1: its jaws this close to a player's root grab them
	from = 0.9, -- scale 1: the leap starts this deep in the hole
	done = 0.55, -- seconds on the ground after landing before it moves on
}
Tarantula.POUNCE = {
	crouch = 0.55, -- crouched (the red circle shows) until the leap
	min = 9, -- studs: in the open it pounces from this far ...
	max = 24, -- ... to this far
	gap = { 5, 8 },
}

-- Clinging: where it hangs on a player and how. `origin` is in the player's
-- root frame (z flips for their back); the base frame there looks up the
-- player, its back away from them. `feet` are where its feet hook round the
-- player, in that base frame, in studs (the player's size, not the
-- tarantula's): legs I over the shoulders, II and III round the upper arms,
-- IV round the waist.
Tarantula.CLING = {
	tick = 0.55, -- a bite this often
	hold = 3.0, -- seconds at most
	slow = 0.35, -- the share of their speed they keep
	breakShare = 0.12, -- this share of its health knocked off it while it clings: it is flung off
	origin = Vector3.new(0, -0.9, 0.5),
	lift = -0.7, -- body pose (scale 1)
	pitch = -0.25,
	abdPitch = -0.5,
	feet = { -- (tools/monsters/tarantula.py CLING_FEET)
		Vector3.new(0.8, -0.8, -2.1),
		Vector3.new(1.9, -1.2, -1.3),
		Vector3.new(1.15, -1.1, -0.5),
		Vector3.new(1.05, -0.95, 0.15),
	},
	palp = Vector3.new(0.35, 0.25, -2.1),
}
Tarantula.HOP = { flight = 0.5, back = 6.5, height = 2.2, done = 0.3 } -- lets go: springs off backwards
Tarantula.FLIP = { flight = 0.45, back = 5, height = 2.8, done = 1.6 } -- flung off: on its back until done (after landing)
Tarantula.LURK = {
	depth = 1.8, -- scale 1: its base frame this far under the hole ... (was 2.4: only leg tips showed)
	back = 0.25, -- ... this far back ...
	pitch = 0.65, -- ... nose up this much (radians): the eyes at the rim, the head peeking out
	min = 1.0, -- seconds in a hole before it can burst out (or tunnel on)
	max = 7, -- with a player about but out of reach this long, it climbs out
}
Tarantula.DIVE = { done = 0.8 }
Tarantula.EMERGE = { done = 0.9, out = 2.6 } -- out (scale 1): it stands this far in front of the hole once out
Tarantula.TUNNEL = { speed = 24, min = 1.0, max = 2.6, tell = 0.7 } -- tell: sand trickles in this long before it comes up
Tarantula.OPEN = { max = 14, hurt = 0.3 } -- back to a burrow after this long in the open, or after losing this share of its health
Tarantula.DOWN_FOR = 2.5

-- The kinds -----------------------------------------------------------------

export type Variant = {
	npcType: string, -- its row in Tables.NpcTypes
	scale: number, -- every shape times this
	tempo: number, -- every move this many times as fast
	biteDamage: number,
	burstDamage: number, -- landing on a player (burst or pounce)
	clingDamage: number, -- each CLING.tick while it hangs on
	speed: number, -- studs a second, scuttling
	wander: number,
	respawn: number,
	eyeGlow: Color3, -- in the dark of the burrow
	eyeIdle: Color3, -- in the open: glossy black
}

Tarantula.VARIANTS = {
	Desert = {
		npcType = "DesertTarantula",
		scale = 0.75,
		tempo = 1,
		biteDamage = 14,
		burstDamage = 16,
		clingDamage = 6,
		speed = 19,
		wander = 5,
		respawn = 20,
		eyeGlow = Color3.fromRGB(255, 132, 44),
		eyeIdle = Color3.fromRGB(26, 20, 20),
	} :: Variant,
}

export type Leap = { tell: number, speed: number, minFlight: number, maxFlight: number, height: number, heightPer: number, past: number, lead: number, range: number, catch: number, from: number, done: number }

export type Kind = Variant & {
	name: string,
	hull: Vector3,
	hipHeight: number,
	rootY: number,
	barHeight: number,
	hitboxes: { { name: string, size: Vector3, offset: CFrame } },
	bite: { turnUntil: number, rear: number, strike: number, hit: number, done: number, point: Vector3, radius: number, reach: number },
	burst: Leap,
	pounce: { crouch: number, min: number, max: number, gap: { number } },
	cling: { tick: number, hold: number, slow: number, breakShare: number },
	hop: { flight: number, back: number, height: number, done: number },
	flip: { flight: number, back: number, height: number, done: number },
	dive: number,
	emerge: number,
}

local kinds: { [string]: Kind } = {}

-- A kind with its numbers worked out. Unknown names get the Desert one.
function Tarantula.kind(name: string?): Kind
	local key = if name and Tarantula.VARIANTS[name] then name else "Desert"
	local cached = kinds[key]
	if cached then
		return cached
	end
	local v = Tarantula.VARIANTS[key]
	local s, pace = v.scale, 1 / v.tempo
	local hitboxes = {}
	for _, box in Tarantula.HITBOXES do
		table.insert(hitboxes, { name = box.name, size = box.size * s, offset = CFrame.new(box.offset.Position * s) })
	end
	local kind = table.clone(v) :: any
	kind.name = key
	kind.hull = Tarantula.HULL * s
	kind.hipHeight = Tarantula.HIP_HEIGHT * s
	kind.rootY = (Tarantula.HIP_HEIGHT + Tarantula.HULL.Y / 2) * s
	kind.barHeight = Tarantula.BAR_HEIGHT * s
	kind.hitboxes = hitboxes
	local b = Tarantula.BITE
	kind.bite = {
		turnUntil = b.turnUntil * pace,
		rear = b.rear * pace,
		strike = b.strike * pace,
		hit = b.hit * pace,
		done = b.done * pace,
		point = b.point * s,
		radius = math.max(b.radius * s, 2),
		reach = b.reach * s,
	}
	local u = Tarantula.BURST
	kind.burst = {
		tell = u.tell * pace,
		speed = u.speed,
		minFlight = u.minFlight,
		maxFlight = u.maxFlight,
		height = u.height * s,
		heightPer = u.heightPer,
		past = u.past,
		lead = u.lead,
		range = u.range,
		catch = u.catch * s,
		from = u.from * s,
		done = u.done * pace,
	}
	local p = Tarantula.POUNCE
	kind.pounce = { crouch = p.crouch * pace, min = p.min, max = p.max, gap = p.gap }
	local c = Tarantula.CLING
	kind.cling = { tick = c.tick * pace, hold = c.hold, slow = c.slow, breakShare = c.breakShare }
	kind.hop = table.clone(Tarantula.HOP)
	kind.flip = table.clone(Tarantula.FLIP)
	kind.dive = Tarantula.DIVE.done * pace
	kind.emerge = Tarantula.EMERGE.done * pace
	kinds[key] = kind
	return kind
end

-- Maths -------------------------------------------------------------------

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function flatUnit(v: Vector3, fallback: Vector3): Vector3
	local f = flat(v)
	return if f.Magnitude > 1e-4 then f.Unit else fallback
end

-- The base frame for a root CFrame.
function Tarantula.base(rootCFrame: CFrame, kind: Kind): CFrame
	return rootCFrame * CFrame.new(0, -kind.rootY, 0)
end

-- The root CFrame for a base frame.
function Tarantula.rootOf(base: CFrame, kind: Kind): CFrame
	return base * CFrame.new(0, kind.rootY, 0)
end

-- A hole's frame: its centre on the ground, looking out along `facing`.
function Tarantula.holeFrame(hole: Vector3, facing: Vector3): CFrame
	return CFrame.lookAt(hole, hole + flatUnit(facing, Vector3.new(0, 0, -1)))
end

-- Lurking: the base frame down in the hole, nose up, eyes under the rim.
function Tarantula.lurkBase(hole: Vector3, facing: Vector3, kind: Kind): CFrame
	local L = Tarantula.LURK
	local s = kind.scale
	return Tarantula.holeFrame(hole, facing) * CFrame.new(0, -L.depth * s, L.back * s) * CFrame.Angles(L.pitch, 0, 0)
end

-- Climbed out: standing on the ground in front of the hole, facing out.
function Tarantula.emergeBase(hole: Vector3, facing: Vector3, kind: Kind): CFrame
	return Tarantula.holeFrame(hole, facing) * CFrame.new(0, 0, -Tarantula.EMERGE.out * kind.scale)
end

-- The front of its jaws in the world, for a base frame.
function Tarantula.jawsPoint(base: CFrame, kind: Kind): Vector3
	return base:PointToWorldSpace(Tarantula.JAWS * kind.scale)
end

function Tarantula.bitePoint(rootCFrame: CFrame, kind: Kind): Vector3
	return Tarantula.base(rootCFrame, kind):PointToWorldSpace(kind.bite.point)
end

-- A leap's flight time and arc height for a distance.
function Tarantula.leapTime(from: Vector3, to: Vector3, kind: Kind): number
	local L = kind.burst
	return math.clamp(flat(to - from).Magnitude / L.speed, L.minFlight, L.maxFlight)
end

function Tarantula.leapHeight(from: Vector3, to: Vector3, kind: Kind): number
	return kind.burst.height + flat(to - from).Magnitude * kind.burst.heightPer
end

-- The base frame `u` (0..1) of the way along a leap from `from` to `to`
-- (ground points), `height` over the straight line at the middle. It faces
-- the way it flies (`facing` for one flying backwards) and its nose follows
-- the arc a little.
function Tarantula.leapBase(from: Vector3, to: Vector3, height: number, u: number, facing: Vector3?): CFrame
	u = math.clamp(u, 0, 1)
	local position = from:Lerp(to, u) + Vector3.new(0, 4 * height * u * (1 - u), 0)
	local travel = to - from
	local ahead = flatUnit(facing or travel, Vector3.new(0, 0, -1))
	local climb = travel.Y + 4 * height * (1 - 2 * u)
	local across = math.max(flat(travel).Magnitude, 1e-3)
	local slope = math.atan2(climb, across)
	if facing then
		slope = -slope * 0.5 -- flying backwards: the nose dips as it rises
	end
	return CFrame.lookAt(position, position + ahead) * CFrame.Angles(math.clamp(slope * 0.6, -0.8, 0.8), 0, 0)
end

-- Clinging: the base frame on a player (their root's CFrame), on their back
-- or their chest. It looks up the player; its back faces away from them.
function Tarantula.clingBase(playerRoot: CFrame, back: boolean): CFrame
	local o = Tarantula.CLING.origin
	local z = if back then o.Z else -o.Z
	local origin = playerRoot:PointToWorldSpace(Vector3.new(o.X, o.Y, z))
	local out = playerRoot:VectorToWorldSpace(Vector3.new(0, 0, if back then 1 else -1))
	return CFrame.lookAt(origin, origin + playerRoot.UpVector, out)
end

-- Two-bone IK: the joint between `a` and the end, `l1` and `l2` long, bending
-- toward `pole` (a direction). Returns the joint and the reached end.
function Tarantula.ik2(a: Vector3, target: Vector3, l1: number, l2: number, pole: Vector3): (Vector3, Vector3)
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

-- One leg (or pedipalp): femur and tibia by two-bone IK to the ankle, the
-- foot part coming down to the foot at `ankle` from level, the knee bending
-- up (`up`: the body's up) and a little out. Returns the knee, the ankle, the
-- foot it reaches and the leg's outward direction. Lengths already scaled.
function Tarantula.legPoints(hip: Vector3, foot: Vector3, l1: number, l2: number, l3: number, up: Vector3, ankle: number): (Vector3, Vector3, Vector3, Vector3)
	local inward = hip - foot
	inward -= up * inward:Dot(up)
	inward = if inward.Magnitude > 1e-4 then inward.Unit else -up:Cross(Vector3.new(1, 0, 0))
	local want = foot + up * (l3 * math.sin(ankle)) + inward * (l3 * math.cos(ankle))
	local out = -inward
	local knee, reached = Tarantula.ik2(hip, want, l1, l2, up + out * 0.35)
	return knee, reached, reached + (foot - want), out
end

return Tarantula
