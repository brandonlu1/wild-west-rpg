--!strict
--[[
	SnakeBoss: Old Rattlebarrel, the first boss fight (user, 2026-12-02:
	"could we make our first boss fight? it will be a snake boss ... a snake
	monster with a cowboy hat, and its tail will be a machine gun barrel that
	it will spin. it will have a few signature moves"). An original gunslinger
	rattlesnake: hat, scars, cartridge belts, and a gatling gun for a tail
	that it holds straight up like a rattle and swings over its back to fire
	(model v2, the user's notes on the first preview).

	Shared by the server (Server Npc/SnakeBoss: what hits) and devices (Client
	SnakeBossRenderer: what it looks like), like Shared.Monsters.Snake. Numbers
	here are at game size: the Blender body (Tables.SnakeBossMesh) is at scale
	1 and is drawn SCALE times bigger.

	Positions are in the BASE frame: the ground under the root, facing where
	the root faces (-Z ahead, +X its right). The root is the neck's base.

	In a fight it lies along the path it slithered (Shared SnakeBossTrail) in
	deep S curves, never straight, gathering them tighter when it stops
	(Shared SnakeBossBody's WEAVE; user, 2026-12-02: "it doesn't make sense
	for the snake to just completely straighten"), its front raised in an S,
	the gun held up at the end of its tail like a rattle. It coils to sleep,
	to taunt and for the gun moves that brace on the coil (COILED), and when
	it moves off it slithers out of the coil, the body following the head,
	instead of unrolling to its full length ("i dont really get why the
	snake has to fully extend every time").

	States (`State`; `StateAt` = workspace:GetServerTimeNow() when it began):
	  idle     coiled in the middle of its arena, head up, looking about, the
	           tongue flicking now and then. Nobody is near
	  taunt    a player came in: it rears up high and hisses with its tongue
	           out and wiggling, the gun spinning
	  roam     slithering round its target between moves, body trailing
	           (`Weave`: where along its wave the S is, which devices keep
	           theirs on)
	  gatling  the tail swings the gun from upright over its back and aims it
	           (`AimAt`), spins up, then fires a stream (`Burst` seconds) at where the
	           target WAS a moment ago (GATLING.lag), so a player who keeps
	           moving stays just ahead of it
	  volley   venom: rears back, then spits globs one after another (Glob1..,
	           GlobAt1.. = server time each leaves the mouth). Each lands
	           VOLLEY.flight later on its red disc (splash) and leaves a
	           puddle that burns whoever stands in it, then fades away
	  charge   lowers its head, the raised gun rattling, while a red strip
	           shows the path (ChargeFrom, ChargeTo), then rushes down it:
	           anyone it runs into is hurt and shoved aside
	  whip     a player near its tail: only the end of the tail moves (user,
	           2026-12-02: "for the tail whip it would be kinda small, but
	           like 60% of the body flips"). A red fan grows round where the
	           tail lifts (WhipAt) while the tail draws back to one side of
	           it, then it lashes across the fan (WhipFrom, WhipSpin;
	           WHIP.arc), the gun on its end snapping through last: anyone in
	           the fan and on the ground is hurt and thrown (Movement Knock).
	           Jump it or get out of it
	  storm    Rattle Storm: coils, holds the gun straight up with the
	           barrels spinning, then lays it down at the coil's rim and
	           spins round on the spot like a sprinkler, firing a stream of
	           slow bullets at shin height that sweeps the arena in a spiral
	           (jump the line as it comes round). Enraged, it turns back the
	           other way half way through, so a second spiral crosses the
	           first
	  strafe   Sidewinder Strafe: rattles, then races round the arena's
	           edge, the gun held up at the end of its tail raking bullets
	           in at where the target was a moment ago (AimAt)
	  noon     High Noon: rears up tall in its coil, hat tipped down, the
	           gun holstered (the tail laid down), while a bell tolls three
	           times and rocks rise out of the sand for cover (Rock, in its
	           folder). A trembling red sight line from where the gun will
	           fire follows one player (NoonAt), locks, flashes white, and it
	           draws and fires one huge shot down it (NoonEnd: where it
	           stopped, at a rock or the edge; NoonShot: the StateAt it
	           belongs to). Shooting its head enough before the draw stuns it
	  stunned  dazed, its head down on the sand, for a moment
	  strike   pulls its head back and rattles while a short red strip shows
	           where it will bite (StrikeTo), then darts its head out down it
	           (the body lunging on a few studs for a target further off) and
	           snaps back: anyone the head passes is bitten and shoved back.
	           Quick, and the move it picks most
	  dive     rears up tall while a red circle under the target follows them
	           (DiveAt), then launches head-first in an arc, its body
	           following the arc through the air (its trail), and slams down
	           on the circle: anyone in it is hurt and thrown out of it. A
	           short freeze, a ring of sand, and it slithers on from there
	  down     knocked out;  gone  hidden until it comes back
	Under half health it is `Enraged`: more globs, longer bursts, shorter
	rests between moves.
]]

local SnakeBossMesh = require(script.Parent.Parent.Tables.SnakeBossMesh)
local Trail = require(script.Parent.SnakeBossTrail)

local SnakeBoss = {}

SnakeBoss.TAG = "SnakeBoss"
SnakeBoss.NPC_TYPE = "SnakeBoss" -- its row in Tables.NpcTypes

SnakeBoss.SCALE = 1.8 -- the Blender body is drawn this many times bigger
-- 64 segments: 40 (was 28) so it bends smoothly (user, 2026-12-02: "make the
-- snake longer too please to allow for a more fluid movement"), then longer
-- again ("lets maek the snake even longer too please, this will give us more
-- room to play with": 52), and again ("i say we make hte snake even longer":
-- 64). The head and neck kept their size; the extra length is body and
-- taper, a ring more round the coil each time. How many of them stand up in
-- the neck depends on the pose (Client SnakeBossRenderer).
SnakeBoss.SEGMENTS = 64 -- body segments, neck to tail (SnakeBossMesh.radius gives each one's thickness)
SnakeBoss.CHORD = 1.0 -- studs between spine joints at scale 1
SnakeBoss.RAISE = 12 -- studs of tail (scale 1) that rise out of the coil to hold the gun over its back

SnakeBoss.HULL = Vector3.new(5, 3.2, 8)
SnakeBoss.HIP_HEIGHT = 0.2
SnakeBoss.ROOT_Y = SnakeBoss.HIP_HEIGHT + SnakeBoss.HULL.Y / 2 -- the root's height above the ground
SnakeBoss.BAR_HEIGHT = 14 -- the overhead bar's anchor above the root: clear of the hat and the raised barrel

-- Which states it coils for (devices and the server wind it up alike, and
-- when a state that doesn't want it begins, both lay the coil into the
-- trail where it lies: SnakeBossBody.bake, so it slithers out of it).
-- Otherwise it lies along its trail.
SnakeBoss.COILED = { idle = true, taunt = true, gatling = true, storm = true, noon = true }

function SnakeBoss.coiled(state: string): boolean
	return SnakeBoss.COILED[state] == true
end

-- Head poses (base frame, scale 1): where the back of the head is, which
-- way it looks, and how many studs of body stand in the neck. Devices ease
-- the head toward them (Client SnakeBossRenderer.Look); the server puts the
-- head's hitbox there. The reared ones were laid with snakeboss.py's own
-- spine code and checked for kinks and for the body passing through itself:
-- on the 64-segment coil, relaxed, none bends more than about 33 degrees at
-- a joint. The spit and charge poses stand 8 studs in the neck: with less it
-- could not round the foot of the neck.
export type Pose = { at: Vector3, dir: Vector3, neck: number }
SnakeBoss.NECK = {
	low = 3, -- slithering, lunging, limp
	reared = 8, -- reared out of the coil in a tall S (snakeboss.py NECK_REARED)
	slither = 6, -- reared while slithering: the neck rises from right under the head (with 8, the spare length kinked behind the head)
	ready = 9, -- stretched out and still, the front raised in an S to strike
	rear = 11, -- reared up tall before the dive, nearly straight (a tall S had more neck to shed as it leapt than the body could take back)
	fly = 3.4, -- in the air, the head leading the arc
}
local NECK = SnakeBoss.NECK
SnakeBoss.POSES = {
	calm = { at = Vector3.new(0, 1.25, -2.7), dir = Vector3.new(0, -0.12, -1), neck = NECK.low },
	restUp = { at = Vector3.new(0, 5.0, -2.6), dir = Vector3.new(0, -0.28, -1), neck = NECK.reared }, -- the preview's rest pose
	fight = { at = Vector3.new(0, 4.8, -3.0), dir = Vector3.new(0, -0.3, -1), neck = NECK.reared },
	ready = { at = Vector3.new(0, 5.6, -1.6), dir = Vector3.new(0, -0.3, -1), neck = NECK.ready }, -- stretched out: the S stands over the front of the body
	taunt = { at = Vector3.new(0, 6.0, -2.0), dir = Vector3.new(0, 0.12, -1), neck = NECK.reared },
	gun = { at = Vector3.new(0, 4.6, -3.0), dir = Vector3.new(0, -0.32, -1), neck = NECK.reared }, -- the preview's firing pose
	spitDraw = { at = Vector3.new(0, 6.0, -0.8), dir = Vector3.new(0, 0.35, -1), neck = NECK.reared },
	spitSnap = { at = Vector3.new(0, 4.8, -3.4), dir = Vector3.new(0, -0.3, -1), neck = NECK.reared },
	chargeLow = { at = Vector3.new(0, 3.8, -3.4), dir = Vector3.new(0, -0.5, -1), neck = NECK.reared }, -- head down, about to go
	rush = { at = Vector3.new(0, 1.5, -2.9), dir = Vector3.new(0, -0.05, -1), neck = NECK.low },
	limp = { at = Vector3.new(0, 0.6, -2.8), dir = Vector3.new(0, -0.25, -1), neck = NECK.low },
	strikeDraw = { at = Vector3.new(0, 6.6, 0.6), dir = Vector3.new(0, -0.2, -1), neck = NECK.ready }, -- drawn back over its body, the S wound tight
	strikeOut = { at = Vector3.new(0, 1.6, -8.6), dir = Vector3.new(0, -0.1, -1), neck = NECK.ready }, -- the bite: the neck all but straight
	diveRear = { at = Vector3.new(0, 9.8, 1.8), dir = Vector3.new(0, -0.6, -1), neck = NECK.rear }, -- reared up tall, looking down at the target
	diveSlam = { at = Vector3.new(0, 0.5, -3.6), dir = Vector3.new(0, -0.4, -1), neck = 3.6 }, -- landed, its snout in the sand
	storm = { at = Vector3.new(0, 5.4, -2.2), dir = Vector3.new(0, -0.15, -1), neck = NECK.reared }, -- reared over its coil, spinning
	noonRear = { at = Vector3.new(0, 9.0, 1.0), dir = Vector3.new(0, -1.3, -1), neck = NECK.rear }, -- reared up tall, its head tipped down so the hat's brim hides its eyes
	noonDraw = { at = Vector3.new(0, 9.4, 0.4), dir = Vector3.new(0, -0.22, -1), neck = NECK.rear }, -- the head comes up: it stares down the line
	dazed = { at = Vector3.new(0.9, 0.6, -3.0), dir = Vector3.new(0.35, -0.3, -1), neck = NECK.low }, -- stunned, its head down on the sand
}
SnakeBoss.HEAD_LENGTH = 3.0 -- studs (scale 1) from the back of the head to the snout

local function smoothstep(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

function SnakeBoss.lerpPose(a: Pose, b: Pose, p: number): Pose
	return { at = a.at:Lerp(b.at, p), dir = a.dir:Lerp(b.dir, p), neck = a.neck + (b.neck - a.neck) * p }
end
local lerpPose = SnakeBoss.lerpPose

-- The pose the server puts the head's hitbox in (devices blend and
-- time theirs more finely; the strike and the dive they take as it is).
function SnakeBoss.poseFor(state: string, t: number, alert: boolean): Pose
	local P = SnakeBoss.POSES
	if state == "strike" then
		return SnakeBoss.strikePose(t)
	elseif state == "dive" then
		return SnakeBoss.divePose(t)
	elseif state == "idle" then
		return P.restUp
	elseif state == "roam" then
		return if alert then P.ready else P.calm
	elseif state == "taunt" then
		return P.taunt
	elseif state == "gatling" then
		return P.gun
	elseif state == "volley" then
		return if t < SnakeBoss.globAt(1) then P.spitDraw else P.spitSnap
	elseif state == "charge" then
		return if t < SnakeBoss.CHARGE.windup then P.chargeLow else P.rush
	elseif state == "whip" then
		return P.ready
	elseif state == "storm" then
		return if t < SnakeBoss.STORM.lower then P.taunt else P.storm
	elseif state == "strafe" then
		return if t < SnakeBoss.STRAFE.windup then P.chargeLow else P.rush
	elseif state == "noon" then
		return if t < SnakeBoss.NOON.lock then P.noonRear else P.noonDraw
	elseif state == "stunned" then
		return P.dazed
	elseif state == "down" then
		return P.limp
	end
	return P.fight
end

-- Where the body lies, and the hitboxes on it: Shared SnakeBossBody.

-- Where it lives: a sand circle ahead of the spawn, past the Gunslingers'
-- yard (spawn frame; -Z is ahead). 380 out, past the end of the test street
-- (Workspace.LookTestSet, to about 300 ahead): at 230 its butte and mesas
-- stood in the circle, and the arena was built on top of the butte, out of
-- reach (user, 2026-12-02: "the arena is lifted so i cant get to it").
SnakeBoss.ARENA = {
	offset = Vector3.new(0, 0, -380),
	radius = 50, -- the sand; it stays inside this
	aggro = 46, -- a living player this close to the centre wakes it
	leash = 72, -- it lets go of a player this far from the centre
	calm = 8, -- seconds with nobody to fight before it heals and goes back
	respawn = 60, -- seconds gone after it is knocked out
	downFor = 3,
}

SnakeBoss.TAUNT = {
	duration = 1.9,
}

-- Between moves it slithers round its target, this far off.
SnakeBoss.ROAM = {
	keep = 22,
	step = 0.5, -- radians round that circle ahead it heads for
	flip = 0.12, -- the chance a second it turns back the other way round
	speed = 16,
	wander = 6,
	gap = { 0.9, 1.6 }, -- seconds of slithering between moves
	gapEnraged = { 0.4, 0.9 },
	ready = 0.5, -- the end of that gap it stops and stands ready, its front raised in an S
	readyEnraged = 0.25,
}

-- The tail gun. Bullets are real projectiles (Server Projectiles) that only
-- players' hitboxes stop, aimed at where the target was `lag` seconds ago.
SnakeBoss.GATLING = {
	raise = 0.95, -- the body winds into its coil (from stretched out), then the tail swings the gun round to aim; aimed exactly a little after (SnakeBossBody.HOLD_CATCH) (was 0.75: the coil winds no faster than SnakeBossBody.WIND_SPEED, so from a roam it is wound at 0.8)
	spin = 1.2, -- the barrels spin up; the first shot leaves here (was 1.0)
	burst = 2.6, -- seconds of fire
	burstEnraged = 3.6,
	cool = 0.7, -- spinning down after the last shot
	rate = 12, -- bullets a second
	lag = 0.45,
	spread = 1.4, -- degrees
	minRange = 0,
	maxRange = 95,
	gun = { damage = 6, range = 150, bulletSpeed = 230, bulletDrop = 6, headshot = 1, weight = "Gunshot" },
}

-- The venom volley.
SnakeBoss.VOLLEY = {
	rear = 0.8, -- rears back; the first glob leaves here
	gap = 0.3, -- seconds between globs
	count = 3,
	countEnraged = 5,
	after = 0.7, -- holds the pose after the last glob leaves
	flight = 0.75, -- seconds a glob is in the air
	lead = 0.5, -- aims ahead of a moving target by this share of the flight
	scatter = 3.5, -- studs: globs after the first land around the aim
	reach = 70, -- studs it spits, at most
	splash = 14, -- damage where a glob lands
	radius = 4, -- the splash
	puddleRadius = 4.5,
	puddleFor = 5, -- seconds a puddle lasts, its fade included
	fade = 1.2, -- the last seconds of that it fades and shrinks away (it still burns)
	tick = 0.5, -- seconds between a puddle's burns
	burn = 5,
	minRange = 10,
	maxRange = 60,
}
SnakeBoss.MAX_GLOBS = math.max(SnakeBoss.VOLLEY.count, SnakeBoss.VOLLEY.countEnraged)

-- The charge.
SnakeBoss.CHARGE = {
	windup = 0.85, -- head down, drawing back; the strip shows the path
	aimUntil = 0.6, -- the strip follows the target until here, then stays put
	rush = 0.75, -- seconds down the strip
	length = 46, -- studs, at most (stops short of the arena's edge)
	overshoot = 10, -- studs past the target
	width = 7, -- the strip: a player inside it as the head passes is run into
	damage = 22,
	shove = 30, -- studs a second, aside (Movement Knock)
	minRange = 12,
	maxRange = 52,
}

-- The tail whip: only the end of the tail moves, round where it lifts off
-- the sand, and the rest of the body stays where it lies (user,
-- 2026-12-02: "for the tail whip it would be kinda small, but like 60% of
-- the body flips"). It was a sweep that unwound the long end of the body
-- from the coil and turned the whole coil half way round under the head.
-- Its answer to a player near its tail, where its head can't reach.
SnakeBoss.WHIP = {
	windup = 0.75, -- the tail lifts and draws back to the fan's start while the red fan grows
	swing = 0.3, -- across the fan
	recover = 0.55,
	arc = math.rad(150), -- radians the tail lashes across
	steer = math.rad(35), -- the fan's middle turns toward the target this far off the way the body runs on, at most
	length = 11, -- studs (scale 1) of tail that lash
	out = 0.85, -- share of that the gun's back swings out from where the tail lifts (the tail bends round)
	reach = 25, -- studs (game size) from where the tail lifts that it hits: the muzzle passes about 24.5 out
	height = 1.3, -- studs (game size) the gun rides above the sand as it lashes ...
	hop = 1.6, -- ... rising this much more half way across
	clear = 2.0, -- studs a player's root must be above its standing height to jump it
	damage = 18,
	throw = 70, -- studs a second, outward (Movement Knock)
	near = 24, -- it whips at a player this close to where its tail lifts (and further from its head than that)
}

-- The strike: quick, and the move it picks most (user, 2026-12-02: "it
-- will dive at us"; this is the everyday one, the dive the big one).
SnakeBoss.STRIKE = {
	draw = 0.55, -- pulls its head back and rattles; the head darts out from here
	aimUntil = 0.42, -- it turns to the target and the strip follows them until here
	dart = 0.12, -- seconds the head takes to shoot out
	hold = 0.12, -- held out, jaws wide
	recover = 0.45, -- snapping back into its S
	lunge = 5, -- studs at most the body lunges on with the head, for a target further than the head reaches
	width = 6, -- the strip
	radius = 3.5, -- studs either side of the head's path that it bites
	damage = 12,
	shove = 34, -- studs a second, back (Movement Knock)
	minRange = 0,
	maxRange = 25,
	reach = 0, -- studs from the root to the snout at the bite, without a lunge (set below, from the pose)
}
do
	local out = SnakeBoss.POSES.strikeOut
	SnakeBoss.STRIKE.reach = -(out.at + out.dir.Unit * SnakeBoss.HEAD_LENGTH).Z * SnakeBoss.SCALE
end

-- The dive: the big one.
SnakeBoss.DIVE = {
	rear = 1.1, -- rears up tall; it launches here
	aimUntil = 0.8, -- the red circle follows the target until here, then stays put
	flight = 0.75, -- seconds in the air
	freeze = 0.18, -- the short freeze as it lands
	recover = 0.7, -- lifting its head out of the sand
	lift = 0.4, -- the arc's height, a share of how far it jumps (so the head always leaves and lands at the same slope)
	head = 9, -- studs from where its root lands on to the circle's middle, where its head comes down
	radius = 9, -- the circle
	damage = 26,
	throw = 60, -- studs a second, out of the circle (Movement Knock)
	minRange = 24, -- (a hop of less than 15 studs barely leaves the ground)
	maxRange = 46,
	reach = 50, -- studs at most from where it stands to the circle's middle
	cooldown = 10, -- seconds before it dives again
}

-- Rattle Storm: coiled, the gun held straight up while the barrels spin
-- up, then laid down at the coil's rim pointing out, and it spins round on
-- the spot, the stream of slow bullets sweeping the arena in a spiral at
-- shin height, so it can be jumped as it comes round. Real bullets (Server
-- Projectiles), like the gatling's, from SnakeBoss.stormMuzzle.
SnakeBoss.STORM = {
	lower = 1.1, -- the gun comes down to the rim here (held exactly by lower + SnakeBossBody.HOLD_CATCH)
	fire = 1.5, -- the first bullet leaves
	spray = 4.2, -- seconds of fire
	sprayEnraged = 4.8,
	turn = 1.45, -- radians a second it spins round, the gun with it
	back = 0.5, -- enraged, it turns back the other way this share of the way through
	rate = 10, -- bullets a second
	cool = 0.7,
	spread = 0.5, -- degrees
	-- Where the gun's back lies, base frame at game size (+X its right, +Z
	-- back): on the sand just outside the coil's rim, behind and to the
	-- right, pointing out (the coil reaches about 16.4 out).
	hold = Vector3.new(16.5, 1.6, 9.5),
	dir = Vector3.new(0.866, 0, 0.5),
	minRange = 8,
	maxRange = 70,
	cooldown = 14,
	gun = { damage = 7, range = 36, bulletSpeed = 36, bulletDrop = 0, headshot = 1, weight = "Gunshot" },
}

-- Sidewinder Strafe: it races round the arena near its edge, the gun up at
-- the end of its tail raking bullets in at where the target was a moment
-- ago (as the gatling's). The root is driven round, frame by frame (as the
-- charge's rush).
SnakeBoss.STRAFE = {
	windup = 0.7, -- rattling, head low, then it goes
	run = 3.4, -- seconds round
	turns = 0.62, -- of a full circle round the arena's middle
	radius = 40, -- studs from the middle it races round ...
	out = 0.3, -- ... getting out to it over this share of the run, from wherever it was
	fire = 0.35, -- seconds into the run the gun starts
	rate = 9,
	lag = 0.4,
	spread = 2.2, -- degrees
	ahead = 1.6, -- the gun's back, held up at the end of the body (scale 1): on along it ...
	rise = 3.6, -- ... and up
	minRange = 12,
	maxRange = 80,
	cooldown = 12,
	gun = { damage = 6, range = 120, bulletSpeed = 200, bulletDrop = 6, headshot = 1, weight = "Gunshot" },
}

-- High Noon: the big one. One huge shot down a line a player was given
-- time to get out of, or to put a rock across.
SnakeBoss.NOON = {
	tolls = { 0.55, 1.45, 2.35 }, -- the bell, three times
	lock = 2.6, -- the sight line stops following; its head starts to come up
	flash = 2.95, -- the line flashes white and the tail draws the gun (held exactly by flash + SnakeBossBody.HOLD_CATCH)
	fire = 3.3,
	recover = 1.0,
	track = 2.2, -- radians a second the line turns after its target, at most
	tremble = 1.6, -- studs the line's far end shakes, at first (none once it locks)
	height = 2.6, -- the line aims this far above the sand under its target (chest height)
	width = 3.2, -- studs either side of the shot's line that it hits
	length = 140, -- studs the shot carries, at most
	damage = 48,
	throw = 95, -- studs a second, along the shot (Movement Knock)
	stun = 45, -- damage its head takes before the flash that stuns it (a few headshots)
	rocks = 4,
	rockFrom = 20, -- studs from the middle the rocks rise, from ...
	rockTo = 33, -- ... to
	rockSize = Vector3.new(7, 7.5, 5.5),
	rockRise = 0.8, -- seconds rising out of the sand
	rockStay = 7, -- seconds they stand once risen, then sink back
	minRange = 18,
	maxRange = 80,
	cooldown = 22,
}

SnakeBoss.STUN = {
	duration = 2.8,
}

-- Where the gun's back (the tail tip, spine joint SEGMENTS) is held while it
-- shoots: up behind the coil and out to its right, the tail rising over to
-- it like a scorpion's (base frame; tools/monsters/snakeboss.py GUN_HOLD).
-- It was (3.4, 7.0, 2.8), the preview's: aimed down at a player's shins from
-- there, the barrels ran into the neck (user, 2026-12-02: "the gun when it
-- is preparing to shoot kinda clips into the body of the snake"). From here
-- they keep 3 studs or more off the neck, head and hat at any aim, near or
-- far, and from the front the gun shows past the hat's right edge. The gun
-- points along the last tail bone, so the muzzle is MUZZLE_OUT further along
-- the aim.
SnakeBoss.GUN_HOLD = Vector3.new(5.0, 7.0, 6.0) * SnakeBoss.SCALE
SnakeBoss.MUZZLE_OUT = 4.25 * SnakeBoss.SCALE -- SnakeBossMesh.muzzle.Z - gunAxis.Z, at game size

function SnakeBoss.base(rootCFrame: CFrame): CFrame
	return rootCFrame * CFrame.new(0, -SnakeBoss.ROOT_Y, 0)
end

function SnakeBoss.gunBase(rootCFrame: CFrame): Vector3
	return SnakeBoss.base(rootCFrame):PointToWorldSpace(SnakeBoss.GUN_HOLD)
end

-- Where bullets leave: from the gun's back, MUZZLE_OUT along the aim.
function SnakeBoss.muzzle(rootCFrame: CFrame, aimAt: Vector3): Vector3
	local from = SnakeBoss.gunBase(rootCFrame)
	local aim = aimAt - from
	if aim.Magnitude < 1e-3 then
		aim = SnakeBoss.base(rootCFrame).LookVector
	end
	return from + aim.Unit * SnakeBoss.MUZZLE_OUT
end

local RADIUS: { number } = (SnakeBossMesh :: any).radius
local WIDEST = 0
for _, r in RADIUS do
	WIDEST = math.max(WIDEST, r)
end

-- The trail its body lies along (Shared SnakeBossTrail), laid alike by
-- devices and the server: how much is kept, and how sharply the body may
-- bend on the ground (where it leaves the neck, and further back).
SnakeBoss.TRAIL_KEEP = (SnakeBoss.SEGMENTS + 4) * SnakeBoss.CHORD * SnakeBoss.SCALE
SnakeBoss.TRAIL_GAP = 0.25 * SnakeBoss.SCALE -- a new point once the root is this far on
SnakeBoss.FIRST_TURN = math.rad(70) -- the trail behind the root may turn this far off straight back
SnakeBoss.BEND_RADIUS = 2.4 -- body widths: the tightest it bends along the ground
SnakeBoss.HEADING_RATE = 5 -- radians/s: the body's heading turns toward the root's this fast at most (a Humanoid snaps round)

-- The body's heading (radians about the vertical; CFrame.Angles(0, yaw, 0)
-- looks along it), eased toward where the root faces. Devices draw the body
-- from it and the server lays its trail and places its boxes from it, so
-- both turn the trail alike: straighten swings everything behind the root
-- from this heading, and a few degrees apart put the far end of the body
-- studs away from its hitboxes.
function SnakeBoss.yawOf(facing: Vector3): number
	return math.atan2(-facing.X, -facing.Z)
end

function SnakeBoss.easeYaw(yaw: number, facing: Vector3, dt: number): number
	if Vector3.new(facing.X, 0, facing.Z).Magnitude <= 1e-3 then
		return yaw
	end
	local diff = (SnakeBoss.yawOf(facing) - yaw + math.pi) % (2 * math.pi) - math.pi
	local turn = SnakeBoss.HEADING_RATE * dt
	return yaw + math.clamp(diff * (1 - math.exp(-12 * dt)), -turn, turn)
end

function SnakeBoss.straighten(trail: { Vector3 }, ahead: Vector3)
	local chord = SnakeBoss.CHORD
	Trail.straighten(trail, ahead, chord * SnakeBoss.SCALE, SnakeBoss.SEGMENTS - NECK.low, SnakeBoss.FIRST_TURN, chord / (SnakeBoss.BEND_RADIUS * WIDEST))
end

-- A fresh trail, straight back from `base` (the ground under the root).
function SnakeBoss.layTrail(base: CFrame): { Vector3 }
	return Trail.lay(base, SnakeBoss.TRAIL_KEEP, 0.3 * SnakeBoss.SCALE, 0, 1)
end

SnakeBoss.TRAIL_FALL = 9 -- once it lands from the dive, the arc its body followed through the air falls this fast (a share a second, of the height left)

-- One step of the trail. Devices and the server both lay it with this, and
-- nothing else, so the body and its hitboxes lie the same way (devices once
-- laid the S into it: straighten swung their trail differently after a
-- sharp turn, and the far end of the body lay 25 studs from its boxes).
-- `moved`: the root's flat move since the last step; `ahead`: its eased
-- heading (easeYaw). Backing up slides the trail back with it; otherwise a
-- point goes down under the root, in the air too (the dive's arc, which the
-- body follows through the air). `settle`: the step's seconds, while it is
-- not in the air (airborne): what is left of an arc falls to the ground
-- under the root. Returns the rest of the move (forward or sideways), which
-- the S counts (SnakeBossBody.travel).
function SnakeBoss.followTrail(trail: { Vector3 }, here: Vector3, moved: Vector3, ahead: Vector3, settle: number?): Vector3
	local rest = Trail.slideBack(trail, moved, ahead)
	Trail.push(trail, here, SnakeBoss.TRAIL_GAP, SnakeBoss.TRAIL_KEEP)
	SnakeBoss.straighten(trail, ahead)
	if settle then
		Trail.settle(trail, here.Y, SnakeBoss.TRAIL_FALL, settle)
	end
	return rest
end

-- Angles round the vertical: 0 is +Z, a quarter turn is +X.
function SnakeBoss.dirOf(angle: number): Vector3
	return Vector3.new(math.sin(angle), 0, math.cos(angle))
end

function SnakeBoss.bearing(offset: Vector3): number
	return math.atan2(offset.X, offset.Z)
end

-- How far across its fan (WHIP.arc) the gun on the end of the tail is, 0
-- to 1, `t` seconds into the whip: drawn back a little past the start in
-- the wind-up, then across, speeding up and cracking a little past the far
-- side, and settling back. The server hits along it and devices draw it.
function SnakeBoss.whipAt(t: number): number
	local w = SnakeBoss.WHIP
	if t < w.windup then
		return -0.06 * smoothstep(t / w.windup)
	end
	local p = (t - w.windup) / w.swing
	if p < 1 then
		return -0.06 + 1.14 * p * p * (2.5 - 1.5 * p)
	end
	return 1.08 - 0.08 * smoothstep((t - w.windup - w.swing) / w.recover)
end

-- How high the gun rides above the sand (studs, game size), `t` seconds in.
function SnakeBoss.whipLift(t: number): number
	local w = SnakeBoss.WHIP
	local p = math.clamp((t - w.windup) / w.swing, 0, 1)
	return w.height + w.hop * math.sin(math.pi * p)
end

function SnakeBoss.whipDone(): number
	local w = SnakeBoss.WHIP
	return w.windup + w.swing + w.recover
end

-- Rattle Storm: where its bullets leave, the body turned to `yaw` with its
-- root over `here` (the ground): the gun's back at STORM.hold and the
-- muzzle MUZZLE_OUT on along STORM.dir; and that way.
function SnakeBoss.stormMuzzle(here: Vector3, yaw: number): (Vector3, Vector3)
	local base = CFrame.new(here) * CFrame.Angles(0, yaw, 0)
	local dir = base:VectorToWorldSpace(SnakeBoss.STORM.dir.Unit)
	return base:PointToWorldSpace(SnakeBoss.STORM.hold) + dir * SnakeBoss.MUZZLE_OUT, dir
end

-- Which way it spins, `t` seconds into the storm (`spray`: its seconds of
-- fire; `back`: enraged, it turns back): +1, -1, or 0 before and after.
function SnakeBoss.stormTurn(t: number, spray: number, back: boolean): number
	local st = SnakeBoss.STORM
	if t < st.fire - 0.3 or t > st.fire + spray then
		return 0
	end
	return if back and t > st.fire + spray * st.back then -1 else 1
end

function SnakeBoss.stormDone(spray: number): number
	local st = SnakeBoss.STORM
	return st.fire + spray + st.cool
end

-- The strafe: how far round its run the root is, 0 to 1, `t` seconds in
-- (a dash: quick off the mark, easing at the end).
function SnakeBoss.strafeRun(t: number): number
	local f = SnakeBoss.STRAFE
	local u = math.clamp((t - f.windup) / f.run, 0, 1)
	return 0.75 * u + 0.25 * smoothstep(u)
end

function SnakeBoss.strafeDone(): number
	local f = SnakeBoss.STRAFE
	return f.windup + f.run + 0.3
end

function SnakeBoss.noonDone(): number
	local n = SnakeBoss.NOON
	return n.fire + n.recover
end

-- The strike, `t` seconds in: where the head is (drawn back, darting out,
-- held, snapping back into its S) ...
function SnakeBoss.strikePose(t: number): Pose
	local k, P = SnakeBoss.STRIKE, SnakeBoss.POSES
	if t <= k.draw then
		return P.strikeDraw
	end
	local u = (t - k.draw) / k.dart
	if u < 1 then
		return lerpPose(P.strikeDraw, P.strikeOut, 1 - (1 - u) ^ 3)
	end
	local back = (t - k.draw - k.dart - k.hold) / k.recover
	if back <= 0 then
		return P.strikeOut
	end
	return lerpPose(P.strikeOut, P.ready, smoothstep(back))
end

-- ... and how far on the body has lunged with it, 0 to 1 of its lunge.
function SnakeBoss.strikeLunge(t: number): number
	local k = SnakeBoss.STRIKE
	local u = math.clamp((t - k.draw) / k.dart, 0, 1)
	return 1 - (1 - u) ^ 3
end

-- Whether the head is out biting (the dart and the hold).
function SnakeBoss.striking(t: number): boolean
	local k = SnakeBoss.STRIKE
	return t >= k.draw and t <= k.draw + k.dart + k.hold
end

function SnakeBoss.strikeDone(): number
	local k = SnakeBoss.STRIKE
	return k.draw + k.dart + k.hold + k.recover
end

-- The dive: how far through the air, 0 to 1, `t` seconds in.
function SnakeBoss.diveFlight(t: number): number
	local d = SnakeBoss.DIVE
	return math.clamp((t - d.rear) / d.flight, 0, 1)
end

function SnakeBoss.diveLandAt(): number
	local d = SnakeBoss.DIVE
	return d.rear + d.flight
end

-- Whether it is in the air: its trail is left as it flew, and falls to the
-- ground once it has landed (followTrail).
function SnakeBoss.airborne(state: string, t: number): boolean
	local d = SnakeBoss.DIVE
	return state == "dive" and t >= d.rear and t < d.rear + d.flight
end

-- In the air the head leads the arc, along it: `u` of the way through the
-- air, the arc's slope is the same however far it jumps (DIVE.lift).
local function flyPose(u: number): Pose
	local slope = 4 * SnakeBoss.DIVE.lift * (1 - 2 * u)
	local dir = Vector3.new(0, slope, -1).Unit
	return { at = Vector3.new(0, 0.64, 0) + dir * NECK.fly, dir = dir, neck = NECK.fly }
end

-- Where the head is `t` seconds into the dive: reared up tall, leading
-- the arc (swung into it as it leaps), then over the second half of the
-- flight brought down level with the sand ahead of it (diveSlam): on the
-- arc's slope it would be in the ground before the root lands. It lands
-- snout first, the body coming down steeply behind it, holds there, then
-- lifts back into its S.
function SnakeBoss.divePose(t: number): Pose
	local d, P = SnakeBoss.DIVE, SnakeBoss.POSES
	if t < d.rear then
		return P.diveRear
	end
	local landed = d.rear + d.flight
	if t < landed then
		local u = (t - d.rear) / d.flight
		local pose = flyPose(u)
		if u > 0.5 then
			pose = lerpPose(pose, P.diveSlam, smoothstep((u - 0.5) / 0.5))
		end
		local into = (t - d.rear) / 0.15
		return if into < 1 then lerpPose(P.diveRear, pose, smoothstep(into)) else pose
	end
	local back = (t - landed - d.freeze) / d.recover
	if back <= 0 then
		return P.diveSlam
	end
	return lerpPose(P.diveSlam, P.ready, smoothstep(back))
end

function SnakeBoss.diveDone(): number
	local d = SnakeBoss.DIVE
	return d.rear + d.flight + d.freeze + d.recover
end

-- How fast the head eases toward its pose (a share a second), `t` seconds
-- into `state`: devices draw it so (Look), and the server eases its
-- hitboxes' head the same way, so the boxes follow the head drawn into
-- each move (they once jumped to a move's pose while the head eased into
-- it: the neck was up to 1.5 studs out of its box as a strike began).
-- `count`: the volley's globs (GlobCount).
function SnakeBoss.headRate(state: string, t: number, count: number?): number
	if state == "taunt" then
		return 6
	elseif state == "volley" then
		local v = SnakeBoss.VOLLEY
		local first = SnakeBoss.globAt(1)
		if t < first then
			return 9 -- rearing back
		elseif t < SnakeBoss.globAt(count or v.count) + 0.2 then
			return if (t - first) % v.gap < 0.16 then 40 else 18 -- a snap forward as each glob leaves
		end
	elseif state == "charge" then
		return if t < SnakeBoss.CHARGE.windup then 8 else 14
	elseif state == "strike" then
		if t < SnakeBoss.STRIKE.draw then
			return 9
		end
		return if SnakeBoss.striking(t) then 60 else 14
	elseif state == "dive" then
		local d = SnakeBoss.DIVE
		local landed = d.rear + d.flight
		if t < d.rear then
			return 5 -- rearing up, slowly
		elseif t < landed then
			return 30
		end
		return if t < landed + d.freeze then 60 else 8
	elseif state == "strafe" then
		return if t < SnakeBoss.STRAFE.windup then 8 else 12
	elseif state == "noon" then
		return if t < SnakeBoss.NOON.lock then 4 else 16 -- rears up slowly; the head snaps up to stare down the line
	elseif state == "stunned" then
		return 10
	end
	return 5
end

-- When the way the tail holds the gun must be exact, `t` seconds into
-- `state` (SnakeBossBody.holdGun closes on it from here, exact
-- SnakeBossBody.HOLD_CATCH later): the gatling's aim (bullets leave from
-- gunBase), the storm's gun laid at the rim, High Noon's draw, the whip's
-- lash. Nil: eased.
function SnakeBoss.holdCatchFrom(state: string): number?
	if state == "gatling" then
		return SnakeBoss.GATLING.raise
	elseif state == "storm" then
		return SnakeBoss.STORM.lower
	elseif state == "noon" then
		return SnakeBoss.NOON.flash
	elseif state == "whip" then
		return 0
	end
	return nil
end

-- The volley: when glob `i` leaves the mouth, `t` seconds into the state.
function SnakeBoss.globAt(i: number): number
	local v = SnakeBoss.VOLLEY
	return v.rear + (i - 1) * v.gap
end

function SnakeBoss.volleyDone(count: number): number
	local v = SnakeBoss.VOLLEY
	return SnakeBoss.globAt(count) + v.after
end

function SnakeBoss.gatlingDone(burst: number): number
	local g = SnakeBoss.GATLING
	return g.spin + burst + g.cool
end

function SnakeBoss.chargeDone(): number
	local c = SnakeBoss.CHARGE
	return c.windup + c.rush
end

return SnakeBoss
