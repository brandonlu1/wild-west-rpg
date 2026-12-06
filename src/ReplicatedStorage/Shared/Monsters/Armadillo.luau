--!strict
--[[
	Armadillo: Ironsides, the third boss (user, 2026-12-04: "a giant
	armadillo monster. it will have a really hard shell ... a rolling charge,
	and jump pound (in ball, like a cannon ball), maybe it holds a cannon?
	and it will also have a defensive curl"). A reared, hunched starsteel
	beast in a battered hat and spiked boots, a fort's cannon clamped under
	its right arm (tools/monsters/armadillo.py).

	Shared by the server (Server Npc/Armadillo: what hits) and devices
	(Client ArmadilloRenderer: what it looks like). Positions are in the BASE
	frame: the ground under the root, facing where the root faces (-Z ahead,
	+X its right), at game size (Tables.ArmadilloMesh is at scale 1, drawn
	SCALE times bigger).

	States (`State`; `StateAt` = workspace:GetServerTimeNow() when it began):
	  idle     stands in its arena facing the way players come, smoking
	  taunt    a player came in: rears back and roars
	  walk     closes in on its target between moves
	  combo    its claws at whoever is close in front, a string of strikes
	           (ComboHits, ComboHold): a rake, a backhand as it steps in,
	           and sometimes an overhead slam held a beat before it falls
	  rage     at half health: it rears and roars, a blast throwing everyone
	           back, and fights on enraged (phase two)
	  lunge    springs at a target a little way off and rakes its claws as
	           it lands (LungeTo: where it lands)
	  sweep    spins round once, its spiked tail swinging through whoever is
	           close about it (a ring)
	  cannon   loads a ball by hand (off the bandolier, down the muzzle,
	           punched home), levels the cannon onto its target and fires it
	           straight, like a bullet: Shot{i} = where it aims, ShotAt{i} =
	           when it fired, ShotHit{i} / ShotHitAt{i} = where and when the
	           ball burst
	  roll     curls into the ball, revs in place and rolls at its target,
	           steering after them and bouncing off the rim (Bounces,
	           BounceAt); the last rim it meets it smashes into
	  crash    thrown back off the posts it smashed into, still a ball
	  dazed    out of the ball it reels, then drops onto its rump and sits
	           seeing stars, its belly open; it shakes its head clear and
	           pushes itself back up
	  hurl     hoists the cannon over its shoulder and throws it, tumbling,
	           at its target (HurlTo); it lies where it lands (CannonAt) and
	           Ironsides fights bare-handed (Armed false) ...
	  pickup   ... until it goes back for it, stoops, and clamps it under its
	           arm again (not in phase two: there it fights on bare-handed)
	  pound    curled, it leaps onto its target and slams down: PoundAt (the
	           circle), PoundFrom, Hop (which leap), HopAt (its takeoff)
	  curl     curled tight against fire, then springs open with a shockwave
	  stagger  a crystal broke and it reels out of whatever it was doing
	  uncurl   opens back out of the ball
	  down     knocked out; gone: away until it respawns

	Armour (armorOf): the shell turns most of a shot, the face, belly and
	limbs don't; dazed, its belly takes double. The starsteel crystals
	on its shell are weak points (as the design doc's bosses): each breaks
	after CRYSTAL.health of damage (CrystalBroken{i}), staggers it, and
	cracks the shell a little more for the rest of that fight.

	Made for a group of three, like Old Rattlebarrel (GROUP).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArmadilloMesh = require(ReplicatedStorage.Shared.Tables.ArmadilloMesh)

local Armadillo = {}

local MESH = ArmadilloMesh :: any

Armadillo.TAG = "Armadillo"
Armadillo.NPC_TYPE = "Armadillo" -- its row in Tables.NpcTypes
Armadillo.SCALE = 1 -- the Blender body is drawn this many times bigger

local S = Armadillo.SCALE

Armadillo.HULL = Vector3.new(8, 6, 8)
Armadillo.HIP_HEIGHT = 0.2
Armadillo.ROOT_Y = Armadillo.HIP_HEIGHT + Armadillo.HULL.Y / 2 -- the root's height above the ground
Armadillo.HEIGHT = MESH.height * S -- the top of its hat, standing
Armadillo.BAR_HEIGHT = Armadillo.HEIGHT + 2 - Armadillo.ROOT_Y -- the overhead bar's anchor above the root
Armadillo.BALL_RADIUS = MESH.ballRadius * S
Armadillo.MUZZLE = (MESH.muzzle :: Vector3) * S -- the cannon's mouth at rest, in the base frame
-- The ball sits on the ground right under the root (the renderer centres
-- the mesh's ball there), so the server can roll the root.
Armadillo.BALL_CENTRE = Vector3.new(0, Armadillo.BALL_RADIUS, 0)

-- Temporary sand, 600 studs straight ahead of the spawn: flat ground clear
-- of the other bosses (user, 2026-12-04: "its okay to keep a temporary
-- arena for it for now").
Armadillo.ARENA = {
	offset = Vector3.new(0, 0, -600), -- the middle, in the SpawnLocation's frame
	radius = 56, -- the sand; the posts stand round it
	aggro = 50, -- a living player this close to the middle wakes it
	leash = 80, -- it lets go of a player this far out
	calm = 8, -- seconds with nobody to fight before it heals and goes back
	respawn = 60, -- seconds gone after it is knocked out
	downFor = 3,
}
-- The ball's middle stays this far from the arena's middle: there it hits the posts.
Armadillo.RIM = Armadillo.ARENA.radius - Armadillo.BALL_RADIUS

Armadillo.TAUNT = { duration = 2.4 }

Armadillo.WALK = {
	close = 18, -- studs off its target it stops
	slack = 6, -- it sets off again once they are this much further
	speed = 11, -- studs a second (a player walks at 6 and sprints at 18)
	speedEnraged = 14,
	hurry = 17, -- when its target is hurryFrom or further off
	hurryFrom = 34,
	turn = 2.6, -- radians a second
	turnFast = 5,
	gap = { 0.9, 1.6 }, -- seconds between moves
	gapEnraged = { 0.4, 0.9 },
}

-- Its claws, in strings like a final boss's (user, 2026-12-05: "make the
-- attacks feel like a final boss from elden ring"): it tracks its target
-- until just before each strike and then commits, the last strike can be
-- held a varying beat to catch an early dodge, and it stands open after.
Armadillo.COMBO = {
	range = 12, -- studs: a target this close and in front draws a combo
	reach = 14, -- the rake and the backhand: a fan this far ...
	arc = math.rad(150), -- ... and this wide
	windup = 0.55, -- seconds to the first strike
	gap = 0.5, -- seconds from the rake to the backhand
	track = 0.22, -- it stops turning this long before each strike
	warn = 0.32, -- each strike's warning shows this long before it
	step = 3, -- studs it steps in with the backhand
	raise = 0.5, -- the slam: claws raised overhead after the backhand ...
	hold = { 0.15, 0.6 }, -- ... held this long (random) before they fall
	holdEnraged = { 0.35, 1.0 },
	slamReach = 17, -- studs the slam reaches ahead, a strip this wide
	slamWidth = 6,
	damage = 22,
	slamDamage = 36,
	throw = 50, -- studs a second, flat (Movement.Knock)
	slamThrow = 75,
	slamChance = 0.4, -- of ending on the slam (always when enraged)
	recover = 0.9, -- stood open after the last strike
}

-- Phase two, at half health: a roar and a blast that throws everyone back.
Armadillo.RAGE = {
	duration = 2.6,
	blast = 0.9, -- seconds into the roar the blast goes out
	radius = 22,
	damage = 12,
	throw = 95,
}

-- Melee for a target a little way off (user, 2026-12-05: "no leap, no melee
-- attack, no slashing attacks"): it springs at them and rakes as it lands.
Armadillo.LUNGE = {
	minRange = 9, -- studs: a target this far off ...
	maxRange = 26, -- ... to this far draws a lunge
	windup = 0.5, -- crouched, the strip warns where it lands (locked at `lock`)
	lock = 0.15, -- seconds before the leap the landing stops following its target
	leap = 0.35,
	hop = 2.5, -- studs high
	reach = 18, -- studs at most it springs
	stopShort = 4, -- studs short of its target it lands
	rake = 12, -- studs its claws reach from where it lands, in a fan ...
	arc = math.rad(130),
	damage = 26,
	throw = 55,
	recover = 0.7,
}

-- Whoever gets beside or behind it: it spins round once with its spiked tail out.
Armadillo.SWEEP = {
	range = 13, -- studs: anyone this close and not in front draws a sweep
	windup = 0.55, -- the ring warns
	spin = 0.45, -- once round
	radius = 15,
	damage = 22,
	throw = 60,
	recover = 0.5,
}

-- A muzzle-loader: each shot is loaded by hand (user, 2026-12-04: "make an
-- animation for the boss loading the cannon with a cannon ball, and then
-- another one of it firing"): a ball off the bandolier, the muzzle tipped
-- up, the ball dropped in and punched down; then it levels the cannon onto
-- its target with the fuse fizzing, braces, and fires.
Armadillo.CANNON = {
	load = 1.5, -- seconds loading each ball
	loadQuick = 0.9, -- the same in a hurry, for the enraged volley
	aim = 0.7, -- then levelling it onto its target, the fuse fizzing, until it fires
	lock = 0.3, -- the aim line stops following its target this long before each shot
	shots = 1,
	shotsEnraged = 3,
	-- Fired straight, like a bullet (user, 2026-12-05: "the cannon should be
	-- moving straight, instead of a lob ... like a bullet but a cannon").
	speed = 130, -- studs a second
	range = 150, -- studs it flies before it is spent
	hitRadius = 2.5, -- studs from its path a player is struck
	damage = 34, -- on whoever it strikes ...
	throw = 85, -- ... thrown along its way (studs a second)
	splash = 7, -- studs round where it bursts others are hurt
	splashDamage = 14,
	splashThrow = 45,
	after = 0.9, -- seconds after the last shot before it moves again
	minRange = 14, -- studs: closer than this it never picks the cannon
	recoil = 1.6, -- studs the body kicks back as each shot fires (drawn, on top of `knock`)
	knock = 3.5, -- studs each shot shoves it back along the ground
	knockTime = 0.25, -- seconds the shove takes
}
Armadillo.MAX_SHOTS = Armadillo.CANNON.shotsEnraged

Armadillo.ROLL = {
	curl = 0.55, -- into the ball
	rev = 0.85, -- spinning in place, aimed (the strip warns)
	lock = 0.25, -- it stops turning this long before it goes
	speed = 44,
	speedEnraged = 52,
	accel = 0.45, -- seconds to full speed
	steer = 0.8, -- radians a second after its target while they are ahead
	steerEnraged = 1.25,
	ahead = 0.2, -- cos: further round than this and it stops steering
	rush = 4.5, -- seconds at most before it skids to a stop
	skid = 0.7,
	bounces = 1, -- rims it bounces off before the one it smashes into
	bouncesEnraged = 2,
	damage = 30,
	throw = 75,
	minRange = 16,
}

-- Smashing into the posts throws it back and leaves it dazed on its feet
-- (user, 2026-12-05: "when he hits a wall from rolling, he should be
-- knocked back and physically dazed"): the opening, its belly bare.
Armadillo.CRASH = {
	duration = 0.7, -- thrown back off the posts, still a ball
	back = 9, -- studs
	hop = 3, -- studs high at the top of its bounce
}

-- User, 2026-12-05: "i would like him to be sitting down after he gets dizzy".
Armadillo.DAZED = {
	duration = 4.6, -- out of the ball, reeling, sitting dazed, the head shake, up again
	open = 0.6, -- unrolling out of the ball
	reel = 0.9, -- staggering on its feet before it sits
	sit = 0.3, -- dropping onto its rump
	shake = 0.7, -- shaking its head clear, still sitting ...
	rise = 0.6, -- ... then pushing itself back up
	drop = 3.3, -- studs its body drops as it sits, onto the back of its shell (its hitboxes go too)
	back = 0.8, -- studs it sits back
}

-- It throws the cannon itself (user, 2026-12-05: "its also fine if he has a
-- move where he throws the cannon itself, and there is a section or moveset
-- and animations where he is completely melee without the cannon").
Armadillo.HURL = {
	windup = 1.0, -- hoisting it over its shoulder; the circle follows its target until `lock`
	lock = 0.3,
	flight = 0.9, -- seconds tumbling through the air ...
	peak = 12, -- ... this high
	radius = 9, -- where it lands
	damage = 38,
	throw = 70,
	recover = 0.7,
	minRange = 14,
	maxRange = 50,
}

Armadillo.PICKUP = {
	duration = 1.3, -- stooping, grabbing, clamping it back under its arm
	grab = 0.55, -- it has it from here
	reach = 6, -- studs from the cannon it stops to pick it up
	after = 14, -- seconds bare-handed (phase one) before it goes back for it
}


Armadillo.POUND = {
	curl = 0.5,
	aim = 0.55, -- crouched on the ground, the circle following its target ...
	flight = 1.0, -- ... then the leap; the circle locks at takeoff
	peak = 24, -- studs at the top of the arc
	radius = 13,
	damage = 34,
	throw = 60,
	hops = 1,
	hopsEnraged = 3,
	rest = 0.9, -- curled after the last landing
	minRange = 8,
}

Armadillo.CURL = {
	tuck = 0.45,
	hold = 3.2,
	open = 0.45, -- springing open, the shockwave going out
	warn = 1.0, -- the burst's circle shows this long before it
	radius = 15,
	damage = 20,
	throw = 55,
	trigger = 0.07, -- share of its most health taken within `window` seconds that makes it curl
	window = 3,
	crowd = 2, -- or this many players within crowdRange
	crowdRange = 12,
	cooldown = 14,
}

Armadillo.UNCURL = { duration = 0.6 }
Armadillo.STAGGER = { duration = 1.4 }

-- Shares of a shot's damage it takes, by hitbox (armorOf).
Armadillo.ARMOR = {
	shell = 0.1,
	perCrystal = 0.05, -- more for each crystal broken this fight
	curled = 0.5, -- times the shell's, while curled up against fire
	belly = 1,
	dazedBelly = 2,
	head = 1, -- (the gun's headshot bonus still applies)
	limb = 0.75,
	tail = 0.4,
	crystal = 1.5,
}

Armadillo.CRYSTAL = {
	health = 0.035, -- share of its most health each crystal takes before it breaks
}

Armadillo.ENRAGED = 0.5 -- share of its health left when it gets angrier

Armadillo.GROUP = {
	health = { 0.6, 0.8, 1.0, 1.2 }, -- shares of NpcTypes' health for 1, 2, 3 and 4 players ...
	more = 0.15, -- ... and this much more for each past that
}

function Armadillo.healthShare(players: number): number
	local g = Armadillo.GROUP
	players = math.max(players, 1)
	if players <= #g.health then
		return g.health[players]
	end
	return g.health[#g.health] + (players - #g.health) * g.more
end

-- Timings ---------------------------------------------------------------------------

local C = Armadillo.CANNON
local R = Armadillo.ROLL
local DZ = Armadillo.DAZED
local LG = Armadillo.LUNGE
local P = Armadillo.POUND
local CU = Armadillo.CURL

local function smoothstep(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

function Armadillo.shots(enraged: boolean): number
	return if enraged then C.shotsEnraged else C.shots
end

-- Seconds loading each ball, in a move of `count` shots (a volley loads quicker).
function Armadillo.loadTime(count: number): number
	return if count > 1 then C.loadQuick else C.load
end

-- Seconds each shot takes, loading and aiming.
function Armadillo.shotCycle(count: number): number
	return Armadillo.loadTime(count) + C.aim
end

-- Seconds into the cannon move that loading shot `i` begins, and that it leaves the muzzle.
function Armadillo.loadAt(i: number, count: number): number
	return (i - 1) * Armadillo.shotCycle(count)
end

function Armadillo.shotFire(i: number, count: number): number
	return i * Armadillo.shotCycle(count)
end

function Armadillo.cannonDone(count: number): number
	return Armadillo.shotFire(count, count) + C.after
end

function Armadillo.hops(enraged: boolean): number
	return if enraged then P.hopsEnraged else P.hops
end

-- Seconds into the pound that leap `k` leaves the ground, and lands.
function Armadillo.hopTakeoff(k: number): number
	return P.curl + (k - 1) * (P.aim + P.flight) + P.aim
end

function Armadillo.hopLand(k: number): number
	return Armadillo.hopTakeoff(k) + P.flight
end

function Armadillo.poundDone(hops: number): number
	return Armadillo.hopLand(hops) + P.rest
end

-- The leap that is under way (or about to be) `t` seconds into the pound.
function Armadillo.hopAt(t: number): number
	return math.max(1, math.floor((t - P.curl) / (P.aim + P.flight)) + 1)
end

function Armadillo.curlBurst(): number
	return CU.tuck + CU.hold
end

function Armadillo.curlDone(): number
	return Armadillo.curlBurst() + CU.open
end

function Armadillo.rollGo(): number
	return R.curl + R.rev
end

-- How far into the ball it is (0 standing, 1 a ball), `t` seconds into `state`.
function Armadillo.ballShare(state: string, t: number): number
	if state == "roll" then
		return smoothstep(t / R.curl)
	elseif state == "pound" then
		return smoothstep(t / P.curl)
	elseif state == "curl" then
		if t < CU.tuck then
			return smoothstep(t / CU.tuck)
		end
		return 1 - smoothstep((t - Armadillo.curlBurst()) / CU.open)
	elseif state == "uncurl" then
		return 1 - smoothstep(t / Armadillo.UNCURL.duration)
	elseif state == "crash" then
		return 1
	elseif state == "dazed" then
		return 1 - smoothstep(t / DZ.open)
	end
	return 0
end

function Armadillo.isBall(state: string, t: number): boolean
	return Armadillo.ballShare(state, t) >= 0.5
end

-- 0..1 how hard it reels while dazed (out of the ball, until the head shake).
function Armadillo.dazedReel(state: string, t: number): number
	if state ~= "dazed" then
		return 0
	end
	local shakeFrom = DZ.duration - DZ.rise - DZ.shake
	return smoothstep((t - DZ.open) / 0.3) * (1 - smoothstep((t - shakeFrom) / 0.2))
end

-- 0..1 how far down onto its rump it is while dazed: it drops faster and
-- faster and hits the sand at full speed (the thud), then later rises.
function Armadillo.sitShare(state: string, t: number): number
	if state ~= "dazed" then
		return 0
	end
	local sitFrom = DZ.open + DZ.reel
	local riseFrom = DZ.duration - DZ.rise
	if t >= riseFrom then
		return 1 - smoothstep((t - riseFrom) / DZ.rise)
	end
	local u = math.clamp((t - sitFrom) / DZ.sit, 0, 1)
	return u * u
end

-- 0..1 how hard it is shaking its head clear, sitting, near the end of being dazed.
function Armadillo.headShake(state: string, t: number): number
	if state ~= "dazed" then
		return 0
	end
	local into = t - (DZ.duration - DZ.rise - DZ.shake)
	return if into > 0 and into < DZ.shake then 1 - into / DZ.shake else 0
end

function Armadillo.hurlDone(): number
	return Armadillo.HURL.windup + Armadillo.HURL.flight + Armadillo.HURL.recover
end

-- Thrown back off the posts: from where it struck along `away` (flat, unit), `u` (0..1) of the way.
function Armadillo.crashAt(from: Vector3, away: Vector3, u: number): Vector3
	local out = 1 - (1 - u) * (1 - u) -- fast off the posts, slowing
	return from + away * (Armadillo.CRASH.back * out) + Vector3.new(0, 4 * Armadillo.CRASH.hop * u * (1 - u), 0)
end

-- When each of a combo's strikes lands: the rake, the backhand, and the
-- slam if it has three (held `hold` seconds at the top).
function Armadillo.comboHits(count: number, hold: number): { number }
	local CO = Armadillo.COMBO
	local times = { CO.windup, CO.windup + CO.gap }
	if count >= 3 then
		table.insert(times, times[2] + CO.raise + hold)
	end
	return times
end

function Armadillo.comboDone(count: number, hold: number): number
	local times = Armadillo.comboHits(count, hold)
	return times[#times] + Armadillo.COMBO.recover
end

function Armadillo.lungeDone(): number
	return LG.windup + LG.leap + LG.recover
end

function Armadillo.sweepDone(): number
	return Armadillo.SWEEP.windup + Armadillo.SWEEP.spin + Armadillo.SWEEP.recover
end

-- A lobbed flight from `from` to `to`, `u` (0..1) of the way, `peak` studs over the straight line.
function Armadillo.lob(from: Vector3, to: Vector3, u: number, peak: number): Vector3
	return from:Lerp(to, u) + Vector3.new(0, 4 * peak * u * (1 - u), 0)
end

-- The ball tumbles forward once over each leap (base frame, about its middle).
function Armadillo.poundSpin(t: number): CFrame
	local k = Armadillo.hopAt(t)
	local u = math.clamp((t - Armadillo.hopTakeoff(k)) / P.flight, 0, 1)
	return CFrame.Angles(-2 * math.pi * smoothstep(u), 0, 0)
end

-- Armour ------------------------------------------------------------------------------

export type Form = {
	ball: boolean,
	dazed: boolean, -- reeling after smashing into the posts: its belly bare
	sitting: number, -- 0..1 down on its rump (dazed): its hitboxes drop with it
	curled: boolean, -- curled up against fire (the curl move, before it springs open)
}

function Armadillo.formOf(state: string, t: number): Form
	local ball = Armadillo.isBall(state, t)
	return {
		ball = ball,
		dazed = state == "dazed" and not ball,
		sitting = Armadillo.sitShare(state, t),
		curled = state == "curl" and t < Armadillo.curlBurst(),
	}
end

-- The share of a hit's damage it takes on hitbox `zone`.
function Armadillo.armorOf(zone: string, form: Form, broken: number): number
	local A = Armadillo.ARMOR
	if string.sub(zone, 1, 7) == "Crystal" then
		return A.crystal
	elseif zone == "Shell" then
		local share = A.shell + A.perCrystal * broken
		return if form.curled then share * A.curled else share
	elseif zone == "Belly" then
		return if form.dazed then A.dazedBelly else A.belly
	elseif zone == "Head" then
		return A.head
	elseif zone == "Tail" then
		return A.tail
	end
	return A.limb
end

-- Hitboxes ----------------------------------------------------------------------------

export type Box = { name: string, size: Vector3, offset: CFrame, round: boolean, live: boolean }

local BODY_BOXES = { "Shell", "Belly", "Head", "ArmL", "ArmR", "LegL", "LegR", "Tail" }
-- The soft parts and crystals sit partly inside the shell's box: a shot that
-- meets the shell's box still finds them just behind it (Entities weakPointAlong).
local WEAK = { Belly = true, Head = true }
local ROOT_TO_BASE = CFrame.new(0, -Armadillo.ROOT_Y, 0)
local TUCKED = Vector3.new(0.5, 0.5, 0.5) -- a box that isn't live, out of the way in the ball's middle

local function scaled(frame: CFrame): CFrame
	return CFrame.new(frame.Position * S) * frame.Rotation
end

Armadillo.CRYSTALS = #MESH.crystals

local crystalStand: { Vector3 } = {}
local crystalBall: { Vector3 } = {} -- from the ball's middle, curled as the mesh
for i, crystal in MESH.crystals do
	crystalStand[i] = (crystal.stand :: Vector3) * S
	crystalBall[i] = ((crystal.ball :: Vector3) - (MESH.ballCentre :: Vector3)) * S
end

local function crystalSize(i: number): Vector3
	return Vector3.one * (MESH.crystals[i].radius * 2 * S)
end

-- Entities order, standing: the body's boxes, then Crystal1.. (for Entities.add).
Armadillo.HITBOXES = {} :: { { name: string, size: Vector3, offset: CFrame, weak: boolean } }
for _, name in BODY_BOXES do
	local box = MESH.hitboxes[name]
	table.insert(Armadillo.HITBOXES, { name = name, size = (box.size :: Vector3) * S, offset = ROOT_TO_BASE * scaled(box.cframe), weak = WEAK[name] == true })
end
for i = 1, Armadillo.CRYSTALS do
	table.insert(Armadillo.HITBOXES, { name = "Crystal" .. i, size = crystalSize(i), offset = ROOT_TO_BASE * CFrame.new(crystalStand[i]), weak = true })
end

-- Where each hitbox is (from the root), in HITBOXES order. `spin`: how the
-- ball is turned about its middle (nil: rolling too fast to aim at, so its
-- crystals can't be hit); `broken[i]`: crystal i is gone.
function Armadillo.boxes(form: Form, spin: CFrame?, broken: { boolean }): { Box }
	local list: { Box } = {}
	local ballMiddle = ROOT_TO_BASE * CFrame.new(Armadillo.BALL_CENTRE)
	local seat = ROOT_TO_BASE * CFrame.new(0, -DZ.drop * form.sitting, DZ.back * form.sitting)
	for _, name in BODY_BOXES do
		local box = MESH.hitboxes[name]
		if form.ball then
			if name == "Shell" then
				table.insert(list, { name = name, size = Vector3.one * (Armadillo.BALL_RADIUS * 2), offset = ballMiddle, round = true, live = true })
			else
				table.insert(list, { name = name, size = TUCKED, offset = ballMiddle, round = false, live = false })
			end
		else
			table.insert(list, { name = name, size = (box.size :: Vector3) * S, offset = seat * scaled(box.cframe), round = false, live = true })
		end
	end
	for i = 1, Armadillo.CRYSTALS do
		local name = "Crystal" .. i
		local whole = not broken[i]
		if form.ball then
			local offset = if spin then ballMiddle * CFrame.new(spin:VectorToWorldSpace(crystalBall[i])) else ballMiddle
			table.insert(list, { name = name, size = crystalSize(i), offset = offset, round = false, live = whole and spin ~= nil })
		else
			table.insert(list, { name = name, size = crystalSize(i), offset = seat * CFrame.new(crystalStand[i]), round = false, live = whole })
		end
	end
	return list
end

-- The ball's crystals' middles from the ball's middle, curled as the mesh (for drawing).
function Armadillo.crystalInBall(i: number): Vector3
	return crystalBall[i]
end

return Armadillo
