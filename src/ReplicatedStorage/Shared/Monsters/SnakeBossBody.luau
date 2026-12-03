--!strict
--[[
	SnakeBossBody: where Old Rattlebarrel's body lies, worked out alike by
	devices (Client SnakeBossRenderer.Look draws the body there) and the
	server (Server Npc/SnakeBoss puts the hitboxes there), so the boxes sit
	on the body it draws: stretched out, coiled and everything between.

	  trail  the path its front took (SnakeBoss.followTrail), laid alike on
	         both sides
	  S      the trail set out to the side as it slithers (weaveAt), nothing
	         at the root, so the neck rises where the server has it
	  coil   the S curled round the root as far as the body is wound (curl):
	         a flat spiral from its inner ring out; half wound, a looser one
	  held   how wound the coil is, how much body stands in the neck and how
	         the tail holds the gun, eased toward each state's shape
	         (shapeFor) at the same rates on both sides (ease)
	  neck   stood up from the ground to the head with no sharp bends,
	         bowing out to its right when it has length to spare (layNeck)

	The server can't know where a device's S is (each starts counting the
	distance slithered when it first draws the boss), so its boxes take in
	the body at four points of the S (boxes). Boxed as if it lay straight, a
	half-wound coil was 55 studs from its boxes.

	Numbers are at scale 1 (the Blender body, Tables.SnakeBossMesh) unless
	they say otherwise.
]]

local SnakeBoss = require(script.Parent.SnakeBoss)
local Trail = require(script.Parent.SnakeBossTrail)
local SnakeBossMesh = require(script.Parent.Parent.Tables.SnakeBossMesh)

local Body = {}

local S = SnakeBoss.SCALE
local N = SnakeBoss.SEGMENTS
local CHORD = SnakeBoss.CHORD
local SW = SnakeBoss.SWEEP
local G = SnakeBoss.GATLING
local RADIUS: { number } = (SnakeBossMesh :: any).radius
local UP = Vector3.new(0, 1, 0)
local TAU = 2 * math.pi

local WIDEST = 0
for _, r in RADIUS do
	WIDEST = math.max(WIDEST, r)
end

local function wrapAngle(a: number): number
	return (a + math.pi) % TAU - math.pi
end

local function approach(c: number, w: number, r: number, dt: number): number
	return c + (w - c) * (1 - math.exp(-r * dt))
end

local function smoothstep(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

Body.BELLY = 0.8 -- the spine sits this many radii above the ground
Body.NECK_RISE = 0.36 -- the neck leaves the ground along the body's line tipped up this much a stud (20 degrees; snakeboss.py NECK_RISE)
Body.NECK_RATE = 4 -- how fast body slides out of the coil into the neck and back
Body.COIL_R0 = 2.0 -- the coil starts on this inner ring round the root, where the neck leaves the ground (snakeboss.py COIL_R0)
Body.COIL_TURN = math.rad(148) -- the coil's spiral turned about the vertical (snakeboss.py COIL_TURN): the neck leaves the inner ring heading back and right and rises in one curve over to the head; the firing tail leaves the coil behind the root, the resting one behind it on the right
Body.COIL_FOLLOW = 3 -- radians/s: the coil turns under it after its heading this fast at most
Body.WIND_SPEED = 540 -- studs/s at most the far end of the body swings round as the coil winds up or lets out (ease)
Body.WIND_REACH = 150 -- studs the far end swings for a whole coil's winding, coiled ...
Body.WIND_REACH_OUT = 450 -- ... and this much more stretched out (curl turns the whole straight body round the root: measured 590 at a stretched start, 150 near coiled)
Body.AIM_COILED = 0.9 -- how far wound the coil is before the gatling's tail swings the gun round to aim (sooner, the gun swung out from a tail still whirling round and passed through the head; user, 2026-12-02: "the gun when it is preparing to shoot kinda clips into the body")
Body.SWEEP_COILED = 0.6 -- ... before the sweep's tail lays out low
Body.SWEEP_TAIL = 15 -- studs of tail unwound from the coil and laid out low in the sweep (was 6.5; user, 2026-12-02: "the tail swing can be bigger"): it leaves the coil about 12 studs out
Body.SWEEP_TIP = 28 -- studs at game size from the root to the gun's back as the tail sweeps round (was 16.5): the muzzle passes about 35.6 out (SWEEP.reach)
Body.SWEEP_TRAIL = 0.72 -- radians: where the tail leaves the coil, before the tip in the coil's unwinding direction (the tail reaches the tip unstretched and clear of the coil)
Body.SWEEP_DRAW = 4.5 -- radians/s at most the coil turns as the wind-up draws the tail to the arc's start (the swing peaks near 6)
Body.HOLD_CATCH = 0.25 -- seconds into the sweep's swing, or after the gatling's raise, that the gun's hold is exact (holdGun)

-- How the tail holds the gun (snakeboss.py lay_spine's tail): `length`
-- studs rise from where the tail leaves the ground as one curve, setting
-- off on along the body tipped up by `outRise` (a stud), to the gun's back;
-- `bend` is the start handle's share against the end's (lower: it turns
-- sooner and rounder near the gun). An upright hold stands the gun straight
-- up, `rise` above where the tail left the ground and `ahead` on along it.
-- The gatling's hold is SnakeBoss.gunBase, the sweep's its tip.
export type Tail = { length: number, outRise: number?, ahead: number?, rise: number?, bend: number }
Body.TAILS = {
	rest = { length = 5, outRise = 0.25, ahead = 2.6, rise = 3.4, bend = 1 }, -- the preview's rest pose: like a raised rattle
	brandish = { length = 6.5, outRise = 0.6, ahead = 2.6, rise = 4.9, bend = 1 }, -- higher, in the taunt
	aim = { length = SnakeBoss.RAISE, outRise = 0.47, bend = 0.6 }, -- over its back, aimed (the preview's firing pose): it rises behind the root at 25 degrees and arcs over
	sweep = { length = Body.SWEEP_TAIL, outRise = 0.2, bend = 1 }, -- low, out to the tip
} :: { [string]: Tail }

-- The coil -------------------------------------------------------------------------

-- A flat spiral round the root from its inner ring (COIL_R0) out, turned
-- COIL_TURN about the vertical (snakeboss.py coil_ground). It starts on the
-- inner ring at COIL_FOOT, where the neck leaves the ground, so the body
-- runs on round that ring into the neck (it used to start at the root in
-- its middle and met the spiral at a right angle). Point i is i * CHORD
-- along it from there (the coil's own frame), so a distance along the body
-- finds its place.
Body.COIL_FOOT = CFrame.Angles(0, Body.COIL_TURN, 0):VectorToWorldSpace(Vector3.new(0, 0, Body.COIL_R0))

local function coilPoints(count: number): { Vector3 }
	local pitch = 2.6 * WIDEST + 0.12
	local turn = CFrame.Angles(0, Body.COIL_TURN, 0)
	local path = { Body.COIL_FOOT }
	local theta, walked, target = 0, 0, CHORD
	while #path < count + 2 do
		local r = Body.COIL_R0 + pitch * theta / TAU
		local dtheta = 0.02
		walked += math.sqrt(r * r + (pitch / TAU) ^ 2) * dtheta
		theta += dtheta
		if walked >= target then
			r = Body.COIL_R0 + pitch * theta / TAU
			table.insert(path, turn:VectorToWorldSpace(Vector3.new(r * math.sin(theta), 0, r * math.cos(theta))))
			target += CHORD
		end
	end
	local points: { Vector3 } = {}
	local seg, before = 1, 0 -- path[seg] is `before` studs from the inner end
	for i = 1, count do
		local d = i * CHORD
		while seg < #path - 1 and before + (path[seg + 1] - path[seg]).Magnitude < d do
			before += (path[seg + 1] - path[seg]).Magnitude
			seg += 1
		end
		local a, b = path[seg], path[seg + 1]
		local step = (b - a).Magnitude
		points[i] = a:Lerp(b, if step > 1e-6 then math.clamp((d - before) / step, 0, 1) else 0)
	end
	return points
end
local COIL_POINTS = coilPoints(N + 4)

-- The coil's point `d` studs along it from its inner end, in its own frame.
function Body.coilAt(d: number): Vector3
	local q = d / CHORD
	local i0 = math.floor(q)
	local a = if i0 <= 0 then Body.COIL_FOOT else COIL_POINTS[math.min(i0, #COIL_POINTS)]
	local b = COIL_POINTS[math.clamp(i0 + 1, 1, #COIL_POINTS)]
	return a:Lerp(b, math.clamp(q - i0, 0, 1))
end

-- The ground path the body lies on is laid PATH_STEP studs a point from
-- the root, far enough for the whole body.
Body.PATH_STEP = 0.5
Body.PATH_COUNT = math.ceil((N + 4) * CHORD / Body.PATH_STEP)
local PATH_STEP, PATH_COUNT = Body.PATH_STEP, Body.PATH_COUNT

-- The coil's heading over each of those steps, in its own frame (0 is +Z,
-- a quarter turn +X, as SnakeBoss.dirOf; turning the coil by a yaw adds it).
local COIL_HEAD: { number } = {}
do
	local last = 0
	for n = 1, PATH_COUNT do
		local a, b = Body.coilAt((n - 1) * PATH_STEP), Body.coilAt(n * PATH_STEP)
		local dx, dz = b.X - a.X, b.Z - a.Z
		last = if dx * dx + dz * dz > 1e-10 then math.atan2(dx, dz) else last
		COIL_HEAD[n] = last
	end
end

-- The ground ------------------------------------------------------------------------

-- The S it slithers in: out to either side of its trail, the length of one
-- S, and how far back from the root it grows to full.
Body.WEAVE = { out = 1.17, length = 13, grow = 6 }

-- How far out to the side the body lies `d` studs (game size) back along
-- its trail, the S's phase at the root `phase` radians (it grows with the
-- distance slithered: travel): the S stays where it was laid and the body
-- slides along it. Nothing at the root, full WEAVE.grow back.
function Body.weaveAt(d: number, phase: number): number
	local w = Body.WEAVE
	local x = math.clamp(d / (w.grow * S), 0, 1)
	return w.out * S * x * x * (3 - 2 * x) * math.sin(phase - TAU * d / (w.length * S))
end

-- The ground the body lies on before it curls: the trail set out to the
-- side in its S, then measured again along the S, a point every PATH_STEP
-- studs, so the body keeps its length on it. `ahead`: the body's heading.
function Body.weave(trail: { Vector3 }, phase: number, ahead: Vector3): { Vector3 }
	local step = PATH_STEP * S
	local straight = Trail.sample(trail, step, PATH_COUNT)
	local woven = table.create(#straight)
	for i, p in straight do
		local back = Trail.flatUnit(straight[math.min(i + 1, #straight)] - straight[math.max(i - 1, 1)], -ahead)
		woven[i] = p + Vector3.new(-back.Z, 0, back.X) * Body.weaveAt((i - 1) * step, phase)
	end
	return Trail.sample(woven, step, PATH_COUNT)
end

-- `walk` (a point every PATH_STEP studs from the root) curled into the coil
-- round `centre`, turned `coilYaw`, by `coil` (0 to 1); coiled, it starts on
-- the coil's inner ring. The curl blends how sharply the path turns at each
-- step, not where its points are, so every step keeps its length: the body
-- winds up and unwinds without pinching or folding through itself
-- (blending the points did both: joints met and the body folded back 170
-- degrees). The coil turns ever less from its middle outwards, so a half
-- curl is a looser coil, never a crossing. `back`: the bearing straight
-- back from the root (the body's heading turned round).
function Body.curl(walk: { Vector3 }, centre: Vector3, coilYaw: number, coil: number, back: number): { Vector3 }
	if coil < 0.001 then
		return walk
	end
	local step = PATH_STEP * S
	local foot = centre + CFrame.Angles(0, coilYaw, 0):VectorToWorldSpace(Body.COIL_FOOT * S)
	local points: { Vector3 } = { walk[1]:Lerp(foot, coil) }
	local heading, walkLast, coilLast = 0, 0, 0
	for n = 1, PATH_COUNT do
		local a, b = walk[n], walk[n + 1]
		local dx, dz = b.X - a.X, b.Z - a.Z
		local walkHead = if dx * dx + dz * dz > 1e-10 then math.atan2(dx, dz) else walkLast
		local coilHead = COIL_HEAD[n] + coilYaw
		if n == 1 then
			-- It sets off from the root between the way the walk goes and the
			-- way the coil does, each taken from straight back, so it turns
			-- from one to the other behind the root, never through the neck.
			-- (Blended the shorter way round, the whole half-wound body
			-- flipped from one side to the other when they were half a turn
			-- apart, as when it turns round where it stands: the trail leaves
			-- the root up to FIRST_TURN to one side and the coil sets off a
			-- third of a turn to the other. The four points of the S the
			-- server boxes lay a hundred studs apart.)
			local walkOff = wrapAngle(walkHead - back)
			local coilOff = COIL_HEAD[1] + wrapAngle(coilYaw - back)
			heading = back + walkOff + (coilOff - walkOff) * coil
		else
			heading += wrapAngle(walkHead - walkLast) * (1 - coil) + wrapAngle(coilHead - coilLast) * coil
		end
		walkLast, coilLast = walkHead, coilHead
		local p = points[n]
		local y = b.Y + (centre.Y - b.Y) * coil
		points[n + 1] = Vector3.new(p.X + math.sin(heading) * step, y, p.Z + math.cos(heading) * step)
	end
	return points
end

-- The point `d` studs of body behind the root on `path` (ground, curl),
-- on the ground (past the end: straight on).
function Body.at(path: { Vector3 }, d: number): Vector3
	local q = math.max(d, 0) / PATH_STEP
	local i = math.min(math.floor(q), PATH_COUNT - 1)
	return path[i + 1]:Lerp(path[i + 2], q - i)
end

-- Curves (the neck and the raised tail) ---------------------------------------------

local function bezier(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: number): Vector3
	local u = 1 - t
	return p0 * (u * u * u) + p1 * (3 * u * u * t) + p2 * (3 * u * t * t) + p3 * (t * t * t)
end

-- A cubic from `a`, setting off along `aDir`, to `b`, arriving along
-- `bDir`, `length` long when it can be: its handles grow until it is (a
-- target out of reach leaves it straighter, and longer). `aScale` is the
-- start handle's share against the end's. Its points and their running
-- lengths (snakeboss.py lay_curve).
export type Curve = { points: { Vector3 }, lengths: { number } }

function Body.layCurve(a: Vector3, aDir: Vector3, b: Vector3, bDir: Vector3, length: number, aScale: number): Curve
	local function long(handle: number, steps: number): number
		local p1, p2 = a + aDir * (handle * aScale), b - bDir * handle
		local total, last = 0, a
		for i = 1, steps do
			local p = bezier(a, p1, p2, b, i / steps)
			total += (p - last).Magnitude
			last = p
		end
		return total
	end
	local reach = math.max((b - a).Magnitude, 1e-3)
	local low, high = reach * 0.3, math.max(length, reach) * 1.5
	if long(low, 16) < length then
		for _ = 1, 12 do
			local mid = (low + high) / 2
			if long(mid, 16) < length then
				low = mid
			else
				high = mid
			end
		end
	end
	local p1, p2 = a + aDir * (low * aScale), b - bDir * low
	local points: { Vector3 } = { a }
	local lengths: { number } = { 0 }
	for i = 1, 32 do
		local p = bezier(a, p1, p2, b, i / 32)
		lengths[i + 1] = lengths[i] + (p - points[i]).Magnitude
		points[i + 1] = p
	end
	return { points = points, lengths = lengths }
end

-- The point a share `f` (0 to 1) of the way along a curve.
function Body.curveAt(curve: Curve, f: number): Vector3
	local points, lengths = curve.points, curve.lengths
	local target = lengths[#lengths] * math.clamp(f, 0, 1)
	for i = 2, #lengths do
		if lengths[i] >= target then
			local span = lengths[i] - lengths[i - 1]
			return points[i - 1]:Lerp(points[i], if span > 1e-9 then (target - lengths[i - 1]) / span else 0)
		end
	end
	return points[#points]
end

-- How it holds itself ---------------------------------------------------------------

-- Devices keep one on their Look, the server one on its boss.
export type Held = {
	coil: number, -- 1 coiled, 0 lying along its trail
	coilYaw: number, -- the coil's turn about the vertical
	neck: number, -- studs of body standing in the neck
	tailLen: number, -- studs of tail raised off the ground
	tailLift: number, -- how far raised (0 to 1)
	tail: string, -- how it holds the tail now (TAILS; "trail": lying on along the body)
	tailBend: number, -- the raised tail's bend (TAILS), eased
	-- Where the tail holds the gun (holdGun), eased, from where the tail
	-- leaves the ground and in the frame of the body there (turned to face
	-- on along it): the gun's back (nil until the tail first rises), the
	-- way it points, the way the tail leaves the ground.
	holdAt: Vector3?,
	holdDir: Vector3,
	tailOut: Vector3,
	phase: number, -- the S's at the root (weaveAt)
	speed: number, -- studs/s it slithers
	sweepWant: number?, -- where the sweep last wanted the coil turned (ease)
}

-- As it rises at first: coiled, reared, the gun up.
function Body.newHeld(yaw: number): Held
	return {
		coil = 1,
		coilYaw = yaw,
		neck = SnakeBoss.POSES.restUp.neck,
		tailLen = Body.TAILS.rest.length,
		tailLift = 1,
		tail = "rest",
		tailBend = Body.TAILS.rest.bend,
		holdAt = nil,
		holdDir = Vector3.new(0, 0, -1),
		tailOut = UP,
		phase = 0,
		speed = 0,
		sweepWant = nil,
	}
end

-- What `state` wants, `t` seconds in: whether it is coiled and how fast it
-- winds or lets out, how much body stands in its neck and how fast that
-- changes, how the tail is held, and where the head is (`pose`: the
-- server's hitbox; devices sway it and time it more finely). `speed`: how
-- fast it slithers.
export type Shape = { coil: number, coilRate: number, neck: number, neckRate: number, tail: string, pose: SnakeBoss.Pose }

function Body.shapeFor(state: string, t: number, alert: boolean, speed: number): Shape
	local pose = SnakeBoss.poseFor(state, t, alert)
	local shape: Shape = {
		coil = if SnakeBoss.coiled(state) then 1 else 0,
		coilRate = 2.5,
		neck = pose.neck,
		neckRate = Body.NECK_RATE,
		tail = "rest",
		pose = pose,
	}
	if state == "roam" then
		if alert then
			-- Slithering, the head rides high on a short neck; stopped, the
			-- front rises in a tall S over the body, ready to strike.
			local P = SnakeBoss.POSES
			local still = 1 - math.clamp(speed / (6 * S), 0, 1)
			shape.neck = SnakeBoss.NECK.slither + (P.ready.neck - SnakeBoss.NECK.slither) * still
			shape.pose = { at = P.fight.at:Lerp(P.ready.at, still), dir = P.fight.dir:Lerp(P.ready.dir, still), neck = shape.neck }
		else
			shape.tail = "trail" -- nobody to fight: the tail laid down
		end
	elseif state == "taunt" then
		shape.tail = "brandish"
	elseif state == "gatling" then
		-- Coils up quickly (it often comes straight off a roam): the gun must
		-- be up before the first shot.
		shape.coilRate, shape.tail = 5, "aim"
	elseif state == "charge" then
		if t >= SnakeBoss.CHARGE.windup then
			-- The neck comes down fast, or 8 studs of it bunch up over the lunge.
			shape.coilRate, shape.neckRate, shape.tail = 10, 14, "trail"
		end
	elseif state == "sweep" then
		shape.coilRate, shape.tail = 5, "sweep"
	elseif state == "dive" then
		local d = SnakeBoss.DIVE
		local landed = d.rear + d.flight
		if t < d.rear then
			shape.neckRate = 8 -- rears up tall, all the way before it leaps
		elseif t < landed + d.freeze then
			-- The tall neck straightens into the arc as it leaps, its spare
			-- length taken back into the body quickly (or it loops between the
			-- root and the head), and the tail lies on along the body, through
			-- the air and as it slams down.
			shape.neckRate, shape.tail = 30, "trail"
		end
	elseif state == "down" then
		-- The neck lies down as fast as the head drops, or the spare length
		-- bunches into kinks.
		shape.neckRate, shape.tail = 14, "trail"
	end
	return shape
end

-- The root moved `moved` (flat) this step, `rest` of it on along the trail
-- (SnakeBoss.followTrail; backing up doesn't count, the body slides back):
-- how fast it slithers, and the S moves on with it.
function Body.travel(held: Held, moved: Vector3, rest: Vector3, dt: number)
	if dt > 0 then
		held.speed = approach(held.speed, moved.Magnitude / dt, 10, dt)
	end
	held.phase += rest.Magnitude / (Body.WEAVE.length * S) * TAU
end

-- The sweep under way: where it starts (a bearing), which way round it
-- swings, and how far in it is (seconds).
export type Sweep = { from: number, spin: number, t: number }

-- One step toward `shape`: body slides between the coil and the neck, the
-- coil winds or lets out, the tail rises or lies down. The gatling's aim
-- and the sweep reach round the coil, so until it has formed (AIM_COILED,
-- SWEEP_COILED) the gun waits up like a rattle (both start stretched out:
-- the end of the body whirls round the boss as it winds up), and it is
-- never more raised than the coil is formed. The coil turns after the
-- heading `yaw`, or in the sweep (`sweep`) with the tail: it always leaves
-- the coil SWEEP_TRAIL before the tip, the way the coil unwinds (the other
-- way round it would cross the coil). Returns the sweep's tip bearing.
function Body.ease(held: Held, shape: Shape, yaw: number, dt: number, sweep: Sweep?): number?
	held.neck = approach(held.neck, shape.neck, shape.neckRate, dt)
	if shape.coil > 0 and held.coil < 0.02 then
		held.coilYaw = yaw
	end
	-- Winding up from stretched out (after a charge, from a roam), each bit
	-- of coil swings the far end of the body hundreds of studs round the
	-- root: eased alone, the gun on its end flew 40 studs a frame. It winds
	-- no faster than takes the far end WIND_SPEED a second.
	local was = held.coil
	local most = Body.WIND_SPEED / (Body.WIND_REACH + Body.WIND_REACH_OUT * (1 - math.clamp(was, 0, 1))) * dt
	held.coil = math.clamp(approach(was, shape.coil, shape.coilRate, dt), was - most, was + most)
	local tail = shape.tail
	local round = tail == "aim" or tail == "sweep"
	if round and held.coil < (if tail == "aim" then Body.AIM_COILED else Body.SWEEP_COILED) then
		tail, round = "rest", false
	end
	local spec = Body.TAILS[tail]
	if spec then
		held.tailLen = approach(held.tailLen, spec.length, 6, dt)
		held.tailBend = approach(held.tailBend, spec.bend, 6, dt)
	end
	local lift = approach(held.tailLift, if spec then 1 else 0, if round then 12 else 5, dt)
	if round and lift > held.coil then
		-- Never more raised than the coil is formed; raised further while it
		-- waited (the rattle), it is let down to it quickly (at once, the
		-- tail dropped 0.3 of the way as the sweep's tail came out).
		lift = if held.tailLift > held.coil then approach(held.tailLift, held.coil, 12, dt) else held.coil
	end
	held.tailLift = lift
	held.tail = tail

	if shape.tail == "sweep" and sweep then
		-- The coil turns with the swing (sweepBase), the tail leaving it
		-- SWEEP_TRAIL before it; the gun on the tail's end lags and snaps past
		-- (sweepTip), the tail bending between.
		local base = sweep.from + sweep.spin * SW.arc * SnakeBoss.sweepBase(sweep.t)
		local tip = sweep.from + sweep.spin * SW.arc * SnakeBoss.sweepTip(sweep.t)
		-- Where the coil stands with the whole sweep tail out, as the
		-- server's hits take it (sweepAt): worked out from the tail as it
		-- was, still coming out, the coil leapt 0.09 radians as the swing
		-- began.
		local exit = Body.coilAt(N * CHORD - Body.SWEEP_TAIL - shape.neck)
		local yawWant = base - Body.SWEEP_TRAIL - math.atan2(exit.X, exit.Z)
		if sweep.t >= SW.windup then
			-- It turns with the swing; what the wind-up had left to turn
			-- (going the long way round, it can be 0.1 radians short) closes
			-- in a tenth of a second (set at once, the gun leapt 3.4 studs).
			local short = wrapAngle(held.coilYaw - (held.sweepWant or yawWant))
			held.coilYaw += wrapAngle(yawWant + short * math.exp(-25 * dt) - held.coilYaw)
		else
			-- The wind-up takes the tail to the arc's start, the short way
			-- unless that is most of a half turn the way it is about to swing:
			-- then against the swing, across the arc, so it swings back the
			-- way it came (from rest it is a half turn either way, and round
			-- the back the tail went all the way round). Quick while the coil
			-- is still forming (after a charge), at SWEEP_DRAW once it is
			-- coiled, slower than the swing. Still forming, it never turns
			-- the coil past half a turn off the body's heading, but goes the
			-- other way round: curl blends a half-wound coil from straight
			-- back, so past there the body flipped round (14 studs in a
			-- frame, at 0.83 wound). Aimed at where the short resting tail
			-- left the coil while it formed, it set off the wrong way and,
			-- turned back the long way round, was 1.7 radians short as the
			-- swing began.
			local lo = -math.pi - sweep.spin * 0.15 * math.pi
			local diff = (yawWant - held.coilYaw - lo) % TAU + lo
			if held.coil < 0.99 then
				local to = wrapAngle(held.coilYaw - yaw) + diff
				if to > math.pi then
					diff -= TAU
				elseif to < -math.pi then
					diff += TAU
				end
			end
			local most = (Body.SWEEP_DRAW + 20 * (1 - math.clamp(held.coil, 0, 1))) * dt
			held.coilYaw += math.clamp(diff * (1 - math.exp(-10 * dt)), -most, most)
		end
		held.sweepWant = yawWant
		return tip
	end
	held.sweepWant = nil
	local most = Body.COIL_FOLLOW * dt
	held.coilYaw += math.clamp(wrapAngle(yaw - held.coilYaw), -most, most)
	return nil
end

-- The ground the body lies on, from the root, a point every PATH_STEP
-- studs of body: its trail in the S (at `phase`, else its own) curled into
-- the coil as far as it is wound. `here`: the ground under the root;
-- `ahead`: the body's heading.
function Body.ground(trail: { Vector3 }, here: Vector3, ahead: Vector3, held: Held, phase: number?): { Vector3 }
	return Body.curl(Body.weave(trail, phase or held.phase, ahead), here, held.coilYaw, held.coil, math.atan2(-ahead.X, -ahead.Z))
end

-- The body's line where the neck leaves the ground (up or down it in the
-- dive's arc).
function Body.neckAlong(path: { Vector3 }, ahead: Vector3): Vector3
	local along = Body.at(path, 0) - Body.at(path, 0.5)
	return if along.Magnitude > 1e-4 then along.Unit else ahead
end

-- The neck --------------------------------------------------------------------------

-- How the neck stands, as devices draw it and the server's boxes take it in.
-- (They once took in the curve it was first laid on, which bent up to 127
-- degrees a joint behind the head; devices took the bends out by bowing it
-- out to the side, up to 4.7 studs off that curve, the only way that much
-- neck fits in its S without sharp bends, and the neck stood up to 1.5
-- studs out of its box.)
Body.NECK_BEND = math.rad(30) -- the most it bends at a joint, the head's line counted (Look's MAX_BEND)
Body.NECK_LEAVE = math.rad(40) -- the most it turns off the body's line where it leaves the ground (Look's relax lifts a little of the ground into the curve there)
Body.NECK_BOW = 3.5 -- studs (game size) its middle is set out to its right before it is brought within NECK_BEND, when it has length to spare (it stands in an S that bows out to the side)
Body.NECK_PASSES = 12 -- each from the head down and from the ground up

local COS_BEND, SIN_BEND = math.cos(Body.NECK_BEND), math.sin(Body.NECK_BEND)
local COS_LEAVE, SIN_LEAVE = math.cos(Body.NECK_LEAVE), math.sin(Body.NECK_LEAVE)

-- `d` (unit) turned toward `ref` (unit) until it is within the angle whose
-- cosine and sine are given; straight back along `ref`, it turns toward
-- `fallback`.
local function turnWithin(d: Vector3, ref: Vector3, cosMost: number, sinMost: number, fallback: Vector3): Vector3
	local cos = d:Dot(ref)
	if cos >= cosMost then
		return d
	end
	local across = d - ref * cos
	if across.Magnitude < 1e-5 then
		across = fallback - ref * fallback:Dot(ref)
	end
	return ref * cosMost + across.Unit * sinMost
end

-- The neck's joints, [k + 1] joint k (0, the back of the head, to
-- floor(neck)): `neck` studs of body (scale 1) from `p0`, where it leaves
-- the ground, the body's line there `along`, up to the back of the head at
-- `headBack`, arriving along `headDir`; `side` is the body's right. Laid on
-- a curve (layCurve) set out toward `side` as far as it has length to
-- spare, then brought within NECK_BEND at every joint with each bone kept
-- its length (FABRIK: back down from the head, then up from the ground,
-- each bone turned no further off the one before than it may bend); what
-- is left between its end and the head is closed along it. Worked out
-- afresh every time, from where the body and head are now, so devices and
-- the server always agree. (Carried on from frame to frame, the server,
-- placing its boxes every few frames, came to stand it another way than
-- devices: 1.7 studs out of its box. Afresh, it switches from one way of
-- standing to another now and then, as when the sweep turns the coil
-- under it: devices glide through that, Look.)
function Body.layNeck(p0: Vector3, along: Vector3, headBack: Vector3, headDir: Vector3, neck: number, side: Vector3): { Vector3 }
	local c = CHORD * S
	local kRoot = math.floor(neck / CHORD)
	local first = (neck - kRoot * CHORD) * S -- from the ground to joint kRoot
	local top = kRoot -- the chain's first joint off the ground
	if first < 0.05 * c then -- joint kRoot is where it leaves the ground
		top -= 1
		first += c
	end
	if top < 0 then
		return { headBack }
	end
	local length = neck * S
	local spare = smoothstep((length / math.max((headBack - p0).Magnitude, 1e-3) - 1.05) / 0.35)
	local bow = Body.NECK_BOW * spare
	local curve = Body.layCurve(p0, (along + UP * Body.NECK_RISE).Unit, headBack, headDir, length, 1)
	-- The chain from the ground up: X[1] the ground, X[n + 1] joint 0.
	local X: { Vector3 } = { p0 }
	local bones: { number } = {}
	for k = top, 0, -1 do
		local f = k * CHORD / neck
		table.insert(X, Body.curveAt(curve, 1 - f) + side * (bow * math.sin(math.pi * f)))
		table.insert(bones, if k == top then first else c)
	end
	local n = #bones
	local floor = math.min(p0.Y, headBack.Y)
	for _ = 1, Body.NECK_PASSES do
		X[n + 1] = headBack
		local was = headDir
		for i = n, 1, -1 do
			local d = X[i + 1] - X[i]
			d = turnWithin(if d.Magnitude > 1e-6 then d.Unit else was, was, COS_BEND, SIN_BEND, side)
			X[i] = X[i + 1] - d * bones[i]
			was = d
		end
		X[1] = p0
		was = along
		for i = 1, n do
			local d = X[i + 1] - X[i]
			if i == 1 then
				d = turnWithin(if d.Magnitude > 1e-6 then d.Unit else was, was, COS_LEAVE, SIN_LEAVE, side)
			else
				d = turnWithin(if d.Magnitude > 1e-6 then d.Unit else was, was, COS_BEND, SIN_BEND, side)
			end
			local p = X[i] + d * bones[i]
			if p.Y < floor then
				p = Vector3.new(p.X, floor, p.Z)
			end
			X[i + 1] = p
			was = if (p - X[i]).Magnitude > 1e-6 then (p - X[i]).Unit else d
		end
	end
	local gap = headBack - X[n + 1]
	local total, run = 0, 0
	for i = 1, n do
		total += bones[i]
	end
	for i = 1, n do
		run += bones[i]
		X[i + 1] += gap * (run / total)
	end
	local joints: { Vector3 } = table.create(kRoot + 1)
	for k = 0, kRoot do
		joints[k + 1] = if k > top then p0 else X[n + 1 - k]
	end
	return joints
end

-- Where the tail leaves the ground (on its belly), and the way on along
-- the body there.
function Body.tailBase(held: Held, path: { Vector3 }, ahead: Vector3): (Vector3, Vector3)
	local d0 = N * CHORD - held.tailLen - held.neck
	local k = math.clamp(N - math.round(held.tailLen), 1, N)
	local at = Body.at(path, d0) + UP * (RADIUS[k] * Body.BELLY * S)
	return at, Trail.flatUnit(Body.at(path, d0 + 0.5) - Body.at(path, d0), -ahead)
end

-- Where the tail holds the gun's back held as `tail`, and the way the gun
-- points (the gatling's: wherever it aims), from where the tail leaves the
-- ground (`baseAt`, on along `onward`: tailBase): over its back at
-- SnakeBoss.gunBase in the gatling; out low at the sweep's tip (`tip`, its
-- bearing, `t` seconds into the sweep), and while the coil forms, wherever
-- the tail leaves it, not yet SWEEP_TRAIL before the tip as the formed coil
-- will: the tip keeps a little ahead of that, round the outside the way
-- the coil unwinds, so the tail never reaches across the coil for it (on
-- the 52-segment body it ran the gun through the neck's ring), rising over
-- the end of the swing and slamming down (SnakeBoss.sweepSlam); otherwise
-- upright at the end of the body like a raised rattle. `here`: the ground
-- under the root.
function Body.hold(tail: string, baseAt: Vector3, onward: Vector3, here: Vector3, rootCFrame: CFrame, tip: number?, t: number): (Vector3, Vector3)
	if tail == "aim" then
		return SnakeBoss.gunBase(rootCFrame), Trail.flatUnit(rootCFrame.LookVector, onward)
	elseif tail == "sweep" and tip then
		local bearing: number = tip
		if t < SW.windup then
			local flat = baseAt - here
			local leaves = math.atan2(flat.X, flat.Z)
			bearing = leaves + math.clamp(wrapAngle(bearing - leaves), Body.SWEEP_TRAIL * 0.4, Body.SWEEP_TRAIL * 1.6)
		end
		local tipDir = SnakeBoss.dirOf(bearing)
		return here + tipDir * Body.SWEEP_TIP + UP * (0.9 * S + SnakeBoss.sweepSlam(t)), tipDir
	end
	local spec = Body.TAILS[tail] or Body.TAILS.rest
	return baseAt + onward * ((spec.ahead or 0) * S) + UP * ((spec.rise or 0) * S), UP
end

-- `hold` brought within the tail's reach of `baseAt` (the sweep's tip
-- before its coil lines up stretched it to almost twice its length). The
-- gatling's is left alone: bullets leave from there.
function Body.reach(baseAt: Vector3, hold: Vector3, tailLen: number): Vector3
	local reach = hold - baseAt
	local most = tailLen * CHORD * S * 0.97
	return if reach.Magnitude > most then baseAt + reach.Unit * most else hold
end

-- How far round its arc the sweeping tail is `r` studs out from the root
-- (radians from the arc's start, the way it swings), `t` seconds into the
-- sweep, as devices draw it: the coil turns with the swing (sweepBase),
-- the tail leaving it EXIT_R out, SWEEP_TRAIL ahead (inside that, the
-- same: only the coil is there); out along the tail it runs from there to
-- the gun (SWEEP_TIP out), which lags, then snaps past (SnakeBoss.sweepTip).
-- The server hits along this. `spin`: SweepSpin.
Body.EXIT_R = Body.coilAt(N * CHORD - Body.SWEEP_TAIL - SnakeBoss.POSES.sweep.neck).Magnitude * S
function Body.sweepAt(r: number, t: number, spin: number): number
	local leaves = SW.arc * SnakeBoss.sweepBase(t) - spin * Body.SWEEP_TRAIL
	if r <= Body.EXIT_R then
		return leaves
	end
	local tip = SW.arc * SnakeBoss.sweepTip(t)
	return leaves + (tip - leaves) * math.clamp((r - Body.EXIT_R) / (Body.SWEEP_TIP - Body.EXIT_R), 0, 1)
end

-- One step of where the tail holds the gun (held.tail): eased toward hold
-- in the frame of the body where the tail leaves the ground (turned to face
-- on along it), so the gun keeps up as the boss rushes, the coil turns or
-- lets out body and the S slides by (eased in the world, a charge stretched
-- the tail to three times its length and a turning coil squashed it to a
-- fold); exact HOLD_CATCH into the sweep's swing (closing on it faster
-- and faster from where the wind-up left it, while the tip has hardly
-- moved: exact at once, the gun leapt 3.4 studs) and after the gatling's
-- raise, by its first shot (bullets leave from SnakeBoss.gunBase).
-- Devices ease it on the body they draw (adding `nudge`: the rattle, the
-- recoil) and the server on its own,
-- every step the tail is raised, so the hitbox holds the gun devices draw
-- (the server boxed where it was going, and the sweep's wind-up drew the gun
-- 4 studs outside it). `aim`: where the gatling aims. Returns where the tail
-- leaves the ground and the way on along the body there (tailBase).
function Body.holdGun(held: Held, path: { Vector3 }, ahead: Vector3, here: Vector3, rootCFrame: CFrame, tip: number?, t: number, aim: Vector3?, dt: number, nudge: Vector3?): (Vector3, Vector3)
	local tail = held.tail
	local baseAt, onward = Body.tailBase(held, path, ahead)
	local at, dir = Body.hold(tail, baseAt, onward, here, rootCFrame, tip, t)
	if tail == "aim" and aim and (aim - at).Magnitude > 1 then
		dir = (aim - at).Unit
	end
	if nudge then
		at += nudge
	end
	local spec = Body.TAILS[tail] or Body.TAILS.rest
	local out = (onward + UP * (spec.outRise or 0)).Unit
	local function catch(rate: number, from: number): number
		local since = t - from
		return if since >= Body.HOLD_CATCH then 1 else 1 - math.exp(-(rate + 600 * math.max(since, 0)) * dt)
	end
	local blend = if tail == "sweep" then catch(10, SW.windup)
		elseif tail == "aim" then catch(16, G.raise)
		else 1 - math.exp(-7 * dt)
	local turn = CFrame.Angles(0, math.atan2(onward.X, onward.Z), 0)
	local function smooth(last: Vector3?, goal: Vector3, unit: boolean): Vector3
		local w = turn:VectorToObjectSpace(goal)
		if last == nil then
			return w
		end
		local v = last:Lerp(w, blend)
		return if not unit then v elseif v.Magnitude > 1e-3 then v.Unit else w
	end
	held.holdAt = smooth(held.holdAt, at - baseAt, false)
	held.holdDir = smooth(held.holdDir, dir, true)
	held.tailOut = smooth(held.tailOut, out, true)
	return baseAt, onward
end

-- The eased hold (holdGun) on a body whose tail leaves the ground at
-- `baseAt` along `onward` (tailBase): the gun's back, the way it points and
-- the way the tail leaves the ground. Out of the tail's reach it is brought
-- within it (reach); the gatling's is left alone.
function Body.placeHold(held: Held, baseAt: Vector3, onward: Vector3): (Vector3, Vector3, Vector3)
	local turn = CFrame.Angles(0, math.atan2(onward.X, onward.Z), 0)
	local hold = baseAt + turn:VectorToWorldSpace(held.holdAt or Vector3.zero)
	if held.tail ~= "aim" then
		hold = Body.reach(baseAt, hold, held.tailLen)
	end
	return hold, turn:VectorToWorldSpace(held.holdDir), turn:VectorToWorldSpace(held.tailOut)
end

-- How free devices leave the raised tail (`lifted`) and the gun's two
-- joints on it as they take the sharp bends out of the body (Look's relax),
-- 0 to 1, the tail raised `lift`: the gun is held as laid once it is up
-- (bullets leave from its back) and bends with the tail while it lifts or
-- lies down (held, it folded back on the tail).
function Body.gunFree(lift: number): (number, number)
	return smoothstep(lift / 0.2), 1 - smoothstep((lift - 0.85) / 0.15)
end

-- Hitboxes --------------------------------------------------------------------------

-- Fixed boxes, not body parts (CLAUDE.md), placed by the server where the
-- body lies (boxes) every few frames. In Entities order: BODY_BOXES along
-- the body on the ground, TAIL_BOXES on the tail (the last with the gun),
-- the neck, the head.
Body.BODY_BOXES = 7
Body.TAIL_BOXES = 2 -- the sweep's tail runs 27 studs round a curve: one box round it all was mostly empty
Body.BOX_MARGIN = 1.5 -- studs added across and along the body's boxes (a device's body bends a little off its path: Look's relax)
Body.GUN_RADIUS = 1.4 -- studs at game size: the gun's thickness either side of its line
Body.GUN_SLACK = 4.5 -- studs at game size the tail's box grows by on each side while devices let the gun bend with the tail (gunFree): it was drawn up to 3.9 off the line the boxes take ...
Body.SLACK_TAIL = 6.5 -- ... with this much tail raised; a longer tail swings the gun further off it (the sweep's wind-up whirls 12 of 15 studs round: 7.7 off), so the slack grows with it
Body.HEAD_BOX = Vector3.new(6, 5.6, 8.5)

local PHASES = { 0, 0.5 * math.pi, math.pi, 1.5 * math.pi } -- points of the S the boxes take in (any S is within these, a quarter of one apart)

export type Box = { size: Vector3, offset: CFrame }

-- An oriented box round `points`, `r` thick either side of them and `pad`
-- more in all, its long side along `axis` (when that is upright, its side
-- along `side`). Offset in root space.
local function cover(points: { Vector3 }, axis: Vector3, side: Vector3, r: number, pad: number, rootCFrame: CFrame): Box
	local along = if axis.Magnitude > 1e-3 then axis.Unit else side:Cross(UP)
	local up = if math.abs(along:Dot(UP)) > 0.97 then side else UP
	local frame = CFrame.lookAt(Vector3.zero, along, up)
	local lo, hi = Vector3.one * math.huge, -Vector3.one * math.huge
	for _, p in points do
		local l = frame:PointToObjectSpace(p)
		lo, hi = lo:Min(l), hi:Max(l)
	end
	local centre = frame:PointToWorldSpace((lo + hi) / 2)
	return {
		size = hi - lo + Vector3.one * (2 * r + pad),
		offset = rootCFrame:ToObjectSpace(CFrame.lookAt(centre, centre + along, up)),
	}
end

-- Where each hitbox goes and how big it is, in Entities order (HITBOXES),
-- the body held as `held` along `trail` (the server's), turned to its
-- heading `yaw` (SnakeBoss.easeYaw), as devices draw it: the head in `pose`
-- (Shape.pose), the sweep's tip at `tip` (ease), `t` seconds into the
-- state, the gatling aimed at `aim`.
function Body.boxes(rootCFrame: CFrame, trail: { Vector3 }, held: Held, yaw: number, pose: SnakeBoss.Pose, tip: number?, t: number, aim: Vector3?): { Box }
	local base = CFrame.new(SnakeBoss.base(rootCFrame).Position) * CFrame.Angles(0, yaw, 0)
	local here, ahead, side = base.Position, base.LookVector, base.RightVector
	local paths: { { Vector3 } } = {}
	for i, phase in (if held.coil > 0.99 then { 0 } else PHASES) do
		paths[i] = Body.ground(trail, here, ahead, held, phase) -- wound up, the coil is the same whatever the S
	end
	local list: { Box } = {}
	local total, neck = N * CHORD, held.neck
	local laid = math.max(total - held.tailLen - neck, 1) -- studs of body on the ground before the tail

	-- Along the body on the ground.
	for i = 1, Body.BODY_BOXES do
		local d0, d1 = laid * (i - 1) / Body.BODY_BOXES, laid * i / Body.BODY_BOXES
		local steps = math.max(math.ceil((d1 - d0) / PATH_STEP), 1)
		local points: { Vector3 } = {}
		local r = 0
		for j = 0, steps do
			local d = d0 + (d1 - d0) * j / steps
			local k = math.clamp(math.round((d + neck) / CHORD), 1, N)
			r = math.max(r, RADIUS[k])
			for _, path in paths do
				table.insert(points, Body.at(path, d) + UP * (RADIUS[k] * Body.BELLY * S))
			end
		end
		local run = Body.at(paths[1], d1) - Body.at(paths[1], d0)
		table.insert(list, cover(points, Vector3.new(run.X, 0, run.Z), side, r * S, Body.BOX_MARGIN, rootCFrame))
	end

	-- The tail, raised to the gun or lying on (Look's tail), and the gun on
	-- from its back: held where devices hold it (the eased hold, holdGun),
	-- or before the tail first rises, where it will. Its joints are split
	-- between TAIL_BOXES boxes along it, the gun in the last.
	local spec = Body.TAILS[held.tail] or Body.TAILS.rest
	local from = total - held.tailLen
	local length = math.max(held.tailLen - CHORD, 0.5)
	local kFirst = math.floor(from / CHORD) + 1
	local tailParts: { { Vector3 } } = {}
	for i = 1, Body.TAIL_BOXES do
		tailParts[i] = {}
	end
	local function part(k: number): number -- which box joint k goes in (a joint on the line between two goes in both)
		return math.clamp(math.floor((k - kFirst) / math.max(N - kFirst, 1) * Body.TAIL_BOXES) + 1, 1, Body.TAIL_BOXES)
	end
	local tailR = Body.GUN_RADIUS
	for _, path in paths do
		local baseAt, onward = Body.tailBase(held, path, ahead)
		local hold, holdDir, out
		if held.holdAt then
			hold, holdDir, out = Body.placeHold(held, baseAt, onward)
		else
			hold, holdDir = Body.hold(held.tail, baseAt, onward, here, rootCFrame, tip, t)
			if held.tail == "aim" then
				holdDir = if aim and (aim - hold).Magnitude > 1 then (aim - hold).Unit else holdDir
			else
				hold = Body.reach(baseAt, hold, held.tailLen)
			end
			out = (onward + UP * (spec.outRise or 0)).Unit
		end
		local curve = Body.layCurve(baseAt, out, hold - holdDir * (CHORD * S), holdDir, length * S, held.tailBend)
		local last = kFirst
		local lastPoint = Vector3.zero
		for k = kFirst, N do
			local ground = Body.at(path, k * CHORD - neck) + UP * (RADIUS[k] * Body.BELLY * S)
			local raised = if k == N then hold else Body.curveAt(curve, (k * CHORD - from) / length)
			local point = ground:Lerp(raised, held.tailLift)
			local i = part(k)
			table.insert(tailParts[i], point)
			if k > kFirst and part(k - 1) ~= i then
				table.insert(tailParts[i], lastPoint) -- the boxes meet: the bone between them is in both
			end
			last, lastPoint = k, point
			tailR = math.max(tailR, RADIUS[k] * S)
		end
		local lying = Trail.flatUnit(Body.at(path, total - neck) - Body.at(path, total - neck - CHORD), -ahead)
		local gunDir = lying:Lerp(holdDir, held.tailLift)
		gunDir = if gunDir.Magnitude > 1e-3 then gunDir.Unit else holdDir
		table.insert(tailParts[part(last)], lastPoint + gunDir * SnakeBoss.MUZZLE_OUT)
	end
	local lifted, gunFree = Body.gunFree(held.tailLift)
	local slack = Body.GUN_SLACK * math.max(1, held.tailLen / Body.SLACK_TAIL) * lifted * gunFree
	for i = 1, Body.TAIL_BOXES do
		local points = tailParts[i]
		if #points == 0 then -- a tail too short to split: the box sits on the one before
			points = tailParts[math.max(i - 1, 1)]
		end
		table.insert(list, cover(points, points[#points] - points[1], side, tailR, 1 + 2 * slack, rootCFrame))
	end

	-- The neck, from where it leaves the ground up to the back of the head,
	-- as devices stand it (layNeck).
	local headBack = base:PointToWorldSpace(pose.at * S)
	local headDir = base:VectorToWorldSpace(pose.dir.Unit)
	local path = paths[1]
	local kNeck = math.clamp(math.round(neck / CHORD), 1, N)
	local p0 = Body.at(path, 0) + UP * (RADIUS[kNeck] * Body.BELLY * S)
	local neckPoints = Body.layNeck(p0, Body.neckAlong(path, ahead), headBack, headDir, neck, side)
	table.insert(neckPoints, p0)
	local neckR = 0
	for k = 1, kNeck do
		neckR = math.max(neckR, RADIUS[k])
	end
	table.insert(list, cover(neckPoints, headBack - p0, side, neckR * S, Body.BOX_MARGIN, rootCFrame))

	-- The head.
	local headMid = headBack + headDir * (SnakeBoss.HEAD_LENGTH * S / 2)
	local headFlat = Trail.flatUnit(headDir, ahead)
	table.insert(list, { size = Body.HEAD_BOX, offset = rootCFrame:ToObjectSpace(CFrame.lookAt(headMid, headMid + headFlat, UP)) })
	return list
end

-- As it lies at first (idle, coiled), until the server places them.
Body.HITBOXES = {} :: { { name: string, size: Vector3, offset: CFrame } }
do
	local root = CFrame.new(0, SnakeBoss.ROOT_Y, 0)
	local list = Body.boxes(root, SnakeBoss.layTrail(SnakeBoss.base(root)), Body.newHeld(0), 0, SnakeBoss.POSES.restUp, nil, 0, nil)
	for i, box in list do
		Body.HITBOXES[i] = { name = if i == #list then "Head" else "Body", size = box.size, offset = box.offset }
	end
end

return Body
