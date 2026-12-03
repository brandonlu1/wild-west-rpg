--!strict
--[[
	Judge: The Judge, the second boss fight (user, 2026-12-02: "can we make a
	judge holden boss ... look at the blood meridian and judge holden's feats
	in the book and lets devise a move set", then "lets start working on his
	move set" and "when you are done with his boss fight and the moves and
	the cut scene, put him into the game so i can play test"). An original
	giant: a plain Roblox R6 body scaled up, dressed in accessories, with the
	user's own faces (tools/monsters/judge.py).

	Shared by the server (Server Npc/Judge: what hits) and devices (Client
	JudgeRenderer: the warnings, effects, the cut scene). Numbers are at game
	size. Positions in "root space" are from his HumanoidRootPart (the R6
	torso's middle, ROOT_Y above the ground), -Z ahead, +X his right.

	The fight has two halves (user's idea, 2026-12-02: beat him outside, the
	screen goes black, a cut scene of him playing the fiddle in a hall, then
	everyone is moved into the hall for the end):

	  1. The water hole (ARENA): a pond and a ring of rocks in the desert.
	     He hunts with a rifle, as in the book's only real fight with him.
	       rifle      "Arcadia": shoulders the long rifle; a red sight line
	                  follows the target (AimAt), then locks (the line goes
	                  white, a glint at the muzzle: LockAt) and one heavy
	                  shot goes down it. Break the line behind a rock, or
	                  move once it locks. Enraged: a second shot
	       ledger     opens his ledger and sketches the rock his target hides
	                  behind (LedgerRock: its name) or, in the open, the
	                  ground under them (LedgerAt); snaps it shut and what he
	                  drew bursts. The rock is gone for COVER.back seconds
	       heels      "By the Heels": leans in, a red strip ahead (GrabFrom,
	                  GrabTo), lunges down it and hurls whoever he catches
	       starsteel  heaves a lump of starsteel out of the sand, holds it
	                  overhead while a red disc marks where it lands
	                  (ThrowTo), throws it. It lands as a rock: new cover
	       leap       (both halves; user 2026-12-02: "maybe he has a move
	                  where he jumps?") crouches while a red disc follows
	                  where he will land (LeapTo), leaps (LeapAt: the landing
	                  time) and smashes down: out of the disc, then jump the
	                  shock wall that rolls out from it (LandAt)
	     At no health he falls to one knee (fallen), the screen goes black
	     (curtain: everyone in the fight is moved into the hall), the cut
	     scene plays (cutscene), and the second half starts at full health.

	  2. The hall (HALL): a sealed dance hall with pillars, his fiddle.
	       dance      fiddles on the beat: a ring goes out along the floor
	                  each beat (RingAt1..); jump each as it passes
	       witness    "False Witness": points out one player (Accused); shades
	                  of the hall's crowd rush across the floor down red
	                  lanes that all cross where the accused stands
	       wager      "The Wager": flips a coin (CoinAt); if the players hurt
	                  him enough while it is in the air he loses the bet and
	                  staggers; otherwise he draws as it lands and fires at
	                  everyone he can see (hide behind a pillar)
	       heels      as outside
	     At no health he bows (beaten), the screen goes black (fade) and
	     everyone is back at the water hole.

	States (`State`; `StateAt` = workspace:GetServerTimeNow() it began;
	`Phase` = 1 outside, 2 in the hall): idle, taunt, roam, the moves above,
	stagger, fallen, curtain, cutscene, beaten, fade, gone. `Enraged` under
	ENRAGED of the half's health: he roars first (roar: a blast that throws
	everyone near him off), then shorter rests, a third rifle shot, more beats.

	Fight v2 (user, 2026-12-02: "its really not that hard to dodge his stuff
	even without rolling ... he also doesn't move around very often"): he
	circles closer and faster, rests less, leads his shots, reaches further,
	leaps, jigs toward you as he fiddles.

	Fight v3 (user, 2026-12-03: "a lot of the moves can be dodged or avoided
	by simply standing behind something or far away", "give him more moves
	too, maybe just some simple point gun at player and shoot them, and maybe
	a jump leash smash attack?", "make him more mobile and move around the
	arena, like he could chase us around"). Three new moves, both halves:
	  quickdraw  (v4: fan the hammer, below) the pistol up level and a
	             stream of shots across everyone he can see, sidestepping
	  leash      whirls a noose, a red ring follows where it will fall
	             (LassoTo); thrown in a high arc over any rock (LassoFrom,
	             LassoAt). Caught in the ring (Leashed, LeashAt): yanked
	             toward him, and he leaps on you, the landing disc following
	             you until just before he comes down (LeapTo, LandAt). Dash
	             out of it at the end. Nobody caught: he reels it in
	  chase      points you out (Hunted), then runs you down faster than you
	             can run, turning only so fast: sidestep or dash as he closes
	             and he overshoots. Rocks in his way burst (Smashed, SmashAt)
	             and throw whoever hid behind them
	Cover and distance: hidden from him, he walks round the rock to see you
	(ROAM.flank) and favours the moves that go over or through it; far off,
	he runs at you (ROAM.run); the leap lands over a rock, beside it, not
	short of it. Shorter rests, harder hits, the dance rings cross the hall.

	Fight v4 (user, 2026-12-03: "he is suppsoed to take 4 players to kill and
	should be pretty difficult ... it shouldn't be this easy to 100-0 him
	without taking damage"; health left as it is):
	  - The rifle's laser shot is out of his moves. The quickdraw is now
	    QUICKDRAW, fan the hammer: no sight line, 6 shots (10 enraged), one
	    every 0.17 s, each at the next player he can see.
	  - STOMP: stay on him between moves (10 studs, 0.35 s) and he slams the ground
	    (a closing red ring at his feet, StompAt), then the shock wall.
	  - THREAT: he goes after whoever is hurting him, not just the nearest.
	  - Enraged for the last 60% of each half (was 40%); shorter gaps
	    between moves, quicker tells, shorter recoveries.
]]

local Judge = {}

Judge.TAG = "Judge"
Judge.NPC_TYPE = "Judge" -- its row in Tables.NpcTypes (the first half's health)
Judge.HEALTH_TWO = 4200 -- the second half's

Judge.SCALE = 2.6 -- the R6 body (5 studs to the crown) is this many times bigger: 13 to the crown, 14.8 to the hat
Judge.ROOT_Y = 3 * Judge.SCALE -- the root's height above the ground
Judge.BAR_HEIGHT = 9 -- studs above the root for anything that needs a point over him

local S = Judge.SCALE

-- Fixed hitboxes (Entities shapes), offsets from the root: the body from the
-- feet to the shoulders, and the head.
Judge.HITBOXES = {
	{ name = "Body", size = Vector3.new(4.2, 5.2, 1.5) * S, offset = CFrame.new(0, -0.4 * S, 0) },
	{ name = "Head", size = Vector3.new(1.5, 1.5, 1.4) * S, offset = CFrame.new(0, 1.65 * S, -0.1 * S) },
}

-- Root-space points (R6 size, times SCALE), where the clips put them
-- (tools/animations/judge_clips.py prints them).
Judge.MUZZLE = Vector3.new(0.65, 0.71, -3.06) * S -- the rifle's muzzle, shouldered (RifleAim)
Judge.EYE = Vector3.new(0, 1.55, -0.5) * S -- what he sees from (the ledger picks hidden players by it)
Judge.GRAB = Vector3.new(1.09, -0.4, -2.81) * S -- his right hand at the end of the lunge (GrabFling)
Judge.OVERHEAD = Vector3.new(0, 2.7, 0.1) * S -- the starsteel held over his head (Heave)
Judge.HAND = Vector3.new(0.96, 0.64, -1.57) * S -- his right hand as he flicks the coin (Flip)
Judge.PISTOL = Vector3.new(1.5, 0.62, -2.4) * S -- the pistol's muzzle, drawn (Draw, PistolAim)
Judge.LASSO = Vector3.new(1.63, 0.17, -1.95) * S -- his right hand as the noose leaves it (LassoThrow)
Judge.FIDDLE = Vector3.new(-0.78, 1.15, -1.15) * S -- where the bow meets the strings (judge_clips.py contact_point, the Fiddle pose)

Judge.ENRAGED = 0.6 -- share of the half's health (v4; v3 0.4): enraged for the last 60%

-- The water hole: ahead and right of the spawn, 220 right of Old
-- Rattlebarrel's sand (both 380 ahead), clear of the yard, the dens and town.
Judge.ARENA = {
	offset = Vector3.new(220, 0, -380),
	radius = 62, -- the sand; he stays inside this
	aggro = 54, -- a living player this close to the middle wakes him
	leash = 84, -- he lets go of a player this far out
	calm = 8, -- seconds with nobody to fight before he heals and goes back
	respawn = 90, -- seconds gone after he is beaten
	pond = { at = Vector3.new(-16, 0, 10), radius = 12 }, -- from the middle
}

-- The rocks round the water hole: real cover (Shared Boulder, solid).
-- `places`: { bearing in degrees from the entrance side, distance }.
Judge.COVER = {
	radius = 4.8,
	back = 20, -- seconds a burst rock is gone
	rise = 1.2, -- seconds it takes to rise back out of the sand (devices)
	places = {
		{ 20, 30 }, { 62, 38 }, { 105, 27 }, { 150, 36 }, { 200, 30 }, { 245, 40 }, { 290, 28 }, { 335, 37 }, { 0, 46 }, { 180, 48 },
	},
}

Judge.TAUNT = { duration = 2.6 }

Judge.ROAM = {
	keep = 16, -- studs off the target he circles at (v2 20, v1 30)
	step = 0.45,
	flip = 0.1,
	speed = 20, -- (v2 17, v1 12)
	run = 27, -- (v3) running: his target is far off or hidden from him (a player runs 18)
	runFrom = 42, -- studs: farther off than this, he runs at them
	flank = { 0.7, 1.4, 2.1, math.pi }, -- hidden: radians round the target he tries for a spot that sees them
	wander = 7,
	gap = { 0.25, 0.55 }, -- seconds between moves (v3 0.45 to 0.9, v2 0.6 to 1.2, v1 1.0 to 1.8)
	gapEnraged = { 0.08, 0.3 }, -- (v3 0.2 to 0.5, v2 0.3 to 0.7)
	ready = 0.25,
}

-- His own walk clip covers this many studs a loop at speed 1 (judge_clips.py
-- WALK_STUDS at R6 size, times SCALE): the clip's speed is his speed over this.
Judge.WALK_STRIDE = 4 * 2.6
-- The run (judge_clips.py RUN_SPEED, studs a second at speed 1; v2 2026-12-03,
-- the bounding stomp with bent knees): played instead of the walk from
-- RUN_FROM studs a second. A foot comes down every RUN_STEP studs (RUN_SPEED
-- times RUN_STEP's seconds), for the footfalls.
Judge.RUN_STRIDE = 7.6 * 2.6
Judge.RUN_STEP = 3.04 * 2.6

-- His duster's tails (JudgeRenderer/Coat; user 2026-12-03: "it should fly
-- behind as if he's super fast"). Each frame every tail points into the wind
-- he makes as he moves, hanging down when he is still. Angles in degrees.
-- tools/animations/judge_clips.py coat_preview mirrors this for the renders.
Judge.COAT = {
	gust = 10, -- studs a second of wind that blow the tails out to 45 degrees (a walk 50, his run 71, a leap near level)
	follow = 12, -- how fast they catch up with the wind (per second; no overshoot)
	backMost = 118, -- past level: as he drops they fly up behind him
	forwardMost = 10, -- wind from behind can only push them a little between his legs
	clear = 0.15, -- R6 studs the hem keeps off the ground (a deep crouch spreads them out behind)
	clearLegs = 0.1, -- R6 studs the tails keep behind his knees and heels, the side flaps outside them
	full = 30, -- studs a second that count as full speed for the curl, flare and flutter
	curl = 18, -- the lower tail curls this much further back at full speed
	flare = 12, -- the side flaps flare out this much at full speed
	sideBack = 0.9, -- the side flaps sweep back (in their own plane) this share of the tail's angle
	sideBackMost = 70,
	flutter = { 6, 3 }, -- two quick waves at full speed, the lower tail half as much again
	flutterRate = { 13, 21 }, -- radians a second
}
Judge.RUN_FROM = 22.5

Judge.RIFLE = {
	raise = 0.6, -- the rifle comes up to the shoulder
	track = 0.95, -- the sight line follows the target (v1 1.25)
	lock = 0.35, -- locked: the line goes white, the glint; the shot goes at the end (v1 0.45)
	again = 0.45, -- each later shot tracks this long, then locks again
	lead = 0.4, -- while tracking he aims where the target will be this many seconds on: keep running one way and you run into it
	recover = 0.75,
	minRange = 14,
	maxRange = 125,
	height = 2.4, -- aims this far above the target's feet: the chest
	gun = { damage = 38, range = 200, bulletSpeed = 520, bulletDrop = 0, headshot = 1, weight = "Gunshot" }, -- (v2 32)
}

-- A gun move's timings (RIFLE or QUICKDRAW): when shot `i` locks and fires,
-- seconds into the move. The first tracks `raise + track`, each later one
-- `again` after the shot before.
function Judge.lockAt(g: any, i: number): number
	local first = g.raise + g.track
	return if i == 1 then first else first + (i - 1) * (g.lock + g.again)
end

function Judge.fireAt(g: any, i: number): number
	return Judge.lockAt(g, i) + g.lock
end

function Judge.rifleShots(enraged: boolean): number
	return if enraged then 3 else 2
end

function Judge.rifleLock(i: number): number
	return Judge.lockAt(Judge.RIFLE, i)
end

function Judge.rifleFire(i: number): number
	return Judge.fireAt(Judge.RIFLE, i)
end

function Judge.rifleDone(enraged: boolean): number
	return Judge.rifleFire(Judge.rifleShots(enraged)) + Judge.RIFLE.recover
end

-- The rifle (above) is out of his moves (user, 2026-12-03: "i dont think we
-- need the 'laser power shot' move"); its code stays for now.

-- Fan the hammer (both halves; v4, user 2026-12-03: "one where he literally
-- gets into the pistol aiming animation that we made and starts shooting at
-- us"): the pistol up level (PistolAim) and a stream of shots, no sight line;
-- each goes at the next player he can see (his target first), so a group
-- is all under fire. He sidesteps round his target as he shoots. Bullets
-- are fast but not instant, aimed a little ahead with some scatter: keep
-- changing direction, or get behind a rock.
Judge.QUICKDRAW = {
	draw = 0.35, -- the pistol comes up; the hammer clicks back (the only tell)
	every = 0.17, -- seconds between shots (the left hand fanning)
	shots = 6, -- a cylinder
	shotsEnraged = 10,
	lead = 0.15, -- seconds ahead of a running player
	scatter = 1.6, -- studs either side the shot lands
	strafe = 11, -- studs a second, sidestepping round the target
	far = 50, -- farther off than this he closes in as he sidesteps
	cone = 75, -- degrees either side of his facing: who the next shot can go at
	fire = 60, -- degrees: a shot leaves at its player only this near his facing; past it, straight ahead
	recover = 0.35,
	maxRange = 170,
	gun = { damage = 9, range = 220, bulletSpeed = 380, bulletDrop = 0, headshot = 1, weight = "Gunshot" },
}

function Judge.quickdrawShots(enraged: boolean): number
	return if enraged then Judge.QUICKDRAW.shotsEnraged else Judge.QUICKDRAW.shots
end

-- When shot `i` goes, seconds into the move.
function Judge.quickdrawShot(i: number): number
	return Judge.QUICKDRAW.draw + (i - 1) * Judge.QUICKDRAW.every
end

function Judge.quickdrawDone(enraged: boolean): number
	return Judge.quickdrawShot(Judge.quickdrawShots(enraged)) + Judge.QUICKDRAW.recover
end

-- The stomp (v4): stand next to him between moves and he slams both fists
-- down at once: a red ring at his feet closes for `windup`, then the slam
-- (thrown out) and the leap's shock wall rolling out to jump. Not again for
-- `cooldown` seconds.
Judge.STOMP = {
	near = 10, -- studs: a player this close (under the hall's 12-stud circling, ROAM.keep * 0.75)
	dwell = 0.35, -- for this long, between moves, sets it off: staying on him, not passing
	windup = 0.32, -- he coils (LeapCrouch)
	radius = 16,
	damage = 26,
	throw = 115,
	recover = 0.45,
	cooldown = 3.2,
	cooldownEnraged = 2.0,
}

-- Who he goes after (v4): whoever hurt him most in the last `window`
-- seconds counts `studsPerDamage` closer per point of damage, so a player
-- shooting from far off draws him over; the target he has counts 0.7 of
-- its distance and `stick` studs closer, so he doesn't flick between
-- players near him on single hits.
Judge.THREAT = {
	window = 6,
	studsPerDamage = 0.25,
	most = 60, -- studs: no player counts more than this much closer
	stick = 6,
}

Judge.LEDGER = {
	open = 0.6, -- the ledger comes out and opens
	sketch = 0.9, -- drawing: the ink outline grows over the rock (v3 1.1, v2 1.3, v1 1.9)
	recover = 0.35, -- (v3 0.5)
	rockBlast = 15, -- studs round a sketched rock (v2 14, v1 11)
	groundBlast = 13, -- round a mark on open ground (v1 9)
	damage = 34, -- (v2 30)
	throw = 60, -- studs a second (Movement Knock)
	reach = 95,
}

function Judge.ledgerSnap(): number
	return Judge.LEDGER.open + Judge.LEDGER.sketch
end

function Judge.ledgerDone(): number
	return Judge.ledgerSnap() + Judge.LEDGER.recover
end

Judge.HEELS = {
	windup = 0.52, -- leaning in, the strip shows (v3 0.65, v1 0.8)
	aimUntil = 0.34, -- the strip follows the target until here (v3 0.42)
	lunge = 0.3, -- down the strip: whoever the hand reaches is caught and hurled
	recover = 0.5, -- (v3 0.8)
	length = 28, -- the strip, from his feet (v1 20)
	width = 10,
	travel = 16, -- studs he steps in the lunge (v1 9)
	damage = 32, -- (v2 28)
	throw = 115, -- studs a second (Movement Knock), out to his right
	minRange = 0,
	maxRange = 26,
}

function Judge.heelsDone(): number
	local h = Judge.HEELS
	return h.windup + h.lunge + h.recover
end

Judge.STARSTEEL = {
	heave = 0.8, -- bends and pulls it out of the sand
	hold = 0.55, -- overhead; the disc shows from `warn`
	warn = 0.5,
	flight = 1.0,
	recover = 0.4, -- (v3 0.6)
	radius = 15, -- (v1 12)
	damage = 34, -- (v2 30)
	throw = 70,
	lead = 0.85, -- aims ahead of a moving target by this share of the flight
	arc = 26, -- studs the flight rises over the straight line
	shard = 3.4, -- the rock it lands as (Shared Boulder radius)
	shardFor = 16, -- seconds it stays
	minRange = 16,
	maxRange = 85,
}

function Judge.starsteelThrow(): number
	local s = Judge.STARSTEEL
	return s.heave + s.hold
end

function Judge.starsteelDone(): number
	return Judge.starsteelThrow() + Judge.STARSTEEL.recover
end

-- Where the starsteel is `p` (0 to 1) of the way from `from` to `to`.
function Judge.arc(from: Vector3, to: Vector3, p: number): Vector3
	local lift = Judge.STARSTEEL.arc * 4 * p * (1 - p)
	return from:Lerp(to, p) + Vector3.new(0, lift, 0)
end

-- Between the halves.
Judge.FALL = {
	kneel = 2.4, -- fallen: down on one knee, his hurt face
	black = 1.3, -- curtain: the screen goes black (devices fade over `fade`); everyone is moved at `move`
	fade = 0.8,
	move = 1.0,
}

-- The cut scene (devices): seconds from its start. He plays the fiddle on the
-- stage in the lamplight; the camera comes in from the door, then low on his
-- grin, then he points the bow at it.
Judge.CUT = {
	duration = 11.5,
	shots = {
		{ from = 0, to = 4.4 }, -- wide, from the door, coming in
		{ from = 4.4, to = 8.0 }, -- low, circling his face
		{ from = 8.0, to = 10.8 }, -- he lowers the fiddle and points the bow: pushing in
	},
	out = 10.8, -- fades to black from here, then the fight
	inFade = 0.9, -- the first shot fades in from black
}

-- The hall: sealed, under the desert floor below the water hole, so nobody
-- outside sees it and nobody walks in or out (the curtain moves people).
-- Its middle, on its floor, is the arena's middle plus `offset`. The stage
-- is at -Z, the doors at +Z.
Judge.HALL = {
	offset = Vector3.new(0, -300, 0),
	width = 150, -- x
	length = 112, -- z
	height = 48,
	stageZ = -40, -- his place on the stage
	doorZ = 44, -- where players arrive
	leash = 90,
	pillars = { { -32, -12 }, { 32, -12 }, { -32, 20 }, { 32, 20 }, { 0, 4 } }, -- cover, x z from the middle
	pillarSize = Vector3.new(6, 48, 6),
	lamps = { { -50, -30 }, { 0, -30 }, { 50, -30 }, { -50, 16 }, { 0, 24 }, { 50, 16 } },
}

Judge.DANCE = {
	windup = 0.7, -- the fiddle comes up (v3 0.9)
	beat = 0.45, -- seconds between rings (v1 0.55)
	beats = 8,
	beatsEnraged = 12,
	speed = 36, -- studs a second a ring spreads (v1 30)
	walk = 9, -- studs a second he jigs toward his target as he plays
	band = 3.2, -- studs: a ring is this wide; on the ground inside it as it passes, you are hit
	reach = 120, -- studs out a ring goes before it fades: the whole hall (v2 75)
	clear = 2.0, -- studs a player's root must be above its standing height to jump one
	damage = 22, -- (v2 18)
	throw = 34,
	after = 0.7,
}

function Judge.danceBeats(enraged: boolean): number
	return if enraged then Judge.DANCE.beatsEnraged else Judge.DANCE.beats
end

-- When ring `i` leaves him, seconds into the dance.
function Judge.ringAt(i: number): number
	return Judge.DANCE.windup + (i - 1) * Judge.DANCE.beat
end

function Judge.danceDone(enraged: boolean): number
	local d = Judge.DANCE
	return Judge.ringAt(Judge.danceBeats(enraged)) + d.reach / d.speed * 0.5 + d.after
end

Judge.WITNESS = {
	point = 0.9, -- he points out the accused; the lanes are laid at the end of this
	warn = 0.8, -- the lanes show
	rush = 0.55, -- seconds a shade takes down its lane
	stagger = 0.13, -- between shades
	shades = 7, -- (v1 5)
	width = 6,
	damage = 24, -- (v2 20)
	throw = 45,
	after = 0.6,
}

function Judge.witnessRun(i: number): number
	local w = Judge.WITNESS
	return w.point + w.warn + (i - 1) * w.stagger
end

function Judge.witnessDone(): number
	local w = Judge.WITNESS
	return Judge.witnessRun(w.shades) + w.rush + w.after
end

Judge.WAGER = {
	flip = 0.45, -- the coin leaves his thumb here
	air = 1.9, -- up and down again
	rise = 26, -- studs over his hand at the top
	breakDamage = 280, -- the players hurt him this much while it is up: he loses the bet
	damage = 36,
	bulletSpeed = 700,
	gap = 0.12, -- seconds between his shots at each player
	stagger = 2.6, -- lost the bet: stunned this long
	recover = 0.8,
}

function Judge.wagerLands(): number
	return Judge.WAGER.flip + Judge.WAGER.air
end

-- The coin's height over his hand `t` seconds into the wager.
function Judge.coinHeight(t: number): number
	local w = Judge.WAGER
	local p = math.clamp((t - w.flip) / w.air, 0, 1)
	return w.rise * 4 * p * (1 - p)
end

-- The leap: he crouches, the disc follows where he will land until
-- `aimUntil`, he leaps at `crouch` and lands `flight` later; the slam hits
-- everyone in the disc, then a shock wall rolls out you must jump.
Judge.LEAP = {
	crouch = 0.6, -- (v3 0.75)
	aimUntil = 0.48, -- (v3 0.6)
	flight = 0.9, -- in the air
	smash = 0.55, -- fists down after landing
	recover = 0.45, -- (v3 0.7)
	lead = 0.5, -- aims this many seconds ahead of a moving target
	radius = 15, -- the slam
	damage = 40, -- (v2 34)
	throw = 95,
	minRange = 18,
	maxRange = 95, -- (v2 80)
	-- (v3) He leaps over a rock, not short of it: the landing is kept this many
	-- studs past the rock's own radius (his body is 5 across), on the far side
	-- if that is where his target is. The hall's pillars still stop him short.
	clear = 7,
	wave = { speed = 52, band = 3.4, reach = 46, clear = 2.0, damage = 16, throw = 45, height = 3.2 },
}

function Judge.leapLand(): number
	return Judge.LEAP.crouch + Judge.LEAP.flight
end

function Judge.leapDone(): number
	return Judge.leapLand() + Judge.LEAP.smash + Judge.LEAP.recover
end

-- The leash (both halves; the book's judge leads the idiot about on a rawhide
-- leash). Seconds into the move: the noose goes round until `whirl`, the ring
-- following the target until `aimUntil`; thrown, it falls `flight` later.
-- Caught: hurt, yanked toward him (Movement Knock: no dash or roll while it
-- carries you); `hop` later he leaps on you, the landing following you until
-- `homeUntil` before he comes down `air` after leaving.
Judge.LEASH = {
	whirl = 0.8, -- (v3 0.95)
	aimUntil = 0.62, -- (v3 0.75)
	lead = 0.45, -- seconds ahead of a moving target the ring is put
	flight = 0.4, -- the noose in the air
	arc = 18, -- studs it rises over the straight line: over any rock
	radius = 6.5, -- the ring: inside it as the noose falls, you are caught
	damage = 8,
	pull = 28, -- studs the yank drags you toward him at most
	keep = 12, -- and never closer to him than this
	hop = 0.25,
	air = 0.75,
	homeUntil = 0.35,
	slam = 12,
	slamDamage = 40,
	throw = 95,
	reel = 0.7, -- nobody caught: reeling it in
	recover = 0.5, -- (v3 0.75)
	minRange = 14,
	maxRange = 75,
}

-- How far a Movement Knock push carries a character for each stud a second
-- of it (it eases out over Config.Knock.duration, 0.55 s: the push times
-- duration / 3).
Judge.KNOCK_CARRY = 0.55 / 3

function Judge.leashLands(): number
	return Judge.LEASH.whirl + Judge.LEASH.flight
end

function Judge.leashLaunch(): number
	return Judge.leashLands() + Judge.LEASH.hop
end

function Judge.leashSmash(): number
	return Judge.leashLaunch() + Judge.LEASH.air
end

-- Where the noose is `p` (0 to 1) of the way from his hand to the ring.
function Judge.noose(from: Vector3, to: Vector3, p: number): Vector3
	return from:Lerp(to, p) + Vector3.new(0, Judge.LEASH.arc * 4 * p * (1 - p), 0)
end

-- The chase (both halves): he points out his target, then runs them down,
-- turning at most `turn` radians a second. Whoever he runs into is bowled
-- over; he stops once he has his target or after `run`, skidding.
Judge.CHASE = {
	windup = 0.55, -- he points them out (v3 0.7)
	run = 3.6, -- seconds at most
	runEnraged = 4.6,
	speed = 29, -- studs a second (a player runs 18, dashes 14 studs in 0.18 s)
	turn = 1.9, -- at 29 studs a second: a turn about 15 studs across
	reach = 9, -- studs ahead of his middle he catches at
	width = 11, -- studs across
	damage = 30,
	throw = 120,
	smash = 6, -- studs: a rock this close ahead of him (past its radius) bursts
	shards = 5, -- studs past the rock's radius: whoever hid there is hit by it
	shardDamage = 16,
	shardThrow = 70,
	skid = 0.35, -- the run's end: he slides on this long
	recover = 0.4, -- (v3 0.6)
	minRange = 22,
	maxRange = 130,
}

function Judge.chaseRun(enraged: boolean): number
	return if enraged then Judge.CHASE.runEnraged else Judge.CHASE.run
end

-- The roar as he is first enraged: at `blast` everyone within `radius` is
-- thrown off him.
Judge.ROAR = {
	duration = 2.0,
	blast = 0.75,
	radius = 26,
	damage = 12,
	throw = 120,
}

Judge.BEATEN = {
	bow = 3.0, -- he lowers the fiddle and bows
	black = 1.6, -- fade: black, everyone back outside at `move`
	move = 1.0,
}

-- Which face he wears (the head's TextureID; tools/monsters/judge_face.py).
function Judge.faceFor(state: string): string
	if state == "taunt" or state == "dance" or state == "cutscene" or state == "wager" or state == "witness"
		or state == "roar" or state == "leap" or state == "leash" or state == "chase" or state == "quickdraw"
		or state == "stomp" then
		return "grin"
	elseif state == "fallen" or state == "stagger" or state == "beaten" then
		return "hurt"
	end
	return "calm"
end

-- Angles round the vertical: 0 is +Z, a quarter turn is +X.
function Judge.dirOf(angle: number): Vector3
	return Vector3.new(math.sin(angle), 0, math.cos(angle))
end

function Judge.bearing(offset: Vector3): number
	return math.atan2(offset.X, offset.Z)
end

-- The ground under the root.
function Judge.base(rootCFrame: CFrame): CFrame
	return rootCFrame * CFrame.new(0, -Judge.ROOT_Y, 0)
end

-- The hall's middle, on its floor, for an arena middle.
function Judge.hallCentre(arenaCentre: Vector3): Vector3
	return arenaCentre + Judge.HALL.offset
end

return Judge
