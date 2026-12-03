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
	  roam     between moves it closes in on its target head first, weaving
	           side to side, to ROAM.close studs (faster the further off
	           they are: ROAM.hurry), picking its way so its head never runs
	           into its own body (SnakeBossBody.clearHeading); there it
	           stops and stands ready, turned to them, its head watching them
	           (AimAt: SnakeBoss.watchTurn). It once circled them, and its
	           body, longer than the circle, ran through itself (user,
	           2026-12-03: "the snake also slithering clips through its own
	           tail"). `Weave`: where along its wave the S is, which devices
	           keep theirs on
	  gatling  the tail swings the gun from upright over its back and aims it
	           (`AimAt`), spins up, then fires a stream (`Burst` seconds) at where the
	           target WAS a moment ago (GATLING.lag), so a player who keeps
	           moving stays just ahead of it
	  volley   venom: rears back, then spits globs one after another (Glob1..,
	           GlobAt1.. = server time each leaves the mouth). Each lands
	           VOLLEY.flight later on its red disc (splash) and leaves a
	           puddle that burns whoever stands in it, then fades away
	  charge   lowers its head, the raised gun rattling, then rushes at its
	           target, turning after them as it goes (CHARGE.steer), so the
	           dodge has to come late; once they are behind its head it runs
	           on a moment and brakes. Whoever it runs into is hurt and
	           shoved aside (user, 2026-12-03: "i think we can also have a
	           charge attack so its not just shooting")
	  recover  winded after a charge that missed, its head low, lifting back
	           into its S: the opening
	  coil     a target close by and further round than it can turn where it
	           lies: it gathers into its coil, rattling, and swings round to
	           face them (coiled, it turns any way), then strikes (or lashes
	           its tail at whoever is by it). Stretched out, turning in place
	           swung the front of the body over the rest, and slithering round
	           in a loop to face someone circling close wound it through
	           itself (user, 2026-12-03: "the snake also slithering clips
	           through its own tail")
	  whip     a player near its tail: only the end of the tail moves (user,
	           2026-12-02: "for the tail whip it would be kinda small, but
	           like 60% of the body flips"). A red fan grows round where the
	           tail lifts (WhipAt) while the tail draws back to one side of
	           it, then it lashes across the fan (WhipFrom, WhipSpin;
	           WHIP.arc), the gun on its end snapping through last: anyone in
	           the fan and on the ground is hurt and thrown (Movement Knock).
	           Jump it or get out of it
	  storm    Rattle Storm: coils, its head low and hissing, while a red fan
	           on the sand shows where it will spray and the tail arches high
	           over its body like a scorpion's sting, the gun at the top
	           pointing down at the fan's first edge (STORM.hold); then the
	           gun sweeps across the fan and back, spraying slow bullets, the
	           body holding still and the head turning to follow the gun
	           (SprayAt: where the target stood; SprayArc; SpraySpin; Spray:
	           seconds of fire). Enraged, a wider fan for longer
	  strafe   Sidewinder: rattles, then slithers past its target at speed,
	           a little to one side and on beyond them, its head watching
	           them, the gun held up at the end of its tail firing one long
	           stream at where they were a moment ago (AimAt); whoever its front runs
	           into is hurt
	  noon     High Noon: rears up tall in its coil, hat tipped down, the
	           gun holstered (the tail laid down), while a bell tolls three
	           times and rocks rise out of the sand for cover (Rock, in its
	           folder). A trembling red sight line from where the gun will
	           fire follows one player (NoonAt), locks, flashes white, and it
	           draws and rakes the line with a stream (its rocks stop the
	           bullets). Shooting its head enough before the draw stuns it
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
	  brood    at BROOD.at of its health, once each: coils, rears up and
	           rattles, and rattlesnakes burst out of the sand round the
	           arena (Brood1.. where; BroodCount) to fight (Server Snakes
	           summon); coiled, the gun over its back, it fires a stream at
	           whoever hangs back every few seconds until they are all knocked out
	           (user, 2026-12-03: "maybe we have a phase where he spawns
	           snakes that we have to fight, and during this time he
	           periodically shoots at us too")
	  cloudburst
	           Cloudburst: coils and rears, the gun held straight up, and
	           fires a stream into the sky; red circles open under every
	           player (Rain1.., RainCount; alone, spare ones round them) and
	           follow them, stop, and the bullets come down on them: anyone
	           in a circle as it pours is hurt, a tick at a time
	  quickdraw  Quickdraw: coils, the gun over its back, and lays a red
	           sight line on every player at once (Draw1.., DrawCount;
	           alone, QUICKDRAW.least lines on the one); the lines follow
	           them, stop one at a time, and the stream goes down each a
	           moment after it stops, walking from line to line
	  down     knocked out;  gone  hidden until it comes back
	Under half health it is `Enraged`: more globs, longer streams, shorter
	rests between moves. It fights like a boss that doesn't let you stand back
	(user, 2026-12-03: "if anything we should make it harder so the player has
	to work to kite the snake rather than just stand and shoot at it from a
	distance ... i want these fights to feel like elden ring boss fights"): it
	closes in between moves, a target that stays far off is gone after with a
	charge, a dive or the Sidewinder, and some moves run straight on into
	another (a second strike, a strike or the whip after a charge or a dive).
	The gun never rests for long (user, 2026-12-03: "make it shoot the gun
	more ... it seems like it just needs to shoot its gun more"): in the
	moves that leave its tail free (SIDEARM) the gun, held up at the end of
	its tail, fires streams of its own at whoever hangs back (`GunAim`;
	`SideAt` = when the last stream began), the gatling's stream walks from
	one player to the next, and Cloudburst and Quickdraw find everyone. It
	is made for a group of three ("the fight is pretty easy to solo, and i
	want it to be made ideally for a group of 3 to complete with mild
	difficulty"): its health and its brood grow with the players fighting
	it (GROUP). The gun fires one way only, full auto (user, 2026-12-03:
	"the machine gun should only have one form of firing, which will be a
	fully automatic version. so no short burst style, and no power shot
	style"): the barrels spin and it streams AUTO.rate rounds a second in
	every move that fires it; moves differ only in where the stream goes and
	for how long (SnakeBoss.streamDue).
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
SnakeBoss.COILED = {
	idle = true,
	taunt = true,
	gatling = true,
	storm = true,
	noon = true,
	brood = true,
	coil = true,
	cloudburst = true,
	quickdraw = true,
}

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
	slither = { at = Vector3.new(0, 4.8, -3.0), dir = Vector3.new(0, -0.3, -1), neck = NECK.slither }, -- slithering fast, the head riding high on a short neck (the Sidewinder)
	spray = { at = Vector3.new(0, 4.8, -2.6), dir = Vector3.new(0, -0.35, -1), neck = 7 }, -- Rattle Storm: low in its coil under the arched tail, hissing along the gun (its face turned to follow it: watchTurn). Reared tall, it took the bullets from the gun over its back through its neck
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
	elseif state == "recover" then
		return lerpPose(P.rush, P.ready, smoothstep(t / SnakeBoss.CHARGE.recover))
	elseif state == "coil" then
		return P.ready
	elseif state == "brood" then
		return if t < SnakeBoss.BROOD.call then P.taunt else P.gun
	elseif state == "whip" then
		return P.ready
	elseif state == "storm" then
		return if t < SnakeBoss.STORM.raise then P.taunt else P.spray
	elseif state == "strafe" then
		return if t < SnakeBoss.STRAFE.windup then P.chargeLow else P.slither
	elseif state == "noon" then
		return if t < SnakeBoss.NOON.lock then P.noonRear else P.noonDraw
	elseif state == "stunned" then
		return P.dazed
	elseif state == "cloudburst" then
		return if t < SnakeBoss.CLOUDBURST.rain then P.taunt else P.fight -- hissing at the sky, then down at them
	elseif state == "quickdraw" then
		return P.gun
	elseif state == "down" then
		return P.limp
	end
	return P.fight
end

-- The head watching its target while the body goes its own way: in the
-- roam it closes in on them and in the Sidewinder slithers past them, head
-- first, the head turned to them; in the storm the head follows the gun
-- along its fan.
-- How far round (radians about the vertical, + to its left) from the
-- body's heading `yaw`, the root over `here`, it is to `aim`, at most WATCH
-- either way (further, the neck twists back past its own shoulder). Devices
-- and the server both turn the pose by it (SnakeBossBody.shapeFor), the
-- server toward its own aim and devices toward AimAt.
SnakeBoss.WATCH = math.rad(80)

function SnakeBoss.watches(state: string, alert: boolean): boolean
	return (state == "roam" and alert) or state == "strafe" or state == "storm"
end

function SnakeBoss.watchTurn(here: Vector3, yaw: number, aim: Vector3?): number
	if aim == nil then
		return 0
	end
	local l = (CFrame.new(here) * CFrame.Angles(0, yaw, 0)):PointToObjectSpace(aim)
	if l.X * l.X + l.Z * l.Z < 4 then
		return 0
	end
	return math.clamp(math.atan2(-l.X, -l.Z), -SnakeBoss.WATCH, SnakeBoss.WATCH)
end

-- `pose` turned `turn` radians about the root's vertical; `faceOnly`, only
-- the way the head looks, where it is staying put (the storm's, under the
-- gun's arch: moved round, its neck bulged out of the hitboxes).
function SnakeBoss.turnPose(pose: Pose, turn: number, faceOnly: boolean?): Pose
	if turn == 0 then
		return pose
	end
	local r = CFrame.Angles(0, turn, 0)
	return { at = if faceOnly then pose.at else r * pose.at, dir = r * pose.dir, neck = pose.neck }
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

-- Between moves it closes in on its target, head first, weaving side to
-- side, and stands ready ROAM.close studs off them; the further off they
-- are, the faster it comes. It used to circle them 22 studs off, and the
-- body, 115 studs long, ran through itself round the circle (user,
-- 2026-12-03: "the snake also slithering clips through its own tail"), and
-- whoever stood back could shoot it all day ("all of them are countered by
-- the player simply standing far away from the snake").
SnakeBoss.ROAM = {
	close = 14, -- studs off its target it stops and stands ready (the strike reaches them from there)
	closeEnraged = 11,
	weave = 4, -- studs its line in weaves side to side ...
	weaveRate = 1.3, -- ... radians a second
	speed = 17, -- studs a second closing in (a player walks at 6 and sprints at 18)
	speedEnraged = 20,
	hurry = 24, -- studs a second when its target is hurryFrom studs or further off: a sprint won't keep ahead of it
	hurryFrom = 30,
	camp = 2.5, -- seconds a target may stay hurryFrom or further off before it goes for them (a charge, a dive or the Sidewinder)
	turnRadius = 7, -- studs: it turns no tighter than this as it slithers (the body bends no tighter than about 4.8)
	slack = 5, -- stopped, it sets off again once its target is this much further off than `close`
	clear = 7, -- studs its head keeps off its own body as it picks its way (SnakeBossBody.clearHeading)
	wander = 6,
	gap = { 0.5, 1.0 }, -- seconds between moves (it closes in meanwhile)
	gapEnraged = { 0.2, 0.55 },
	ready = 0.35, -- the end of that gap it stops and stands ready, its front raised in an S
	readyEnraged = 0.2,
}

-- The gun fires one way only: fully automatic, the barrels spinning and
-- AUTO.rate rounds a second for as long as it fires (user, 2026-12-03: "i
-- think the machine gun should onyl have one form of firing, which will be
-- a fully automatic version. so no short burst style, and no power shot
-- style"). The moves differ in where the stream goes and for how long,
-- never in how it fires.
SnakeBoss.AUTO = {
	rate = 12, -- rounds a second, in every move
}

-- Rounds in a stream `length` seconds long.
function SnakeBoss.streamRounds(length: number): number
	return math.max(math.floor(length * SnakeBoss.AUTO.rate + 0.5), 1)
end

-- Rounds due `since` seconds into a stream `length` seconds long.
function SnakeBoss.streamDue(since: number, length: number): number
	if since < 0 then
		return 0
	end
	return math.min(math.floor(since * SnakeBoss.AUTO.rate) + 1, SnakeBoss.streamRounds(length))
end

-- Streams `length` seconds long with `rest` seconds between them, the
-- first opening at 0: the rounds due `since` seconds in ...
function SnakeBoss.streamsDue(since: number, length: number, rest: number): number
	if since < 0 then
		return 0
	end
	local cycle = length + rest
	local n = math.floor(since / cycle)
	return n * SnakeBoss.streamRounds(length) + SnakeBoss.streamDue(since - n * cycle, length)
end

-- ... and whether one is under way.
function SnakeBoss.streaming(since: number, length: number, rest: number): boolean
	return since >= 0 and since % (length + rest) < length
end

-- The tail gun. Bullets are real projectiles (Server Projectiles) that only
-- players' hitboxes stop, aimed at where the target was `lag` seconds ago.
SnakeBoss.GATLING = {
	raise = 0.95, -- the body winds into its coil (from stretched out), then the tail swings the gun round to aim; aimed exactly a little after (SnakeBossBody.HOLD_CATCH) (was 0.75: the coil winds no faster than SnakeBossBody.WIND_SPEED, so from a roam it is wound at 0.8)
	spin = 1.2, -- the barrels spin up; the first shot leaves here (was 1.0)
	burst = 2.6, -- seconds of fire
	burstEnraged = 3.6,
	cool = 0.7, -- spinning down after the last shot
	rate = SnakeBoss.AUTO.rate,
	lag = 0.45,
	spread = 1.4, -- degrees
	hop = 1.1, -- seconds on one player before the stream walks on to the next in reach (user, 2026-12-03: a fight for a group of 3) ...
	sweep = 38, -- ... studs a second at most its aim walks along the sand between them, firing all the way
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

-- The charge: a rush that turns after its target as it goes (no strip on
-- the sand: it would show where it won't go), so the dodge has to come late.
-- Dodged, it runs on past them, brakes and stands winded (`recover`): the
-- opening. It was a straight rush down a strip shown on the sand, 0.75
-- seconds long, that a step aside beat.
SnakeBoss.CHARGE = {
	windup = 0.7, -- head down, the gun rattling, turning to the target
	speed = 34, -- studs a second down the rush (a player sprints at 18)
	speedEnraged = 38,
	accel = 0.2, -- seconds to full speed
	rush = 2.2, -- seconds at most
	steer = 1.7, -- radians a second it turns after its target while they are ahead of it ...
	steerEnraged = 2.1,
	steerMost = math.rad(110), -- ... and in all over the rush (further round, it would run into its own body)
	behind = -0.1, -- its target this far round behind its head's line (the cosine) is dodged: it stops turning
	pass = 0.25, -- seconds it runs on once dodged
	brake = 0.35, -- seconds slowing to a stop
	recover = 0.85, -- winded after a miss: the opening
	width = 7, -- a player this wide of its front's path is run into
	damage = 24,
	shove = 34, -- studs a second, aside (Movement Knock)
	minRange = 14,
	maxRange = 80,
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
	lunge = 8, -- studs at most the body lunges on with the head, for a target further than the head reaches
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
	minRange = 20, -- (a hop of less than 15 studs barely leaves the ground)
	maxRange = 50,
	reach = 50, -- studs at most from where it stands to the circle's middle
	cooldown = 6, -- seconds before it dives again (was 8; user, 2026-12-03: "make it do everything more")
}

-- Rattle Storm: coiled, its head low, the tail arches high over its body
-- like a scorpion's sting (user, 2026-12-02: "maybe we give it a new
-- special pose for the spray animation?"), the gun at the top pointing at
-- one edge of a fan toward where its target stood; then it sweeps the gun
-- across the fan and back (`pass` seconds a crossing), spraying slow
-- bullets you can see coming: real ones (Server Projectiles) from
-- sprayBase, as the gatling's leave from gunBase. The body holds still; the
-- head turns to follow the gun. Fired from over its back (gunBase), the
-- bullets crossed its raised neck whenever the fan swung to its left; from
-- up here they leave in front of it. It once spun round on the spot like a
-- sprinkler, the gun laid at the coil's rim (user, 2026-12-02: "its kinda
-- weird when the entire snake turns when the gun is shooting its fan").
SnakeBoss.STORM = {
	hold = Vector3.new(1.0, 11.0, 0.5), -- the gun's back, arched high over the root (scale 1; +X its right, +Z back): sprayBase
	raise = 1.0, -- the gun is up at the fan's first edge (held exactly by raise + SnakeBossBody.HOLD_CATCH)
	fire = 1.4, -- the first bullet leaves
	spray = 4.2, -- seconds of fire
	sprayEnraged = 5.0,
	pass = 1.4, -- seconds the gun takes across the fan, one way
	arc = math.rad(100), -- the fan, centred on where its target stood
	arcEnraged = math.rad(130),
	near = 16, -- studs out where the bullets come down to `height`: as far as its target stood, at least (nearer, the steepest shots grazed the coil) ...
	far = 40, -- ... and at most
	height = 2.2, -- studs above the sand
	rate = SnakeBoss.AUTO.rate, -- (was 14)
	cool = 0.7,
	spread = 0.6, -- degrees
	minRange = 8,
	maxRange = 38, -- (the fan reaches `far` studs: further off, the bullets came down short)
	cooldown = 11, -- (was 14)
	gun = { damage = 8, range = 70, bulletSpeed = 42, bulletDrop = 0, headshot = 1, weight = "Gunshot" },
}

-- Sidewinder: it slithers past its target at speed, STRAFE.side studs to one
-- side and on STRAFE.beyond studs past them, head first, its head turned to
-- watch them, the gun held up at the end of its tail firing one stream at
-- where they were a moment ago, from the first stretch of the run to its end (user, 2026-12-02: "I also think it should slither
-- around while shooting us"). It circled them (the body ran through itself:
-- user, 2026-12-03), and before that raced round the arena's edge at 50
-- studs a second, the root driven round.
SnakeBoss.STRAFE = {
	windup = 0.6, -- rattling, the gun raised, then it goes
	run = 3.6, -- seconds at most down the pass
	side = 12, -- studs to one side of its target it passes ...
	beyond = 28, -- ... and on past them, once alongside
	speed = 26, -- studs a second
	fire = 0.35, -- seconds into the run it opens fire; it streams on to the run's end
	lag = 0.35,
	spread = 2.0, -- degrees
	ahead = 1.6, -- the gun's back, held up at the end of the body (scale 1): on along it ...
	rise = 3.6, -- ... and up
	minRange = 16,
	maxRange = 60,
	cooldown = 7, -- (was 9)
	ram = 12, -- whoever its front runs into
	gun = { damage = 2, range = 120, bulletSpeed = 200, bulletDrop = 6, headshot = 1, weight = "Gunshot" }, -- (was 6 a round in bursts of 4)
}

-- High Noon: the big one. A stream down a line a player was given time to
-- get out of, or to put a rock across (the rocks stop its bullets). It was
-- one huge shot (user, 2026-12-03: "no power shot style").
SnakeBoss.NOON = {
	tolls = { 0.55, 1.45, 2.35 }, -- the bell, three times
	lock = 2.6, -- the sight line stops following; its head starts to come up
	flash = 2.95, -- the line flashes white and the tail draws the gun (held exactly by flash + SnakeBossBody.HOLD_CATCH)
	fire = 3.3, -- the stream opens down the locked line ...
	stream = 1.2, -- ... for this long
	recover = 1.0,
	track = 2.2, -- radians a second the line turns after its target, at most
	tremble = 1.6, -- studs the line's far end shakes, at first (none once it locks)
	height = 2.6, -- the line aims this far above the sand under its target (chest height)
	length = 140, -- studs the sight line carries, at most
	spread = 0.8, -- degrees
	gun = { damage = 4, range = 150, bulletSpeed = 260, bulletDrop = 0, headshot = 1, weight = "Gunshot" }, -- 14 rounds: 56 if all hit (was one 48 shot that threw you)
	stun = 45, -- damage its head takes before the flash that stuns it (a few headshots)
	rocks = 4,
	rockFrom = 20, -- studs from the middle the rocks rise, from ...
	rockTo = 33, -- ... to
	rockSize = Vector3.new(7, 7.5, 5.5),
	rockRise = 0.8, -- seconds rising out of the sand
	rockStay = 7, -- seconds they stand once risen, then sink back
	minRange = 18,
	maxRange = 80,
	cooldown = 18, -- (was 22)
}

SnakeBoss.STUN = {
	duration = 2.8,
}

-- The brood: at BROOD.at of its health (once each a life) it coils, rears up
-- and rattles, and rattlesnakes burst out of the sand round the arena to
-- fight (Server Snakes summon: Regular rattlesnakes, gone for good once
-- knocked out); coiled, the gun over its back, it fires a stream at
-- whoever hangs back every few seconds until they are all down (user, 2026-12-03: "maybe
-- we have a phase where he spawns snakes that we have to fight, and during
-- this time he periodically shoots at us too").
SnakeBoss.BROOD = {
	at = { 0.7, 0.35 }, -- shares of its health it calls them at
	count = { 3, 4 }, -- rattlesnakes the first time and the second
	call = 1.4, -- rears up and rattles; then the gun swings over its back
	emerge = 0.9, -- they burst out of the sand
	ring = { 24, 40 }, -- studs from the arena's middle they come up, ...
	apart = 16, -- ... at least this far from any player
	fire = 2.2, -- its first stream ...
	stream = 1.2, -- ... this long ...
	rest = 1.8, -- ... and this long between them
	restEnraged = 1.2,
	lag = 0.3,
	spread = 1.6, -- degrees
	most = 24, -- seconds at most; it ends sooner once they are all down ...
	after = 0.8, -- ... this long after the last one
	gun = { damage = 3, range = 150, bulletSpeed = 200, bulletDrop = 6, headshot = 1, weight = "Gunshot" }, -- (was 6 a round in bursts of 5)
}
SnakeBoss.MAX_BROOD = 6 -- Brood1.. attributes, at most (more players, more of them: GROUP.brood)

-- The coil: someone close by and further round than it can turn where it
-- lies (Server inPlace) has it gather into its coil and swing round to face
-- them.
SnakeBoss.COIL = {
	turnFrom = 0.7, -- wound this far (a share), it swings round ...
	turn = 2.8, -- ... radians a second (no faster than the coil turns under it, SnakeBossBody.COIL_FOLLOW) ...
	turnSlow = 0.4, -- ... and before that, this slowly (turned as it winds, the front crossed the body)
	least = 0.55, -- seconds at least
	most = 2.2, -- seconds at most
	faced = math.rad(20), -- this near facing them ...
	caught = math.rad(25), -- ... and the coil turned under it this near its heading, it goes on (left behind, the
	-- body it slithers out along still pointed the old way, and it coiled again at once)
}

-- Moves that run straight on into another, no slither between (Server
-- followUp): the odds.
SnakeBoss.FOLLOW = {
	strike = 0.45, -- a second strike at a target still in front and in reach ...
	strikeEnraged = 0.65, -- ... and enraged, a third
	whip = 0.8, -- after the charge, the dive or the Sidewinder: the whip at anyone by its tail ...
	after = 0.7, -- ... or a strike at a target in front and in reach (and after the coil)
	recharge = 0.5, -- enraged, a charge that missed: at once a second one instead of standing winded (once)
}

-- The sidearm: in the moves that leave its tail free, the gun held up at the
-- end of its tail (SnakeBossBody's "rake") fires streams of its own at
-- whoever hangs back (Server gunTarget: whoever has hurt it most lately and
-- is furthest off, and not the one its head is after while there is anyone
-- else), so nobody stands off and shoots it in peace (user, 2026-12-03:
-- "make it shoot the gun more ... it seems like it just needs to shoot its
-- gun more").
SnakeBoss.SIDEARM = { roam = true, strike = true, volley = true, recover = true, charge = true }
SnakeBoss.SIDE = {
	raise = 0.5, -- seconds the gun takes to swing round and aim once raised for them: no stream before
	stream = 1.4, -- seconds a stream ...
	streamEnraged = 1.8,
	rest = 2.0, -- ... and between them
	restEnraged = 1.3,
	lag = 0.4,
	spread = 2.2, -- degrees
	range = 90, -- studs from the gun, at most
	gun = { damage = 3, range = 120, bulletSpeed = 200, bulletDrop = 6, headshot = 1, weight = "Gunshot" }, -- (was 5 a round in bursts of 4)
}

function SnakeBoss.sidearm(state: string, alert: boolean): boolean
	return SnakeBoss.SIDEARM[state] == true and (alert or state ~= "roam")
end

-- How long the sidearm's streams last.
function SnakeBoss.sideStream(enraged: boolean): number
	return if enraged then SnakeBoss.SIDE.streamEnraged else SnakeBoss.SIDE.stream
end

-- Whether the sidearm's stream opened at `sideAt` (server time; SideAt) is
-- still firing at `now`.
function SnakeBoss.sideFiring(sideAt: number?, now: number, enraged: boolean): boolean
	if sideAt == nil then
		return false
	end
	local since = now - sideAt
	return since >= 0 and since < SnakeBoss.sideStream(enraged)
end

-- Cloudburst: coiled and reared up, the gun held straight up, it fires a
-- stream into the sky; red circles open on the sand under every player and
-- follow them, stop, and the bullets come down on them. Out of your circle
-- before it pours, or be hurt each tick you stand in it. A player alone (or
-- two) gets spare circles round them, `least` in all, so a step aside
-- isn't always enough.
SnakeBoss.CLOUDBURST = {
	raise = 0.8, -- coils and rears, the gun held straight up, the barrels spinning up
	fire = 0.9, -- the stream into the sky ...
	up = 1.2, -- ... this long
	mark = 1.0, -- the circles open under everyone ...
	lock = 2.1, -- ... and follow them until here, then stay
	rain = 2.7, -- the bullets come down ...
	pour = 1.2, -- ... for this long
	after = 0.6,
	radius = 7,
	radiusEnraged = 8.5,
	least = 3, -- circles at least (the spare ones round the players there)
	spare = { 7, 13 }, -- studs from a player its spare circles land
	tick = 0.3, -- seconds between the hurts in a circle as it pours
	damage = 8,
	drops = 9, -- tracers falling into each circle (the hurt is by the circle)
	height = 70, -- studs above the sand they fall from
	rate = SnakeBoss.AUTO.rate, -- the stream into the sky (was 14)
	minRange = 0,
	maxRange = 80,
	cooldown = 12,
	gun = { damage = 0, range = 90, bulletSpeed = 220, bulletDrop = 0, headshot = 1, weight = "Gunshot" }, -- (drawn only: up, and coming down)
}
SnakeBoss.MAX_RAIN = 6 -- Rain1.. attributes, at most

function SnakeBoss.cloudburstDone(): number
	local c = SnakeBoss.CLOUDBURST
	return c.rain + c.pour + c.after
end

-- Quickdraw: coiled, the gun over its back, it lays a red sight line on
-- every player at once (alone, `least` lines on the one, one after
-- another); the lines follow them, then stop one at a time, and the
-- stream goes down each `hold` after it stops, walking on from line to line
-- (one heavy shot down each, once: user, 2026-12-03 "no power shot
-- style"). Step off your line once it stops trembling.
SnakeBoss.QUICKDRAW = {
	raise = 0.9, -- coils, the gun swings over its back (held exactly by raise + SnakeBossBody.HOLD_CATCH)
	mark = 0.7, -- the lines appear and follow
	lock = 1.8, -- the first stops ...
	gap = 0.5, -- ... and each next this much later
	hold = 0.45, -- the stream opens down a line this long after it stops ...
	stream = 0.5, -- ... and rakes it this long (the gap: one stream, walking line to line)
	recover = 0.7,
	least = 3, -- lines at least
	most = 4, -- and at most (MAX_DRAW)
	height = 2.6, -- the lines aim this far above the sand under each player (chest height)
	lag = 0.15,
	tremble = 1.2, -- studs a following line's far end shakes
	length = 130, -- studs a line carries
	minRange = 10,
	maxRange = 90,
	cooldown = 10,
	spread = 0.8, -- degrees
	gun = { damage = 4, range = 130, bulletSpeed = 260, bulletDrop = 0, headshot = 1, weight = "Gunshot" }, -- (was one 20 shot a line)
}
SnakeBoss.MAX_DRAW = SnakeBoss.QUICKDRAW.most -- Draw1.. attributes, at most

-- Line `i`: when it stops following, and when the stream opens down it.
function SnakeBoss.drawLock(i: number): number
	local q = SnakeBoss.QUICKDRAW
	return q.lock + (i - 1) * q.gap
end

function SnakeBoss.drawFire(i: number): number
	return SnakeBoss.drawLock(i) + SnakeBoss.QUICKDRAW.hold
end

function SnakeBoss.quickdrawDone(count: number): number
	local q = SnakeBoss.QUICKDRAW
	return SnakeBoss.drawFire(count) + q.stream + q.recover
end

-- Made for a group of three (user, 2026-12-03: "the fight is pretty easy to
-- solo, and i want it to be made ideally for a group of 3 to complete with
-- mild difficulty"): NpcTypes' health is for three players; fewer or more
-- fighting it (in the arena as it wakes, or joining) scale it, and each
-- player past the first adds `brood` rattlesnakes to its brood.
SnakeBoss.GROUP = {
	health = { 0.6, 0.8, 1.0, 1.2 }, -- shares of NpcTypes' health for 1, 2, 3 and 4 players ...
	more = 0.15, -- ... and this much more for each past that
	brood = 1,
	threatFade = 8, -- seconds for the damage a player did it to count half (the sidearm's pick)
}

function SnakeBoss.healthShare(players: number): number
	local g = SnakeBoss.GROUP
	players = math.max(players, 1)
	if players <= #g.health then
		return g.health[players]
	end
	return g.health[#g.health] + (players - #g.health) * g.more
end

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

-- The storm's gun's back, arched high over its body (STORM.hold).
function SnakeBoss.sprayBase(rootCFrame: CFrame): Vector3
	return SnakeBoss.base(rootCFrame):PointToWorldSpace(SnakeBoss.STORM.hold * SnakeBoss.SCALE)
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

-- How far across its fan the storm's gun is, -1 (the first edge) to 1,
-- `t` seconds in: held at the first edge until the first shot, then across
-- and back, slowing at each edge.
function SnakeBoss.sprayAt(t: number): number
	local st = SnakeBoss.STORM
	if t < st.fire then
		return -1
	end
	return -math.cos(math.pi * (t - st.fire) / st.pass)
end

-- Where the storm's gun aims `t` seconds in, the root over `here` (the
-- ground): toward `at` (SprayAt: the sand under where its target stood) as
-- far out as that (within STORM.near and far), turned across `arc` radians
-- the way `spin` goes (+1 the way bearings grow), STORM.height above the
-- sand. The server shoots along it; devices aim the gun and the head along
-- it.
function SnakeBoss.sprayAim(here: Vector3, at: Vector3, t: number, arc: number, spin: number): Vector3
	local st = SnakeBoss.STORM
	local off = Vector3.new(at.X - here.X, 0, at.Z - here.Z)
	local mid = if off.Magnitude > 1e-3 then SnakeBoss.bearing(off) else 0
	local p = here + SnakeBoss.dirOf(mid + spin * arc / 2 * SnakeBoss.sprayAt(t)) * math.clamp(off.Magnitude, st.near, st.far)
	return Vector3.new(p.X, at.Y + st.height, p.Z)
end

function SnakeBoss.stormDone(spray: number): number
	local st = SnakeBoss.STORM
	return st.fire + spray + st.cool
end

-- The Sidewinder's stream, `t` seconds in: how many of its rounds are due
-- (it opens STRAFE.fire into the run and streams on to the run's end) ...
function SnakeBoss.strafeDue(t: number, _enraged: boolean): number
	local f = SnakeBoss.STRAFE
	return SnakeBoss.streamDue(t - f.windup - f.fire, f.run - f.fire)
end

-- ... and whether it is firing.
function SnakeBoss.strafeFiring(t: number, _enraged: boolean): boolean
	local f = SnakeBoss.STRAFE
	local since = t - f.windup - f.fire
	return since >= 0 and since < f.run - f.fire
end

function SnakeBoss.strafeDone(): number
	local f = SnakeBoss.STRAFE
	return f.windup + f.run + 0.3
end

-- The brood's streams, `t` seconds in: how many of its rounds are due ...
function SnakeBoss.broodDue(t: number, enraged: boolean): number
	local b = SnakeBoss.BROOD
	return SnakeBoss.streamsDue(t - b.fire, b.stream, if enraged then b.restEnraged else b.rest)
end

-- ... and whether one is under way.
function SnakeBoss.broodFiring(t: number, enraged: boolean): boolean
	local b = SnakeBoss.BROOD
	return SnakeBoss.streaming(t - b.fire, b.stream, if enraged then b.restEnraged else b.rest)
end

function SnakeBoss.noonDone(): number
	local n = SnakeBoss.NOON
	return n.fire + n.stream + n.recover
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
	elseif state == "recover" then
		return 6
	elseif state == "coil" then
		return 8
	elseif state == "brood" then
		return if t < SnakeBoss.BROOD.call then 6 else 8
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
		return if t < SnakeBoss.STRAFE.windup then 8 else 7
	elseif state == "storm" then
		return if t < SnakeBoss.STORM.raise then 6 else 9 -- following the gun across the fan
	elseif state == "noon" then
		return if t < SnakeBoss.NOON.lock then 4 else 16 -- rears up slowly; the head snaps up to stare down the line
	elseif state == "stunned" then
		return 10
	elseif state == "cloudburst" then
		return 6
	elseif state == "quickdraw" then
		return 8
	end
	return 5
end

-- When the way the tail holds the gun must be exact, `t` seconds into
-- `state` (SnakeBossBody.holdGun closes on it from here, exact
-- SnakeBossBody.HOLD_CATCH later): the gatling's aim (bullets leave from
-- gunBase), the storm's (sprayBase, swept across its fan), High Noon's
-- draw, the brood's streams (from gunBase), the whip's lash. Nil: eased.
function SnakeBoss.holdCatchFrom(state: string): number?
	if state == "gatling" then
		return SnakeBoss.GATLING.raise
	elseif state == "brood" then
		return SnakeBoss.BROOD.call
	elseif state == "storm" then
		return SnakeBoss.STORM.raise
	elseif state == "noon" then
		return SnakeBoss.NOON.flash
	elseif state == "quickdraw" then
		return SnakeBoss.QUICKDRAW.raise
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

return SnakeBoss
