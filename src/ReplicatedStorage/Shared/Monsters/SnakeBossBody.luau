--!strict
--[[
	SnakeBossBody: where Old Rattlebarrel's body lies, worked out alike by
	devices (Client SnakeBossRenderer.Look draws the body there) and the
	server (Server Npc/SnakeBoss puts the hitboxes there), so the boxes sit
	on the body it draws: stretched out, coiled and everything between.

	  trail  the path its front took (SnakeBoss.followTrail), laid alike on
	         both sides
	  S      the trail set out to the side in deep curves as it slithers (a
	         serpenoid, weaveAt), fixed where it was laid so the body slides
	         along it, gathered deeper when it stops, nothing at the root,
	         so the neck rises where the server has it
	  coil   the S curled round the root as far as the body is wound (curl):
	         from the root straight back, turning to its right onto a flat
	         spiral; half wound, a looser one. When a state that doesn't want
	         it begins, the coil is laid into the trail where it lies (bake)
	         and the body slithers out of it after the head
	  held   how wound the coil is, how deep the S, how much body stands in
	         the neck and how the tail holds the gun, eased toward each
	         state's shape (shapeFor) at the same rates on both sides (ease)
	  neck   stood up from the ground to the head with no sharp bends,
	         bowing out to its right when it has length to spare (layNeck)

	Where along its wave the S is (Held.phase) grows with the distance
	slithered, counted from when each side first laid the boss; the server
	sends its own (the Weave attribute) and devices close on it, so the
	boxes take in the one S devices draw (boxes). (They took in four points
	of the S, a quarter of one apart: around this deep an S, that would have
	been boxes three bodies wide.)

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
Body.COIL_PITCH = 2.6 * WIDEST + 0.12 -- studs between one ring of the coil and the next (snakeboss.py coil_ground)
Body.COIL_BEND = 3.0 -- the tightest the coil bends (studs, scale 1): inside what Trail.straighten lets the trail bend (SnakeBoss.BEND_RADIUS), so a coil laid into the trail (bake) stays as it is
Body.COIL_FOLLOW = 3 -- radians/s: the coil turns under it after its heading this fast at most
Body.WIND_SPEED = 540 -- studs/s at most the far end of the body swings round as the coil winds up or lets out (ease)
Body.WIND_REACH = 150 -- studs the far end swings for a whole coil's winding, coiled ...
Body.WIND_REACH_OUT = 450 -- ... and this much more stretched out (curl turns the whole straight body round the root: measured 590 at a stretched start, 150 near coiled)
Body.AIM_COILED = 0.9 -- how far wound the coil is before the gatling's (and the storm's) tail swings the gun round (sooner, the gun swung out from a tail still whirling round and passed through the head; user, 2026-12-02: "the gun when it is preparing to shoot kinda clips into the body")
Body.HOLD_CATCH = 0.25 -- seconds after SnakeBoss.holdCatchFrom (the gatling's raise, the storm's, High Noon's draw, the whip's start) that the gun's hold is exact (holdGun)

-- How the tail holds the gun (snakeboss.py lay_spine's tail): `length`
-- studs rise from where the tail leaves the ground as one curve, setting
-- off on along the body tipped up by `outRise` (a stud), to the gun's back;
-- `bend` is the start handle's share against the end's (lower: it turns
-- sooner and rounder near the gun). An upright hold stands the gun straight
-- up, `rise` above where the tail left the ground and `ahead` on along it.
-- The gatling's hold is SnakeBoss.gunBase, the storm's sprayBase; the
-- others are hold's. `pad`: studs more round its hitboxes.
export type Tail = { length: number, outRise: number?, ahead: number?, rise: number?, bend: number, pad: number? }
Body.TAILS = {
	rest = { length = 5, outRise = 0.25, ahead = 2.6, rise = 3.4, bend = 1 }, -- the preview's rest pose: like a raised rattle
	brandish = { length = 6.5, outRise = 0.6, ahead = 2.6, rise = 4.9, bend = 1 }, -- higher, in the taunt
	aim = { length = SnakeBoss.RAISE, outRise = 0.47, bend = 0.6 }, -- over its back, aimed (the preview's firing pose): it rises behind the root at 25 degrees and arcs over
	spray = { length = 14, outRise = 0.47, bend = 0.6, pad = 1 }, -- the storm's: arched high over its body like a scorpion's sting (Look rounds its curled end off up to 0.8 studs from the curve the boxes take)
	whip = { length = SnakeBoss.WHIP.length, outRise = 0.15, bend = 1 }, -- low, lashing round where it lifts
	rake = { length = 6, outRise = 0.5, bend = 1 }, -- held up at the end of the body, aimed in (the strafe)
} :: { [string]: Tail }

-- The coil -------------------------------------------------------------------------

-- The coil, in its own frame (+Z straight back from the root, +X its
-- right): from the root straight back, turning to its right onto a flat
-- spiral round the root COIL_PITCH a ring, never bending tighter than
-- COIL_BEND (at each step the heading turns toward the spiral's through
-- where it is, no faster than that allows). Point i is i * CHORD along it,
-- so a distance along the body finds its place. It used to start on an
-- inner ring ahead of the root, the neck rising from there: laid into the
-- trail (bake), the body then doubled back on itself where it left the root.
-- Rings 4.5 and 7.5 studs out (scale 1), the body never nearer itself than
-- 1.7 studs (tools/vfx sizing, 2026-12-02).
local function coilPoints(count: number): { Vector3 }
	local ds = 0.05
	local most = ds / Body.COIL_BEND
	local x, z, heading = 0, 0, 0
	local points: { Vector3 } = {}
	local walked, target = 0, CHORD
	while #points < count do
		local r = math.sqrt(x * x + z * z)
		if r > 1e-6 then
			local want = math.atan2(x, z) + (math.pi / 2 - math.atan(Body.COIL_PITCH / (TAU * r)))
			heading += math.clamp(wrapAngle(want - heading), -most, most)
		end
		x += math.sin(heading) * ds
		z += math.cos(heading) * ds
		walked += ds
		if walked >= target - 1e-9 then
			table.insert(points, Vector3.new(x, 0, z))
			target += CHORD
		end
	end
	return points
end
local COIL_POINTS = coilPoints(N + 4)

-- The coil's point `d` studs along it from the root, in its own frame.
function Body.coilAt(d: number): Vector3
	local q = d / CHORD
	local i0 = math.floor(q)
	local a = if i0 <= 0 then Vector3.zero else COIL_POINTS[math.min(i0, #COIL_POINTS)]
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

-- The S it slithers in, a serpenoid (Umetani and Hirose's model of a
-- slithering snake: the body's heading swings `alpha` either way and back
-- once a wave): its wave over the ground `period` studs (scale 1) long,
-- fixed where it was laid, so the body slides along it as real snakes'
-- bodies all follow one path (Jayne 2020). It was a sine 1.17 studs either
-- side every 13: about five little waves, the body all but straight (user,
-- 2026-12-02: "it doesn't make sense for the snake to just completely
-- straighten"). Real snakes have 1.5 to 2.5 waves along them, each side 5
-- to 10% of their length out (Hu et al. 2009, Schiebel et al. 2019): here
-- about 2.2 waves on the ground, 7 studs out (6%) slithering. Stopped, it
-- gathers its curves deeper (`still`: 1.8 waves, 9 studs), its tail
-- drawing in along them. From the root it grows to full over `grow` studs
-- (the neck rises where the server has it), and a little more toward the
-- tail (`tail`, as in real snakes: Schiebel et al. 2020).
Body.WEAVE = {
	period = 20,
	moving = math.rad(60),
	still = math.rad(72),
	fast = 6, -- studs a second (scale 1) at which it is all `moving`
	rate = 1.2, -- a share a second it eases between them
	grow = 9,
	fade = 6, -- studs (scale 1) it fades out over before a coil laid into the trail (bake)
	tail = 0.2, -- this much further out at the end of the body than near the root
}

-- One wave of the serpenoid at each alpha (0 to PROFILE_TOP): how far out it
-- lies a share u of the wave along the ground (in waves), u at PROFILE_STEPS
-- steps. A wave of length 1 along the body is walked with the heading
-- alpha * sin, then measured along the ground.
local PROFILE_STEPS = 64
local PROFILE_ALPHAS = 18
local PROFILE_TOP = math.rad(85)
local PROFILE: { { number } } = {}
do
	local steps = 1200
	for a = 0, PROFILE_ALPHAS - 1 do
		local alpha = PROFILE_TOP * a / (PROFILE_ALPHAS - 1)
		local xs, ys = table.create(steps + 1), table.create(steps + 1)
		local x, y, lo, hi = 0, 0, 0, 0
		xs[1], ys[1] = 0, 0
		for i = 1, steps do
			local heading = alpha * math.sin(TAU * (i - 0.5) / steps)
			x += math.cos(heading) / steps
			y += math.sin(heading) / steps
			xs[i + 1], ys[i + 1] = x, y
			lo, hi = math.min(lo, y), math.max(hi, y)
		end
		local mid = (lo + hi) / 2
		local row = table.create(PROFILE_STEPS + 1)
		local j = 1
		for i = 0, PROFILE_STEPS do
			local u = i / PROFILE_STEPS * x
			while j < steps and xs[j + 1] < u do
				j += 1
			end
			local span = xs[j + 1] - xs[j]
			local f = if span > 1e-12 then math.clamp((u - xs[j]) / span, 0, 1) else 0
			row[i + 1] = (ys[j] + (ys[j + 1] - ys[j]) * f - mid) / x
		end
		PROFILE[a + 1] = row
	end
end

-- How far out (in waves) the S gathered to `alpha` is a share `u` of a wave along.
local function profileAt(alpha: number, u: number): number
	local a = math.clamp(alpha / PROFILE_TOP, 0, 1) * (PROFILE_ALPHAS - 1)
	local a0 = math.min(math.floor(a), PROFILE_ALPHAS - 2)
	local fa = a - a0
	local q = (u % 1) * PROFILE_STEPS
	local i0 = math.min(math.floor(q), PROFILE_STEPS - 1)
	local fq = q - i0
	local r0, r1 = PROFILE[a0 + 1], PROFILE[a0 + 2]
	local v0 = r0[i0 + 1] + (r0[i0 + 2] - r0[i0 + 1]) * fq
	local v1 = r1[i0 + 1] + (r1[i0 + 2] - r1[i0 + 1]) * fq
	return v0 + (v1 - v0) * fa
end

-- How far out to the side (studs, game size) the body lies `d` studs back
-- along its trail: the S's phase at the root `phase` radians (it grows with
-- the distance slithered: travel), gathered to `alpha`, faded out before
-- `plain` studs back (a coil laid into the trail there: bake). Nothing at
-- the root.
function Body.weaveAt(d: number, phase: number, alpha: number, plain: number): number
	local w = Body.WEAVE
	local amount = smoothstep(d / (w.grow * S)) * smoothstep((plain - d) / (w.fade * S))
	if amount <= 0 then
		return 0
	end
	amount *= 1 + w.tail * math.clamp(d / (N * CHORD * S), 0, 1)
	return amount * w.period * S * profileAt(alpha, (phase - TAU * d / (w.period * S)) / TAU)
end

-- The ground the body lies on before it curls: the trail set out to the
-- side in its S, then measured again along the S, a point every PATH_STEP
-- studs, so the body keeps its length on it. Where the trail itself bends
-- sharply, the S is kept from reaching inside the bend further than it can
-- (or it folded through itself there). `ahead`: the body's heading.
local INSIDE = 0.7 -- the most the S reaches inside a bend of the trail, a share of the bend's radius
function Body.weave(trail: { Vector3 }, phase: number, ahead: Vector3, alpha: number, plain: number): { Vector3 }
	local step = PATH_STEP * S
	local fine = step / 2 -- finer, so the steep sides of a deep S are laid true
	local straight = Trail.sample(trail, fine, PATH_COUNT * 2)
	local count = #straight
	local heads = table.create(count)
	local sides = table.create(count)
	for i = 1, count do
		local back = Trail.flatUnit(straight[math.min(i + 1, count)] - straight[math.max(i - 1, 1)], -ahead)
		heads[i] = math.atan2(back.X, back.Z)
		sides[i] = Vector3.new(-back.Z, 0, back.X)
	end
	local woven = table.create(count)
	for i, p in straight do
		local out = Body.weaveAt((i - 1) * fine, phase, alpha, plain)
		local i0, i1 = math.max(i - 3, 1), math.min(i + 3, count)
		if i1 > i0 and out ~= 0 then
			local bend = wrapAngle(heads[i1] - heads[i0]) / ((i1 - i0) * fine) -- radians a stud the trail turns (+: toward its left, where `out` is negative)
			if out * bend < 0 then
				out /= math.sqrt(1 + (out * bend / INSIDE) ^ 2)
			end
		end
		woven[i] = p + sides[i] * out
	end
	return Trail.sample(woven, step, PATH_COUNT)
end

-- `walk` (a point every PATH_STEP studs from the root) curled into the coil
-- round `centre` (the root), turned `coilYaw`, by `coil` (0 to 1). The curl
-- blends how sharply the path turns at each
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
	local points: { Vector3 } = { walk[1]:Lerp(centre, coil) }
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
			-- apart, as when it turns round where it stands.)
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
	phase: number, -- the S's at the root (weaveAt): the server's is sent (Weave) and devices close on it
	alpha: number, -- how deep the S is (WEAVE.moving to WEAVE.still), eased
	plain: number, -- studs back along the trail where a coil laid into it starts (bake): the S fades out before it
	speed: number, -- studs/s it slithers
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
		alpha = Body.WEAVE.still,
		plain = math.huge,
		speed = 0,
	}
end

-- What `state` wants, `t` seconds in: whether it is coiled and how fast it
-- winds or lets out, how much body stands in its neck and how fast that
-- changes, how the tail is held, and where the head is (`pose`: the
-- server's hitbox; devices sway it and time it more finely). `speed`: how
-- fast it slithers; `turn`: how far round its head turns to watch its
-- target, in the states it does (SnakeBoss.watchTurn).
export type Shape = { coil: number, coilRate: number, neck: number, neckRate: number, tail: string, pose: SnakeBoss.Pose }

function Body.shapeFor(state: string, t: number, alert: boolean, speed: number, turn: number?): Shape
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
	elseif state == "whip" then
		shape.tail = "whip"
	elseif state == "storm" then
		-- Coils up quickly, the gun held high while the barrels spin up,
		-- then arched over its body and swept across the fan.
		shape.coilRate = 5
		shape.tail = if t < SnakeBoss.STORM.raise then "brandish" else "spray"
	elseif state == "strafe" then
		shape.tail = if t < SnakeBoss.STRAFE.windup then "rest" else "rake"
	elseif state == "noon" then
		-- Rears up tall in its coil, the gun holstered (the tail laid down
		-- along the coil), then drawn over its back and aimed.
		shape.coilRate, shape.neckRate = 5, 8
		shape.tail = if t < SnakeBoss.NOON.flash then "trail" else "aim"
	elseif state == "stunned" then
		shape.neckRate, shape.tail = 14, "trail"
	elseif state == "recover" then
		shape.neckRate = 8 -- winded after the charge, lifting back into its S
	elseif state == "coil" then
		shape.coilRate = 5 -- gathers up quickly, then swings round
	elseif state == "brood" then
		-- Coils up quickly, rattling the gun held high as it calls them, then
		-- swings it over its back to fire.
		shape.coilRate = 5
		shape.tail = if t < SnakeBoss.BROOD.call then "brandish" else "aim"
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
	elseif state == "cloudburst" then
		-- Coils up quickly, the gun held straight up for the stream into the sky.
		shape.coilRate, shape.tail = 5, "brandish"
	elseif state == "quickdraw" then
		-- Coils up quickly, the gun swung over its back to fire down each line.
		shape.coilRate, shape.tail = 5, "aim"
	elseif state == "down" then
		-- The neck lies down as fast as the head drops, or the spare length
		-- bunches into kinks.
		shape.neckRate, shape.tail = 14, "trail"
	end
	if SnakeBoss.sidearm(state, alert) then
		-- The gun up at the end of its tail, aimed at whoever hangs back
		-- (GunAim), firing streams of its own (SnakeBoss.SIDE).
		shape.tail = "rake"
	end
	if turn and turn ~= 0 and SnakeBoss.watches(state, alert) then
		shape.pose = SnakeBoss.turnPose(shape.pose, turn, state == "storm")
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
	held.phase += rest.Magnitude / (Body.WEAVE.period * S) * TAU
	held.plain += rest.Magnitude
end

-- A state that doesn't want the coil begins: the body is laid into its
-- trail where it lies, coil and all (`trail` is changed in place), so it
-- lets the coil out only by slithering out of it, the body following the
-- head, the S growing on the new trail behind the head. Devices and the
-- server both do it as the state begins. (The coil eased out to nothing
-- and the body unrolled back along the old trail to its full length: user,
-- 2026-12-02, "i dont really get why the snake has to fully extend every
-- time".) The coil starts at the root straight back and bends no tighter
-- than the trail may, so Trail.straighten leaves it as it is.
function Body.bake(held: Held, trail: { Vector3 }, here: Vector3, ahead: Vector3)
	local path = Body.ground(trail, here, ahead, held)
	table.clear(trail)
	for i, p in path do
		trail[i] = p
	end
	held.coil = 0
	held.plain = 0
end

-- The whip under way: where the tail lifts (on the sand), the fan's start
-- (a bearing) and which way round it lashes (WhipAt, WhipFrom, WhipSpin).
export type Whip = { at: Vector3, from: number, spin: number }

-- One step toward `shape`: body slides between the coil and the neck, the
-- coil winds up (a state that doesn't want it lays it into the trail
-- first: bake), the S deepens as it slows, the tail rises or lies down.
-- The gatling's and the storm's aim reach round the coil, so until it
-- has formed (AIM_COILED) the gun waits up like a rattle (they often start
-- stretched out: the end of the body whirls round the boss as it winds up),
-- and it is never more raised than the coil is formed. The coil turns
-- after the heading `yaw`.
function Body.ease(held: Held, shape: Shape, yaw: number, dt: number)
	held.neck = approach(held.neck, shape.neck, shape.neckRate, dt)
	local w = Body.WEAVE
	local still = 1 - math.clamp(held.speed / (w.fast * S), 0, 1)
	held.alpha = approach(held.alpha, w.moving + (w.still - w.moving) * still, w.rate, dt)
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
	local round = tail == "aim" or tail == "spray"
	if round and held.coil < Body.AIM_COILED then
		tail, round = "rest", false
	end
	local spec = Body.TAILS[tail]
	if spec then
		held.tailLen = approach(held.tailLen, spec.length, 6, dt)
		held.tailBend = approach(held.tailBend, spec.bend, 6, dt)
	end
	local lift = approach(held.tailLift, if spec then 1 else 0, if round then 12 elseif tail == "whip" then 10 else 5, dt)
	if round and lift > held.coil then
		-- Never more raised than the coil is formed; raised further while it
		-- waited (the rattle), it is let down to it quickly (at once, the
		-- tail dropped 0.3 of the way as the gun swung round).
		lift = if held.tailLift > held.coil then approach(held.tailLift, held.coil, 12, dt) else held.coil
	end
	held.tailLift = lift
	held.tail = tail

	local most = Body.COIL_FOLLOW * dt
	held.coilYaw += math.clamp(wrapAngle(yaw - held.coilYaw), -most, most)
end

-- The ground the body lies on, from the root, a point every PATH_STEP
-- studs of body: its trail in the S curled into the coil as far as it is
-- wound. `here`: the ground under the root; `ahead`: the body's heading.
function Body.ground(trail: { Vector3 }, here: Vector3, ahead: Vector3, held: Held): { Vector3 }
	local woven = Body.weave(trail, held.phase, ahead, held.alpha, held.plain)
	return Body.curl(woven, here, held.coilYaw, held.coil, math.atan2(-ahead.X, -ahead.Z))
end

-- The body's line where the neck leaves the ground (up or down it in the
-- dive's arc).
function Body.neckAlong(path: { Vector3 }, ahead: Vector3): Vector3
	local along = Body.at(path, 0) - Body.at(path, 0.5)
	return if along.Magnitude > 1e-4 then along.Unit else ahead
end

-- Steering ------------------------------------------------------------------------

-- The way nearest `want` (flat, unit) its head can slither from `head` (on
-- the ground) without running into its own body: each way is tried out
-- `reach` studs and must keep `clear` studs off the body laid on `path`
-- (Body.ground) from `skip` studs (scale 1) behind the root on, and stay
-- inside `radius` of `centre`. None clear: the one that keeps furthest off.
-- (Round a circle of its target, its 115 studs of body ran through itself:
-- user, 2026-12-03, "the snake also slithering clips through its own tail".)
local STEER_TRIES = { 0, 0.35, -0.35, 0.7, -0.7, 1.05, -1.05, 1.4, -1.4, 1.8, -1.8, 2.3, -2.3 }
function Body.clearHeading(path: { Vector3 }, head: Vector3, want: Vector3, clear: number, reach: number, skip: number, centre: Vector3, radius: number): Vector3
	local body: { Vector3 } = {}
	local d = skip
	while d <= N * CHORD do
		table.insert(body, Body.at(path, d))
		d += 1.5
	end
	local best, bestRoom = want, -math.huge
	for _, turn in STEER_TRIES do
		local c, sn = math.cos(turn), math.sin(turn)
		local dir = Vector3.new(want.X * c + want.Z * sn, 0, want.Z * c - want.X * sn)
		local room = math.huge
		local step = 3
		while step <= reach do
			local p = head + dir * step
			-- outside the circle counts as no room
			room = math.min(room, radius - Vector3.new(p.X - centre.X, 0, p.Z - centre.Z).Magnitude + clear)
			for _, q in body do
				room = math.min(room, Vector3.new(p.X - q.X, 0, p.Z - q.Z).Magnitude)
			end
			step += 3
		end
		if room >= clear then
			return dir
		end
		if room > bestRoom then
			best, bestRoom = dir, room
		end
	end
	return best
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
-- standing to another now and then, as when the coil turns under it:
-- devices glide through that, Look.)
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
-- the body there, from TAIL_LINE studs of body (scale 1) either side.
Body.TAIL_LINE = 2.5
function Body.tailBase(held: Held, path: { Vector3 }, ahead: Vector3): (Vector3, Vector3)
	local d0 = N * CHORD - held.tailLen - held.neck
	local k = math.clamp(N - math.round(held.tailLen), 1, N)
	local at = Body.at(path, d0) + UP * (RADIUS[k] * Body.BELLY * S)
	local line = Body.TAIL_LINE
	return at, Trail.flatUnit(Body.at(path, d0 + line) - Body.at(path, math.max(d0 - line, 0)), -ahead)
end

-- Where the tail holds the gun's back held as `tail`, and the way the gun
-- points, from where the tail leaves the ground (`baseAt`, on along
-- `onward`: tailBase): over its back at SnakeBoss.gunBase in the gatling
-- and High Noon's draw, arched high over its body at sprayBase in the storm
-- (aimed wherever it aims: holdGun); lashing round where the tail lifts in
-- the whip (`whip`, `t` seconds in: SnakeBoss.whipAt, whipLift; the gun
-- trailing the lash); up at the end of the body in the Sidewinder (aimed
-- in: holdGun); otherwise upright at the end of the body like a raised
-- rattle. `here`: the ground under the root; `yaw`: the body's heading
-- (unused since the storm's gun stopped lying at the coil's rim).
function Body.hold(tail: string, baseAt: Vector3, onward: Vector3, here: Vector3, rootCFrame: CFrame, yaw: number, whip: Whip?, t: number): (Vector3, Vector3)
	if tail == "aim" then
		return SnakeBoss.gunBase(rootCFrame), Trail.flatUnit(rootCFrame.LookVector, onward)
	elseif tail == "spray" then
		return SnakeBoss.sprayBase(rootCFrame), Trail.flatUnit(rootCFrame.LookVector, onward)
	elseif tail == "whip" and whip then
		local w = SnakeBoss.WHIP
		local p = math.clamp((t - w.windup) / w.swing, 0, 1)
		local bearing = whip.from + whip.spin * w.arc * SnakeBoss.whipAt(t)
		local trailing = SnakeBoss.dirOf(bearing - whip.spin * 0.5 * math.sin(math.pi * p))
		return whip.at + SnakeBoss.dirOf(bearing) * (w.length * w.out * S) + UP * SnakeBoss.whipLift(t), trailing
	elseif tail == "rake" then
		local f = SnakeBoss.STRAFE
		return baseAt + onward * (f.ahead * S) + UP * (f.rise * S), onward
	end
	local spec = Body.TAILS[tail] or Body.TAILS.rest
	return baseAt + onward * ((spec.ahead or 0) * S) + UP * ((spec.rise or 0) * S), UP
end

-- `hold` brought within the tail's reach of `baseAt` (a hold worked out
-- from where the tail will lift can be further off than the tail reaches
-- from where it lifts now). The gatling's is left alone: bullets leave
-- from there.
function Body.reach(baseAt: Vector3, hold: Vector3, tailLen: number): Vector3
	local reach = hold - baseAt
	local most = tailLen * CHORD * S * 0.97
	return if reach.Magnitude > most then baseAt + reach.Unit * most else hold
end

-- One step of where the tail holds the gun (held.tail): eased toward hold
-- in the frame of the body where the tail leaves the ground (turned to face
-- on along it), so the gun keeps up as the boss rushes, the coil turns or
-- lets out body and the S slides by (eased in the world, a charge stretched
-- the tail to three times its length and a turning coil squashed it to a
-- fold); exact HOLD_CATCH after `catchFrom` (SnakeBoss.holdCatchFrom: the
-- gatling's raise, by its first shot, as bullets leave from
-- SnakeBoss.gunBase; the storm's at sprayBase; High Noon's draw; the
-- whip's lash), closing on it faster and faster from where it was (exact
-- at once, the gun leapt 3.4 studs). Devices ease it on the body they draw
-- (adding `nudge`: the rattle, the recoil) and the server on its own,
-- every step the tail is raised, so the hitbox holds the gun devices draw.
-- `aim`: where the gatling (the storm, High Noon, the Sidewinder) aims.
-- Returns where the tail leaves the ground and the way on along the body
-- there (tailBase).
function Body.holdGun(held: Held, path: { Vector3 }, ahead: Vector3, here: Vector3, rootCFrame: CFrame, yaw: number, whip: Whip?, t: number, aim: Vector3?, dt: number, catchFrom: number?, nudge: Vector3?): (Vector3, Vector3)
	local tail = held.tail
	local baseAt, onward = Body.tailBase(held, path, ahead)
	local at, dir = Body.hold(tail, baseAt, onward, here, rootCFrame, yaw, whip, t)
	if (tail == "aim" or tail == "spray" or tail == "rake") and aim and (aim - at).Magnitude > 1 then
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
	local caught = catchFrom and (tail == "aim" or tail == "spray" or tail == "whip")
	local blend = if caught then catch(if tail == "whip" then 10 else 16, catchFrom :: number) else 1 - math.exp(-7 * dt)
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
-- within it (reach); the gatling's and the storm's are left alone.
function Body.placeHold(held: Held, baseAt: Vector3, onward: Vector3): (Vector3, Vector3, Vector3)
	local turn = CFrame.Angles(0, math.atan2(onward.X, onward.Z), 0)
	local hold = baseAt + turn:VectorToWorldSpace(held.holdAt or Vector3.zero)
	if held.tail ~= "aim" and held.tail ~= "spray" then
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
Body.BODY_BOXES = 10 -- the body lies in deep curves: a box takes a fifth of a wave
Body.TAIL_BOXES = 2 -- the raised tail runs up to 12 studs round a curve: one box round it all was mostly empty
Body.BOX_MARGIN = 1.8 -- studs added across and along the body's boxes (a device's body bends a little off its path: Look's relax; its S closes on the server's Weave)
Body.GUN_RADIUS = 1.4 -- studs at game size: the gun's thickness either side of its line
Body.GUN_SLACK = 4.5 -- studs at game size the tail's box grows by on each side while devices let the gun bend with the tail (gunFree): it was drawn up to 3.9 off the line the boxes take ...
Body.SLACK_TAIL = 6.5 -- ... with this much tail raised; a longer tail swings the gun further off it, so the slack grows with it
Body.HEAD_BOX = Vector3.new(6, 5.6, 8.5)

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
-- (Shape.pose), the whip under way (`whip`), `t` seconds into the state,
-- the gun aimed at `aim`.
function Body.boxes(rootCFrame: CFrame, trail: { Vector3 }, held: Held, yaw: number, pose: SnakeBoss.Pose, whip: Whip?, t: number, aim: Vector3?): { Box }
	local base = CFrame.new(SnakeBoss.base(rootCFrame).Position) * CFrame.Angles(0, yaw, 0)
	local here, ahead, side = base.Position, base.LookVector, base.RightVector
	local paths: { { Vector3 } } = { Body.ground(trail, here, ahead, held) }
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
			hold, holdDir = Body.hold(held.tail, baseAt, onward, here, rootCFrame, yaw, whip, t)
			if (held.tail == "aim" or held.tail == "spray" or held.tail == "rake") and aim and (aim - hold).Magnitude > 1 then
				holdDir = (aim - hold).Unit
			end
			if held.tail ~= "aim" and held.tail ~= "spray" then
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
		table.insert(list, cover(points, points[#points] - points[1], side, tailR, 1 + 2 * slack + (spec.pad or 0), rootCFrame))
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
