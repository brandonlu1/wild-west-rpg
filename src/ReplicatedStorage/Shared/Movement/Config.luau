--!strict
--[[
	Movement config: every movement number and clip in one place.

	The Western clips are written in tools/animations/make_clips.py and were
	uploaded on 2026-11-29 under the experience owner's account. Idle, walk,
	run, the dashes, the roll and the pistol aim and fire use them; jump, fall,
	climb, swim and sit use Roblox's default R15 clips. Swap an id here when a
	clip is replaced; nothing else changes. A slot set to nil falls back as noted.

	The design's rules (Tools and weapons page, Anime look page):
	  - Everyone can dash: a quick burst in any direction every 3 s, no invincibility.
	  - Snappy anime timing on signature moves, never on walking. Clips must
	    still bend elbows and knees (the higher DevEx rate needs it).
	  - Animation layers: Idle, Movement, then Action for the dash; Action2 to
	    Action4 stay free for guns, so a shot can play over a run.
]]

local Config = {}

-- How many pistols the Equip input draws. 1 (user, 2026-11-30: "lets focus on
-- one hand for now"): only the right pistol, pulled out of its holster by the
-- DrawPistol clip, with the one-pistol aim and shot; the left one stays
-- holstered. 2 brings back the two-gun set (DrawGuns with its spin, TwoGunAim,
-- DoubleShot). It picks clips in Config.Set and numbers in Config.Gun and
-- Config.Equip below.
local PISTOLS = 1

-- The clip library: every Western clip by name, whether or not the game is
-- using it right now. `speed` is the ground speed a walk or run was built
-- for (studs a second). `Config.Set` below picks which ones play.
Config.Library = {
	-- The anime set: a pistol in each hand (2026-11-30).
	animeIdle = { id = 134555592621871 }, -- standing easy, pistols loose
	animeWalk = { id = 138184811298233, speed = 6 }, -- light and upright, free arm swing, planted feet
	animeSprint = { id = 76890805776135, speed = 18 }, -- leaning, hips high, pistols swept back, planted feet
	animeJump = { id = 95128309125012 }, -- the leap: one knee driven up, pistols swept back
	animeFall = { id = 125731407075755 }, -- knees tucked, arms flung out
	animeLand = { id = 139828613783840 }, -- deep landing, one foot ahead, a hand reaching down
	twoGunAim = { id = 112144550476724 }, -- both arms straight out, right gun level, left a little lower
	doubleShot = { id = 115043569200036 }, -- snap and hold: right gun, recoil, whip round, left gun
	gunSpin = { id = 122978897778566 }, -- a pistol spin now and then on the walk (right arm)
	drawGuns = { id = 123305007278907 }, -- hands to the hip holsters, pistols up with one forward spin
	holsterGuns = { id = 80022833788964 }, -- one backward spin, pistols dropped into the holsters
	-- One pistol, right hand (2026-11-30).
	-- (For earlier holster spots. Hung out from the hip, where a hanging hand
	-- is: draw 119165378549265, holster 114768856091692. Flat on the thigh at
	-- hand height: draw 74011782962684, holster 122157664130337.)
	drawPistol = { id = 76126986372893 }, -- hand up and in to the grip at the waist, pistol pulled out along its barrel, rocked level, pushed out
	holsterPistol = { id = 113354511702023 }, -- the draw backwards: tipped over the holster, slid in, hand off
	oneGunAim = { id = 74311515483784 }, -- the two-gun aim's right arm alone, gun side leading
	oneGunShot = { id = 90074598420029 }, -- snap and hold: punch out, recoil, settle
	crouchIdle = { id = 136497320350343 }, -- hips low, one foot ahead, the other on its toes
	crouchWalk = { id = 88906455074854, speed = 3 }, -- short careful steps, planted feet
	slide = { id = 129524738174215 }, -- on the side of the body: rolled onto the left hip, lead leg straight, left hand down, gun arm ahead
	-- (Earlier slides: seated, feet first with a straight lead leg, 109560623453281;
	-- and the first, sat higher with the lead knee bent about 75 degrees, 129912556067775.)
	-- The pistol out (2026-11-30): its own idle and run, played while Armed.
	-- (Idles for earlier holster spots: hung out from the hip 140021212535064;
	-- flat on the thigh at hand height 82547014836940.)
	pistolIdle = { id = 129142729141834 }, -- gun side a little ahead, pistol low in front, left hand on the holstered pistol
	gunslingerRun = { id = 109616438877348, speed = 18 }, -- the sprint's legs, more twist and bounce, pistol up in front on a right-angle arm, left arm pumping
	-- The second pistol look (2026-11-30, user: a cooler idle, an aim that
	-- turns the body, slides for every direction, a new run).
	gunslingerIdle = { id = 129929185941395 }, -- both arms hanging and the pistol pointing down; every few seconds it is flipped up to stand beside the head, then back
	duelAim = { id = 77777519793943 }, -- on the move: chest turned 44 degrees so the gun shoulder leads, arm straight out, head turned to look down it (upper body)
	duelAimStand = { id = 84499041702305 }, -- standing: side on (hips 34, chest 68 degrees), right foot ahead, left arm hanging behind (whole body)
	duelShot = { id = 126494131674540 }, -- the shot from duelAim: punch out, recoil, hold, settle
	duelShotStand = { id = 91732322635622 }, -- the same shot built for duelAimStand's turned hips
	-- (First version, forearms level at chest height, elbows out, shoulders
	-- twisting hard: 75448985160078. The user called it crab walking.)
	powerRun = { id = 105784085275596, speed = 18 }, -- the sprint's planted legs and lean, arms pumping close to the body
	slidePistol = { id = 115608277231023 }, -- the slide on the side of the body with the gun arm folded up, pistol pointing at the sky
	slideAim = { id = 98621934160194 }, -- gun up, sliding the way it faces: on one knee, the other foot out in front
	slideAimLeft = { id = 126376457322379 }, -- gun up, sliding to its left: left leg stretched out along the ground, right folded under, tipped back
	slideAimRight = { id = 131222257337444 }, -- the same to its right
	slideAimBack = { id = 89438010508376 }, -- gun up, sliding backward: right leg stretched out in front with the heel dug in
	-- Side steps (2026-11-30): walking any way while facing the crosshair.
	-- All at the walk's ground speed, feet planted. The legs are turned at
	-- the hip joints toward the way they are going and walk heel to toe along
	-- it, stepping across each other; the hips stay level and facing ahead
	-- for the aim on top. (The first versions were a wide low shuffle with
	-- the feet pointing ahead, which the user called crab walking: right
	-- 128979667733168, left 80504678964245, ahead-right 106243741342876,
	-- ahead-left 78675237613425.)
	strafeForward = { id = 134377402321087, speed = 6 }, -- straight ahead with level hips (the everyday walk sways them, and the aim with them); in reverse, straight back
	strafeRight = { id = 119711456748817, speed = 6 }, -- straight to the right, legs turned 70 degrees
	strafeLeft = { id = 70994738182842, speed = 6 }, -- its mirror
	strafeForwardRight = { id = 92543755883808, speed = 6 }, -- ahead and right at 45 degrees, legs turned 36; in reverse, back and left
	strafeForwardLeft = { id = 112342926266219, speed = 6 }, -- its mirror; in reverse, back and right
	-- Pistol runs, both out of use (user, 2026-11-30: "for now, lets get rid
	-- of the pistol running animation too"); armed characters use the run.
	pistolSprint = { id = 122656250506940, speed = 18 }, -- the sprint's legs and lean, left arm pumping, gun arm swept back behind the hip
	reloadPistol = { id = 134654672637714 }, -- pistol snapped up and open at the chest, left hand presses rounds home twice, flicked shut, one spin (upper body)
	-- Burst Fire (2026-12-01): fanning the hammer from the hip, three shots.
	-- The first upload, 87727765604161, has the pistol too high: out of use.
	burstFire = { id = 91731935039358 }, -- pistol level at the waist above the holster, shoulders hunched over it, the left hand chops the hammer back three times (upper body)
	-- Brands, the ultimates (2026-11-30). Whole body, on the top layer; the
	-- simulation spins the character, so these are held poses.
	dustDevilRise = { id = 128850508694684 }, -- lifting off: knees pulled up, shoulders curled in, a pistol upright beside each side of the face
	dustDevilSpin = { id = 114464750444542 }, -- floating, one knee up and the other leg trailing, arms flung out to the sides, each pistol kicking up as it fires (0.2 s loop: right, then left)
	hailstormShot = { id = 131698322559081 }, -- the whole Hailstorm (2.6 s): feet planted wide, the gatling swung round to the hip, tipped up at the sky and shaking through the spray, lowered, standing
	-- The 2026-12-01 Legendaries (tools/animations/make_clips.py), whole body:
	ghostTrainShot = { id = 108917103398836 }, -- Ghost Train (2.8 s): the revolver thrust at the sky, the free arm pointing down the line, the shot throws it back, then braced holding the hat on while the train runs, the gun signalling down the track
	roundupThrow = { id = 107764211729662 }, -- Roundup (3.5 s): the lasso whirled overhead three turns, thrown with a lunge, both hands yank it back, tugging through the hold, heaved overhead and slammed down
	deadMansHand = { id = 104397310091693 }, -- Dead Man's Hand (2.6 s): the cards fanned beside the face, flung out wide, the pistol drawn and five shots sweeping across, holstered
	sheriffStarThrow = { id = 139754254000439 }, -- Sheriff's Star (1.3 s): the star off the chest, swung out, wound across the body and thrown like a discus
	flashDraw = { id = 83820748704725 }, -- Flash Draw (1.65 s): hand on the grip, coiled, the dash bent double, skidded to a stop with the gun out, holstered, a touch of the hat brim
	gunKata = { id = 133206991781275 }, -- Gun Kata (2.7 s): both hands to the holsters, coiled with the guns up by the face; six point-blank jump poses of 0.2 s (lunge, upside down, slide, crossed X, barrel roll, back to back; BrandController.GunKataArt poses a double with them); landed, both guns twirled and holstered with a click
	ironDeputy = { id = 101639750416315 }, -- Iron Deputy (1.2 s): the tripod off the back over the right shoulder, swung over and slammed down, then the hat tipped to it
	curtainCall = { id = 130366581831765 }, -- Curtain Call (3.45 s): down on one knee, the long rifle off the back and shouldered; four heavy shots, each kicked back and re-sighted, the last after a held breath with the biggest kick; back over the shoulder and up
	highNoon = { id = 114154473377106 }, -- High Noon (3.7 s): squared up, the hand hovering over the gun through three bells, the head coming up each time; drawn from the hip and fired, kicked up, held, the barrel up by the face, holstered, a tip of the hat
	inkBrand = { id = 112987421233176 }, -- Ink Brand (2.45 s): drawn low at the dirt, six shots fanning the hammer with the left palm while sweeping right to left, holstered; the left hand's two fingers raised before the face (the seal), thrust forward as the ink erupts
	ricochet = { id = 88205881508333 }, -- Ricochet (2.4 s): drawn and flipped up by the face, the head turned away, a no-look shot from the hip, the barrel back up by the face while the bolt works, holstered
	lightsOut = { id = 136758108867629 }, -- Lights Out (1.6 s): coiled low, the dash bent forward with the gun arm driving ahead (the simulation moves the body), jammed in and fired, kicked, the follow-through held, holstered
	-- The ranged Wild West set (2026-12-02)
	buzzardCircle = { id = 115058294293081 }, -- Buzzard Circle (1.4 s): the gun thrust high over the spot, the left hand on the hat brim, looking up; the shot; brought down to point at the spot, holstered
	hotIron = { id = 128144341096617 }, -- Hot Iron (1.5 s): feet wide, the gun straight up, the left arm pointing at the spot; the shot thrown back; gathered overhead and brought down like a gavel as the iron lands, holstered
	blackGold = { id = 103884252734663 }, -- Black Gold (2.25 s): a shot into the dirt; stepped back under the oil rain, the hand at the hat brim; a slow steady aim, the second shot, the barrel up by a face turned from the fire, holstered
	telegraphLine = { id = 131199648589682 }, -- Telegraph Line (1.55 s): a shot to each side of the spot, swung between them; the barrel up while the left hand taps a key (dot, dot, dash), holstered
	collateralDamage = { id = 118949910972082 }, -- Collateral Damage (1.55 s): the shotgun swung up and braced, one slug, thrown back and skidding (the simulation moves the root), caught on the back foot, broken open and laid on the shoulder
	powderKeg = { id = 116034882456937 }, -- Powder Keg (2.0 s): the keg set down, kicked away, drawn on and shot, thrown back by the blast with an arm over the face
	deadeyeShot = { id = 80439907318112 }, -- the whole Deadeye (2.55 s): down on the right knee, rifle off the back over the shoulder, shouldered, the long charge ending tucked into the stock, thrown back and shaking through the beam, rifle back over the shoulder, standing (the first, with a 0.5 s charge: 83664867845131)
	-- Played on a target when it is hit (the client's EffectsHud), not on the player.
	hitFlinch = { id = 110524469431426 }, -- chest snapped back, head whipped, knees giving, then settling
	-- (Replaced versions of this set. First try: walk 107913771994770, run
	-- 101989400377185, aim 84005982243498, double shot 88015223021405, spin
	-- 81530773144764. Second: a sprint that sat too low, 138394352432580; an aim
	-- and double shot with solved arms that looked twisted, 101158319080661 and
	-- 134588704809972; spin 130276715381915.)

	-- Weapons (2026-12-01; tools/animations/weapons, review reel in README
	-- "Animations"). "Stand" clips are whole body on bladed hips; the others
	-- are upper body over the walk. Each clip's props and its shot/hit/throw
	-- moments are listed in the generator (common.py CLIPS). The rifle's and
	-- the shotgun's are played by the long gun (key 2) through their rows in
	-- Tables.Guns (`clips`); Config.LongGunSlots below.
	-- Rifle (lever action).
	rifleAimStand = { id = 131556141226326 }, -- bladed, stock in the shoulder, cheek on it, left hand on the forend (loops)
	rifleShotStand = { id = 89468241244317 }, -- kick snaps the muzzle up, hold, lever worked, settle (shot at 0.02 s)
	rifleAim = { id = 89317993604360 }, -- the same aim on the move, chest doing the turn (upper body, loops)
	rifleShot = { id = 71860767955908 }, -- the shot from rifleAim (upper body)
	rifleIdle = { id = 95668960519984 }, -- low ready, then now and then the rifle rested on the shoulder (loops)
	rifleDraw = { id = 104411614465016 }, -- off the back over the shoulder, a spin-cock, to low ready (upper body)
	rifleHolster = { id = 126917408325923 }, -- back over the shoulder onto the back (upper body)
	rifleReload = { id = 121594287549581 }, -- canted in, three cartridges thumbed into the gate, spin-cock, back on the aim (upper body)
	leverRush = { id = 96020322605832 }, -- four quick shots, spin-cocks between (upper body; shots 0.1, 0.4, 0.7, 1.0 s)
	steadyAim = { id = 113234444009297 }, -- down on one knee, breathing (whole body, loops)
	steadyShot = { id = 88030145763718 }, -- the kneeling shot with a freeze-frame kick (whole body)
	-- Shotgun (double barrel).
	shotgunAimStand = { id = 98371104902381 }, -- low and heavy: hips sunk, bladed, leaning into the gun, stock low in the shoulder (loops)
	shotgunShotStand = { id = 81900441479128 }, -- the kick throws the shoulders back and the muzzle 38 degrees up, held, back on the aim (shot at 0.02 s)
	shotgunAim = { id = 73655022218254 }, -- on the move (upper body, loops)
	shotgunShot = { id = 97338784341506 }, -- the shot from shotgunAim (upper body)
	shotgunIdle = { id = 114070061510772 }, -- cocky shoulder rest, left thumb in the belt, a lift and bounce now and then (loops)
	shotgunDraw = { id = 120259852134962 }, -- over the shoulder, round overhead, chopped level and stopped dead, left hand slapped on (upper body)
	shotgunHolster = { id = 90395663594308 }, -- back over the shoulder (upper body)
	shotgunReload = { id = 92208642351653 }, -- snapped open, empties fly, two shells in, flicked shut one-handed (upper body)
	bothBarrels = { id = 94752990549768 }, -- sink and brace, both barrels, thrown back over the rear foot, freeze frame (whole body; shot at 0.16 s)
	pointBlank = { id = 125855458073672 }, -- sawed-off: coil, lunge in, shot at arm's length (whole body; shot at 0.3 s)
	shockwave = { id = 122092303975290 }, -- gun raised high, slammed muzzle-down into the ground in a deep crouch, the blast throws the body up (whole body; shot at 0.42 s)
	-- The long guns' carry (2026-12-02, longguns.py `carry`): low ready over
	-- the walk, both hands on, muzzle down and forward (upper body, loops).
	-- Uploaded 2026-12-02. With no id here Animate would lay the gun's moving
	-- aim on lightly instead (Config.LongGun.carryFallback).
	rifleCarry = { id = 120284228302173 }, -- low-ready carry over the walk, muzzle down-forward, both hands on (upper body, loops)
	shotgunCarry = { id = 78926850087148 }, -- low-ready carry over the walk, muzzle down-forward, both hands on (upper body, loops)
	-- Knife (forward grip, arm locked at contact; redone 2026-12-02 at the
	-- user's ask). The first reverse-grip set was 109971513834646 (idle),
	-- 83955646581962 (draw), 112070633784570, 113487732706098 (slashes) and
	-- 104333536305636 (Stab3).
	knifeIdle = { id = 121731800670452 }, -- low wide stance, left foot forward, knife arm out in front, point low (loops)
	knifeDraw = { id = 121536449936740 }, -- ripped from the right hip sheath in one rising full-stretch arc, then the guard (upper body)
	knifeSlash1 = { id = 90234611597660 }, -- combo 1: coil right, straight arm swept flat across to the far left with a lunge (hit 0.13 s, chains from 0.24)
	knifeSlash2 = { id = 128778443285772 }, -- combo 2: rising backhand ripped out to the far right, right foot wide (hit 0.13 s, chains from 0.24)
	knifeSlash3 = { id = 102931945413319 }, -- finisher: crouch, jump with a full spin (arm out, hit 0.27 s), then driven into the ground on landing (hit 0.50 s)
	knifeAirStab = { id = 117138817167821 }, -- in the air: both hands overhead, plunged straight down below the feet (hit 0.17 s; hold the last pose until landing)
	-- Fists.
	fistGuard = { id = 139437294164244 }, -- boxer's guard, left side forward, bouncing (loops)
	jab = { id = 77879809476949 }, -- left jab (hit 0.08 s)
	cross = { id = 73933574465212 }, -- right cross (hit 0.12 s)
	uppercut = { id = 85376237273177 }, -- dip and uppercut (hit 0.20 s)
	-- Thrown.
	dynamiteThrow = { id = 115117663095843 }, -- from the belt, lit at the chest, stepping overhand throw (release 0.70 s)
	knifeThrow = { id = 133655858694240 }, -- snatched from the chest, whipped out side-arm (upper body; release 0.20 s)
	-- (Saber clips are built but not uploaded: user, 2026-12-01, "skip the saber animations for now".)
	-- Tools (2026-12-01, second pass: bigger, whole-body moves; user asked for
	-- "more animations and bigger movements"). The clip's `lua` note in
	-- tools_clips.py gives game timings (crackAt, dipAt and so on).
	lassoSpin = { id = 125904526851773 }, -- loop spun flat overhead, shoulders swinging round with it (upper body, loops)
	lassoThrow = { id = 107513680211301 }, -- swung back, a long stride and a lunge through the throw (whole body: play standing; release 0.42 s)
	lassoPull = { id = 139937128478952 }, -- heels dug in, two hard yanks a loop, hand over hand (loops)
	lassoTieDown = { id = 101161435696310 }, -- on one knee at a roped calf: rope wrapped twice, cinched (1.20 s), arms flung up
	panSwirl = { id = 135855175609667 }, -- kneeling at the water, wide whole-torso swirls (loops)
	panShake = { id = 125706930672324 }, -- pan shaken hard side to side (loops)
	panScoop = { id = 123275206466619 }, -- leaned out, the pan plunged in (0.42 s), dragged and lifted out (0.86 s)
	panFind = { id = 105879195095507 }, -- pan handed to the left hand, a nugget pinched out (0.66 s), down on one knee, held up high (1.40 s)
	pickSwing = { id = 92967468013944 }, -- loaded over the right shoulder, cut down on a diagonal into the rock (hit 0.60 s, held, loops)
	pickSwingSide = { id = 128952794343256 }, -- coiled, whipped round flat at hip height into the rock face (hit 0.32 s, loops)
	pickPowerSwing = { id = 125135250256724 }, -- two deep over-the-shoulder diagonal hits (1.00 s, 1.60 s), each held, ends shouldered
	pickPry = { id = 114106937037764 }, -- head wedged in a rock, handle hauled down until the chunk gives (0.54 s, loops)
	pickReady = { id = 72394844044430 }, -- idle leaning on the pick, head on the ground (loops)
	shovelDig = { id = 89187546834495 }, -- boot stomped on the blade (0.44 s), scoop (1.08 s), dirt thrown over the right shoulder (1.42 s, loops)
	shovelToss = { id = 73519438184845 }, -- drawn down low, thrown on a diagonal over the right shoulder (0.78 s), held, blade set again
	shovelFind = { id = 105185667453040 }, -- a clank (0.34 s), shovel tossed aside, down on one knee, relic grabbed (1.62 s), held up high (2.36 s)
	lanternRaise = { id = 100292465386394 }, -- lantern out at arm's length, swept slowly across the dark (upper body, loops)
	lanternSignal = { id = 138202297720830 }, -- lantern swung overhead in big arcs to signal (upper body, loops)
	spyglass = { id = 83576037496476 }, -- glass at the eye, sweeping the horizon (upper body, loops)
	spyglassSpot = { id = 71541191294347 }, -- snap stop, lean in, glass down and a hard point about 35 degrees left (upper body)
	lockpick = { id = 74855113423815 }, -- crouched at a strongbox, tension wrench and pick raking (loops)
	lockpickSuccess = { id = 100555229509451 }, -- the last turn, POP (0.26 s), jolted back, pick flipped up by the face
	bearTrapSet = { id = 124365084908367 }, -- on one knee, jaws wrenched open (0.80 s), slammed down set (1.26 s)
	drinkTonic = { id = 71943262582666 }, -- bottle off the belt, cork off (0.36 s), long chug (heal about 0.78 s), bottle tossed (1.38 s) (upper body; Roblox's text filter blanked its display name)
	campKitPitch = { id = 92396272201953 }, -- bedroll off the back and rolled out, match struck, fire lit (1.86 s)

	-- Saved for later use (named by the user, 2026-11-29).
	gunslingerWalk = { id = 111147979557403, speed = 5.5 }, -- a hand on each holster, planted boots
	animeRun = { id = 95764565386707, speed = 13.8 }, -- arms trailing behind

	-- Earlier clips, kept.
	cowboyWalk = { id = 131373743113430, speed = 5.5 }, -- hands hovering in front, planted boots
	pistolAim = { id = 100535519732121 }, -- one-handed aim
	pistolFire = { id = 98066912820343 }, -- one-handed shot
}

-- Which library clips the game plays. A slot left out (or nil) falls back
-- to the default noted in Config.Clips. PISTOLS (top of this file) picks the
-- one-pistol or two-pistol aim, shot, draw and holster. The first
-- single-pistol look was walk "gunslingerWalk" or "cowboyWalk", run
-- "animeRun", aim "pistolAim", fire "pistolFire", no idle/jump/fall/land/spin.
Config.Set = {
	idle = "animeIdle",
	walk = "animeWalk",
	run = "powerRun",
	-- The arms-swept-back sprint, played instead of the run by characters
	-- whose speed level is high enough (Config.SpeedLevel).
	runFast = "animeSprint",
	-- Played instead of the idle while the pistol is out. Left out with two
	-- pistols: it is built around one gun hand.
	-- (The first pistol idle, "pistolIdle": pistol low in front, left hand on
	-- the holstered pistol.)
	idleArmed = if PISTOLS == 1 then "gunslingerIdle" else nil,
	-- runArmed: a run of its own while the pistol is out. None for now (user,
	-- 2026-11-30), so armed characters use the run; "gunslingerRun" (pistol
	-- up in front) and "pistolSprint" (gun arm swept back) are in the library.
	runArmed = nil :: string?,
	-- The walk while facing the crosshair, one for each way the character
	-- can be going (Animate, STRIDES). Must be built for the walk's ground speed.
	strafeForward = "strafeForward",
	strafeLeft = "strafeLeft",
	strafeRight = "strafeRight",
	strafeForwardLeft = "strafeForwardLeft",
	strafeForwardRight = "strafeForwardRight",
	jump = "animeJump",
	fall = "animeFall",
	land = "animeLand",
	-- One pistol: the duelist aim, side on to the target. It comes in pairs,
	-- one built for hips that face ahead (on the move, where the walk owns
	-- the hips) and one for the turned hips of the standing stance; Animate
	-- cross-fades the pair by how much the legs are striding. (The first
	-- one-pistol aim and shot, facing square on: "oneGunAim", "oneGunShot".)
	aim = if PISTOLS == 2 then "twoGunAim" else "duelAim",
	aimStand = if PISTOLS == 2 then nil else "duelAimStand",
	fire = if PISTOLS == 2 then "doubleShot" else "duelShot",
	fireStand = if PISTOLS == 2 then nil else "duelShotStand",
	spin = "gunSpin",
	draw = if PISTOLS == 2 then "drawGuns" else "drawPistol",
	holster = if PISTOLS == 2 then "holsterGuns" else "holsterPistol",
	reload = if PISTOLS == 1 then "reloadPistol" else nil, -- no two-pistol reload yet: the input does nothing then
	burst = if PISTOLS == 1 then "burstFire" else nil, -- fanning needs the free left hand: the input does nothing with two pistols
	crouchIdle = "crouchIdle",
	crouchWalk = "crouchWalk",
	slide = "slide",
	-- Slides with the pistol out (one pistol only). Gun down, the character
	-- faces the way it slides: the bare-handed slide with the gun arm folded
	-- up. Gun up, it keeps facing the crosshair, so the slide may be carrying
	-- it ahead (the bare-handed slide, whose gun arm points ahead), to either
	-- side or backward, each with its own pose. ("slideAim" in the library,
	-- a kneeling slide ahead, is out of use: switching to it mid-slide
	-- jumped the whole body.)
	slidePistol = if PISTOLS == 1 then "slidePistol" else nil,
	slideAimLeft = if PISTOLS == 1 then "slideAimLeft" else nil,
	slideAimRight = if PISTOLS == 1 then "slideAimRight" else nil,
	slideAimBack = if PISTOLS == 1 then "slideAimBack" else nil,
	-- Brands (Tables.Brands names these slots). Both pistols, whatever PISTOLS is.
	dustDevilRise = "dustDevilRise",
	dustDevilSpin = "dustDevilSpin",
	deadeyeShot = "deadeyeShot",
	hailstormShot = "hailstormShot",
	ghostTrainShot = "ghostTrainShot",
	roundupThrow = "roundupThrow",
	deadMansHand = "deadMansHand",
	sheriffStarThrow = "sheriffStarThrow",
	flashDraw = "flashDraw",
	gunKata = "gunKata",
	ironDeputy = "ironDeputy",
	powderKeg = "powderKeg",
	curtainCall = "curtainCall",
	collateralDamage = "collateralDamage",
	highNoon = "highNoon",
	inkBrand = "inkBrand",
	ricochet = "ricochet",
	lightsOut = "lightsOut",
	buzzardCircle = "buzzardCircle",
	hotIron = "hotIron",
	blackGold = "blackGold",
	telegraphLine = "telegraphLine",
}

-- Ground speeds, studs a second. Characters walk; holding the Sprint input
-- runs. They are the speeds the set's walk and run clips are built for, so
-- the planted feet match the ground exactly. R15 legs are 1.93 studs long,
-- which caps an easy walk at about 6; the sprint is 18 (Roblox's default
-- speed is 16, and the map's travel times assumed 16 on foot).
Config.Speed = {
	walk = Config.Library[Config.Set.walk].speed,
	run = Config.Library[Config.Set.run].speed,
}

-- Speed level (user, 2026-11-30: "save the arms back anime run for when the
-- player is a high enough speed level"). Nothing raises a speed level yet:
-- whatever does (a stat, training, gear) sets the number attribute
-- "SpeedLevel" on the character, on the server. From `animeRun` up the
-- character sprints with the arms swept back (Config.Set.runFast); below it,
-- or with no attribute, it runs with pumping fists. 10 is a placeholder.
Config.SpeedLevel = {
	animeRun = 10,
}

-- Momentum: speed is gained and lost over a moment, not the instant a key
-- goes down or up (user, 2026-11-30: "kinda like CSGO"). Letting go uses the
-- friction rule of Source-engine shooters: each second the speed falls by
-- `friction` times itself, and never by less than if it were `stopSpeed`.
-- With these numbers a run stops in about 0.35 s and 2.5 studs, a walk in
-- about 0.17 s and half a stud. First-draft numbers to tune in playtests.
Config.Momentum = {
	accel = 45, -- studs a second gained each second while a direction is held (a walk in 0.13 s, a run in 0.4 s)
	ease = 24, -- lost each second while still moving but asking for less (run down to walk in 0.5 s)
	friction = 6,
	stopSpeed = 6,
	stopBelow = 0.5, -- a coast slower than this is over
	turnPace = 3, -- pushing back against the way you are moving drops the pace to this
	turnDot = -0.3, -- how far against: 0 is sideways, -1 is straight back
	maxCarry = Config.Speed.run, -- the most speed a dash, roll or slide hands on when it ends
}

-- Dash. Numbers are a first draft to tune in playtests.
Config.Dash = {
	cooldown = 3, -- seconds from one dash start to the next
	duration = 0.18, -- seconds the push lasts
	speed = 80, -- studs a second during the push (about 14 studs a dash)
	maxForce = 60000, -- horizontal push force; vertical is 0 so gravity still works
	animSeconds = 0.35, -- how long the dash clip owns the body
}

-- A hit that throws the character (Knock.luau; the snake boss's tail sweep).
-- The throw's speed comes with each hit; these set how it plays out.
Config.Knock = {
	duration = 0.55, -- seconds the push carries the character, easing out
	rise = 0.12, -- seconds of that it also lifts
	up = 30, -- studs a second upward while lifting (about a 4 stud hop)
}

-- Roll: a forward tumble. The push starts at `speed` and falls to zero over
-- `duration` (about 12 studs in all), or only to the walk or run speed if the
-- roll's direction is still held (about 15.5 studs from a run). Ground only;
-- no invincibility yet.
Config.Roll = {
	cooldown = 1.2, -- seconds from one roll start to the next
	duration = 0.6, -- seconds the push lasts
	speed = 30, -- studs a second at the start of the push
	animSeconds = 0.7, -- the Roll clip's length; it owns the body this long
	carryDot = 0.3, -- "still held": the move input is within about 70 degrees of the roll
	runOutAt = 0.45, -- rolling on into a run: the clip lets go here, as the feet come under, and fades into the run
}

-- Energy (Energy.luau, the HUD's ENERGY bar): running drains it, a roll or a
-- dash costs a chunk up front, and it refills a moment after the last spend.
-- Empty leaves the character winded (no running) until it is back to
-- `recover`. Numbers are a first draft to tune in playtests.
Config.Energy = {
	max = 100,
	runDrain = 12, -- a second while running: about 8 seconds from full
	dash = 25, -- a dash's cost; it can't start with less
	roll = 20, -- a roll's cost
	delay = 1, -- seconds after the last spend before it refills
	regain = 25, -- a second while refilling: 4 seconds from empty
	recover = 30, -- winded (no running) until it is back to this
}

-- Crouch and slide, both on the Crouch input (Left Ctrl). Pressed while
-- moving fast it is a slide; held any other time it is a crouch (not a toggle).
-- Looks only for now: the physics body keeps its standing height.
Config.Crouch = {
	speed = Config.Library[Config.Set.crouchWalk].speed, -- studs a second while crouched (the clip's speed)
	cameraDrop = 0.9, -- the camera comes down this far (studs)
}

-- The slide needs speed: the character must be travelling at `minSpeed` or
-- more (above a walk, so it takes a sprint, or the moment after one while
-- Momentum is still carrying it). It starts at `boost` times that speed, at
-- most `speed`, and falls to the same share of it that `endSpeed` is of
-- `speed` over `duration` (about 13.5 studs from a full run). Ground only.
-- The guns work during it.
Config.Slide = {
	cooldown = 1.5, -- seconds from one slide start to the next
	duration = 0.8,
	minSpeed = 9, -- studs a second (walking is 6, sprinting 18)
	boost = 1.35,
	speed = 24, -- the fastest a slide starts
	endSpeed = 10,
	cameraDrop = 1.6,
	dustCount = 12, -- dust at the feet as it starts
	fovPunch = 4,
	fovSeconds = 0.4,
}

-- Pistols, animation only for now (no hits, no ammo). The guns can't come up
-- while running (sprint held and moving) or during a roll. With two pistols
-- one press fires the double shot: the right pistol, then the left.
Config.Gun = if PISTOLS == 2
	then {
		shotInterval = 0.7, -- seconds between presses that fire
		fireSeconds = 0.6, -- the fire clip's length; must stay under shotInterval
		firstShotAt = 0.05, -- when the right pistol goes off, seconds into the clip
		secondShotAt = 0.24 :: number?, -- when the left pistol goes off (nil for one shot)
		holdAfterShot = 0.9, -- a shot from the hip keeps the guns up this long
	}
	else {
		shotInterval = 0.45,
		fireSeconds = 0.36, -- the DuelShot clips (OneGunShot is the same length)
		firstShotAt = 0.05,
		secondShotAt = nil :: number?,
		holdAfterShot = 0.9,
	}

-- Reloading (the Reload input, R). There is no ammo yet, so nothing makes a
-- character reload: it is a move the player can make, during which the gun
-- can't aim or fire. Works standing, walking, running and sliding; a roll
-- hides the clip but the reload still finishes on time.
Config.Reload = {
	seconds = 1.15, -- the reload clip's length (RELOAD_SECONDS in make_clips.py)
}

-- Burst Fire (the Burst input, Z): the pistol's Common focused ability
-- (user, 2026-12-01: "a classic gun slinger animation where we hold the gun
-- by our waist above the holster, and we use the other hand to do 3 pulls
-- of the back hammer"). One press fans three shots from the hip at the
-- crosshair. Like a shot, not while running, rolling or reloading, and the
-- gun can't aim, fire or reload until it ends. One pistol only.
Config.BurstFire = {
	seconds = 1.0, -- the clip's length (BURST_SECONDS in make_clips.py)
	shotsAt = { 0.17, 0.35, 0.53 }, -- each shot, seconds into the clip (BURST_SHOTS); WeaponService wants them 0.12 s apart or more
	cooldown = 5, -- seconds from one press to the next that counts (a placeholder: Commons were pitched at 4 to 6)
}

-- The long gun (key 2; Shared.Movement.LongGun). Each gun's own clips,
-- timings, spreads and zoom come from its row in Tables.Guns and the clips'
-- rows in Tables.TestKit; these are the numbers every long gun shares.
Config.LongGun = {
	holdAfterShot = 0.9, -- a shot from the hip keeps the gun up this long (the pistols' too)
	-- While the carry clip's id is still pending (Config.Library): the gun's
	-- moving aim at this weight over the walk instead, so the arms at least
	-- stay near the gun. 0 plays nothing.
	carryFallback = 0.35,
	-- Used only when a clip is missing from Tables.TestKit (warned once).
	fallback = { drawSeconds = 0.7, drawSwapAt = 0.1, holsterSeconds = 0.5, holsterSwapAt = 0.4, seconds = 0.6 },
}

-- Bare hands or pistols, like the hotbar in Roblox anime RPGs: everyone
-- spawns bare-handed with a pistol in each hip holster; the Equip input (key
-- 1) draws and pressing it again holsters. The times must match the draw and
-- holster clips (DRAW_* and HOLSTER_* in make_clips.py; DRAW_PISTOL_* and
-- HOLSTER_PISTOL_* for one pistol). gripPose is those clips' GRIP pose
-- (`make_clips.py --grip`, or `--grip1` for one pistol): the hand on the
-- holstered grip. GunProp puts each holstered pistol exactly where that pose
-- holds it, so the swap from holster to hand doesn't jump. The one-pistol
-- holsters sit high on the side of the hips, flat against the body: the grip
-- above the belt, the barrel ending at the upper thigh, nearly upright (10
-- degrees forward of straight down, so the whole pistol fits on the side of
-- the hip). The grip pose brings the hand up and in to the waist (elbow
-- back, forearm turned in) to take it.
Config.Equip = if PISTOLS == 2
	then {
		pistols = 2,
		drawSeconds = 0.42, -- the draw clip's length; the guns can't aim or fire until it ends
		drawSwapAt = 0.08, -- the pistols leave the holsters
		holsterSeconds = 0.4,
		holsterSwapAt = 0.3, -- the pistols are back in the holsters
		gripPose = {
			UpperTorso = { -4.000, 0.000, 0.000 },
			RightUpperArm = { 4.000, 0.000, 3.000 },
			RightLowerArm = { 6.000, 0.000, 0.000 },
			RightHand = { 0.833, -0.357, -2.979 },
			LeftUpperArm = { 4.000, 0.000, -3.000 },
			LeftLowerArm = { 6.000, 0.000, 0.000 },
			LeftHand = { 0.833, 0.357, 2.979 },
		},
	}
	else {
		pistols = 1,
		drawSeconds = 0.5,
		drawSwapAt = 0.09, -- the hand has closed on the grip
		holsterSeconds = 0.4,
		holsterSwapAt = 0.24, -- the pistol is seated
		gripPose = {
			UpperTorso = { -4.000, 0.000, 0.000 },
			RightUpperArm = { -60.046, 17.479, 6.000 },
			RightLowerArm = { 90.856, 0.000, 0.000 },
			RightHand = { -16.322, -10.522, 15.242 },
			LeftUpperArm = { -60.046, -17.479, -6.000 },
			LeftLowerArm = { 90.856, 0.000, 0.000 },
			LeftHand = { -16.322, 10.522, -15.242 },
		},
	}

-- Aiming, Fortnite style (user, 2026-11-30: "fortnite style when gun is
-- drawn"). With the pistols out the camera always sits over the right
-- shoulder, the mouse is locked to the centre and turns the camera, a
-- crosshair is always there, and the character faces where the camera looks
-- (Facing), so hip fire goes to the crosshair. Holding Aim is a light zoom:
-- a little closer, a narrower view, tighter shots. Sprinting and rolling
-- still face where the character moves. Bare hands: Roblox's free camera.
-- This replaced a V toggle between a hold-to-aim shoulder camera and an
-- anime free camera (no aim, the character faced where it moved).
Config.Aim = {
	shoulder = Vector3.new(2.2, 0.4, 0), -- camera offset while armed: right, up (studs)
	-- How close the camera comes while armed, as a share of wherever the
	-- player has scrolled it, never closer than Config.Camera.minZoom (user,
	-- 2026-11-30: a percentage of the current zoom instead of a fixed
	-- distance, which pulled in too far when equipping).
	drawnScale = 0.9, -- pistols out: 10% closer
	aimScale = 0.75, -- aiming: 25% closer, on top of the FOV zoom
	zoom = 10, -- degrees of field of view taken off while aiming
	blendSeconds = 0.12, -- how fast the camera moves in and out
	-- Shot spread, degrees from the crosshair's centre. Nothing fires real
	-- shots yet; the crosshair already draws these, so it closes up as you aim.
	hipSpread = 1.75,
	aimSpread = 0.5,
	wallGap = 0.4, -- how far the shoulder camera stays off a wall it would poke into
	-- While facing the camera the walk has a clip for each of eight directions
	-- (side steps, diagonals; the backward ones are forward clips in reverse).
	-- Animate changes direction only when another fits the move input better
	-- by this much (the fit runs from 1, dead on, to -1, opposite), so an
	-- input held between two directions can't flick between their clips.
	-- 0.08 moves each boundary about 6 degrees past halfway.
	strideMargin = 0.08,
}
Config.BaseFov = 70 -- Roblox's default field of view; dash and roll punches add to it

-- How far players can scroll the camera in and out, studs.
Config.Camera = {
	-- No first person (user, 2026-11-30): the character, the holsters and the
	-- guns are built to be seen, and Roblox hides your own body in first person.
	minZoom = 4, -- leaves a little scroll range under the max
	-- 12 (user, 2026-11-30): 6 felt "super zoomed in" once the limits really
	-- applied. Earlier tries (24, 12, 6) were set only from the client and
	-- never held, so play had sat at Roblox's starting 12.5. Default max is 128.
	maxZoom = 12,
}

-- The gun spin: now and then while walking with the guns down. The gap
-- between spins is picked from the simulation clock, so the server and the
-- predicting client agree on it.
Config.Flourish = {
	seconds = 0.86, -- the spin clip's length
	minGap = 5, -- shortest and longest wait between spins, seconds
	maxGap = 11,
}

-- One input action per move. "keyboard" is the keyboard or mouse binding.
-- Brand: the ultimate (Shared.Movement.Brand), on Q (user, 2026-11-30) and
-- gamepad L1; on phones its hotbar slot is the button.
-- Dash: F since the Brand took Q (it was Q and gamepad Y, the Character
-- Controller Library's slot 6); gamepad Y is unchanged.
-- Roll: E is also Roblox's default key for ProximityPrompts, so interact
-- prompts will need another key (or the roll will) once NPCs have them.
-- Aim: right mouse button also locks the mouse for Roblox's default camera
-- while held (AimController leaves that lock alone).
-- Sprint: held, not a toggle. Left Shift (user, 2026-11-30; was Left Ctrl); on a
-- gamepad, clicking the left stick. Shift is also Roblox's shift-lock key, so
-- the server turns shift lock off for every player (Player.DevEnableMouseLock).
Config.Input = {
	contextName = "PlayContext",
	actions = {
		Sprint = { keyboard = Enum.KeyCode.LeftShift, gamepad = Enum.KeyCode.ButtonL3 },
		Dash = { keyboard = Enum.KeyCode.F, gamepad = Enum.KeyCode.ButtonY },
		Brand = { keyboard = Enum.KeyCode.Q, gamepad = Enum.KeyCode.ButtonL1 },
		Roll = { keyboard = Enum.KeyCode.E, gamepad = Enum.KeyCode.ButtonB },
		Fire = { keyboard = Enum.KeyCode.MouseLeftButton, gamepad = Enum.KeyCode.ButtonR2 },
		Aim = { keyboard = Enum.KeyCode.MouseRightButton, gamepad = Enum.KeyCode.ButtonL2 },
		Equip = { keyboard = Enum.KeyCode.One, gamepad = Enum.KeyCode.DPadUp },
		-- The long gun (2026-12-02): hotbar slot 2. Clicking the right stick
		-- on a gamepad: the d-pad's other three are taken (left Burst, right
		-- the WeaponStand and rack prompts, down the horses' Ride prompt).
		EquipLong = { keyboard = Enum.KeyCode.Two, gamepad = Enum.KeyCode.ButtonR3 },
		Crouch = { keyboard = Enum.KeyCode.LeftControl, gamepad = Enum.KeyCode.ButtonX }, -- slide while running
		Reload = { keyboard = Enum.KeyCode.R, gamepad = Enum.KeyCode.ButtonR1 },
		-- The first weapon ability (2026-12-01). Z, as in Roblox anime games'
		-- Z/X/C ability keys; the other abilities can take X and C.
		Burst = { keyboard = Enum.KeyCode.Z, gamepad = Enum.KeyCode.DPadLeft }, -- d-pad right is the WeaponStand prompt
	},
}

-- walkClipSpeed and runClipSpeed are the speeds the walk and run clips were
-- built for (how fast the planted foot slides back, measured in Studio); they
-- come from the library. Each clip plays at ground speed / clip speed, so the
-- feet don't skate. (Roblox's default walk is 6.4 and run 12.8.)
Config.Locomotion = {
	walkClipSpeed = Config.Library[Config.Set.walk].speed,
	runClipSpeed = Config.Library[Config.Set.run].speed,
	idleBelow = 0.75, -- studs a second; slower than this counts as standing
	-- Between `idleBelow` and `strideAt` the walk fades in over the idle, so a
	-- character easing off or coasting to a stop settles into standing instead
	-- of switching to it. The walk and run never play slower than `minWarp`
	-- times their own speed (slow-motion legs look worse than a little skate).
	strideAt = 3,
	minWarp = 0.6,
	-- The least the walk weighs while a direction is held, so it keeps
	-- cycling in step through a change of direction (Animate).
	strideTrace = 0.004,
	climbClipSpeed = 5,
	swimClipSpeed = 10,
	jumpHold = 0.31, -- seconds the jump clip plays before the fall clip takes over
	landSeconds = 0.44, -- the land clip's length; it owns the body this long (when there is one)
}

-- Fade times, seconds.
Config.Fade = {
	locomotion = 0.2,
	air = 0.1,
	fall = 0.2,
	dash = 0.05,
	swim = 0.4,
	aim = 0.1, -- raising the gun
	crouch = 0.18, -- sinking into and rising out of a crouch
	slide = 0.08, -- dropping into the slide
	equip = 0.07, -- the hands reach the holstered grips in this time (under Config.Equip.drawSwapAt)
	-- The shot. 0.05 (three steps): a shot from the hip has to bring the arm
	-- up from hanging at the side, and at 0.02 that was 94 degrees in one
	-- step, which read as a glitch, not a snap. The pistol goes off at 0.05.
	fire = 0.05,
	holster = 0.14, -- the hand going back to the holster, from wherever the idle had it (up by the head, perhaps)
	slideTurn = 0.14, -- changing pose within a slide, as the camera turns the body
	brandRise = 0.08, -- snapping into the Brand's lift-off pose
	brandSpin = 0.1, -- the arms flung out as the spin starts
	-- Seconds to settle all the way into the standing duelist aim, or all the
	-- way out of it onto the moving one (Animate's "Stance" attribute).
	stance = 0.15,
}

-- How long a clip takes to fade out once it is no longer wanted, by slot.
-- Anything not listed takes `default`.
Config.FadeOut = {
	default = 0.15,
	roll = 0.22, -- long enough to rise out of the tuck into the run
	slide = 0.2,
	slidePistol = 0.2,
	slideAimLeft = 0.2,
	slideAimRight = 0.2,
	slideAimBack = 0.2,
	draw = 0.2, -- the levelled pistol lowers to the side
	holster = 0.2,
	reload = 0.2,
	burst = 0.2,
	dustDevilRise = 0.1,
	dustDevilSpin = 0.25, -- the drop back down
	deadeyeShot = 0.2, -- the last of standing up
	hailstormShot = 0.2, -- the last of standing up
	ghostTrainShot = 0.2,
	roundupThrow = 0.25,
	deadMansHand = 0.2,
	sheriffStarThrow = 0.25,
	-- Every long gun's draw, holster, reload and signature (by role; the
	-- slots are "<gun>/<role>", Config.LongGunSlots).
	longDraw = 0.2,
	longHolster = 0.2,
	longReload = 0.2,
	longSignature = 0.2,
}

-- The 2026-12-02 Legendaries' fades, set apart from the list above so
-- branches that add to it merge without a conflict.
do
	local fades = Config.FadeOut :: any
	fades.flashDraw = 0.2
	fades.gunKata = 0.2
	fades.ironDeputy = 0.25
	fades.powderKeg = 0.25
	fades.curtainCall = 0.25
	fades.collateralDamage = 0.2
	fades.highNoon = 0.25
	fades.inkBrand = 0.25
	fades.ricochet = 0.2
	fades.lightsOut = 0.2
	fades.buzzardCircle = 0.2
	fades.hotIron = 0.2
	fades.blackGold = 0.2
	fades.telegraphLine = 0.2
end

local function clip(id: number): string
	return "rbxassetid://" .. id
end

-- A slot filled from the library by Config.Set (nil when the set leaves it out).
local function fromSet(slot: string): string?
	local name = Config.Set[slot]
	return if name then clip(Config.Library[name].id) else nil
end

-- One id per slot. nil means "no clip yet" and uses the fallback in brackets.
Config.Clips = {
	idle = fromSet("idle") or clip(135298395360363), -- [WildWest Idle, hand hovering by the holster]
	-- Jump and fall are on Roblox's defaults (user, 2026-11-29). The first
	-- Western versions are uploaded and kept: walk 83054715161399 (and a
	-- second that slid, 133749222003498), run 113809246654927, jump
	-- 103976602033407, fall 79812819259075, land 89370147764178.
	-- Roblox's default walk is 913402848 and run 913376220.
	walk = fromSet("walk"),
	run = fromSet("run"),
	idleArmed = fromSet("idleArmed"), -- [idle]
	runArmed = fromSet("runArmed"), -- [run] must be built for the same ground speed as the run
	runFast = fromSet("runFast"), -- [run] the same
	strafeForward = fromSet("strafeForward"), -- [walk]
	strafeLeft = fromSet("strafeLeft"), -- [walk]
	strafeRight = fromSet("strafeRight"), -- [walk]
	strafeForwardLeft = fromSet("strafeForwardLeft"), -- [walk]
	strafeForwardRight = fromSet("strafeForwardRight"), -- [walk]
	jump = fromSet("jump") or clip(507765000), -- [Roblox default]
	fall = fromSet("fall") or clip(507767968), -- [Roblox default]
	land = fromSet("land"), -- [none] (Roblox's default jumping has no land clip)
	climb = clip(507765644), -- Roblox default
	swim = clip(913384386), -- Roblox default
	swimIdle = clip(913389285), -- Roblox default
	sit = clip(2506281703), -- Roblox default
	ride = clip(118632764139400), -- WildWest RideSit v2: in the saddle, IK-solved to the stirrups and reins (make_clips.py ride_sit; v1 110680416443577 hands too high and wide)
	dashForward = clip(87450247094011), -- WildWest DashForward
	dashBack = clip(80493459373323), -- WildWest DashBack
	dashLeft = clip(98917954007278), -- WildWest DashLeft
	dashRight = clip(89634549188865), -- WildWest DashRight
	roll = clip(100956335210794), -- WildWest Shoulder Roll (the straight roll was 115394746536076)
	aim = fromSet("aim"), -- upper body only, so it plays over the walk
	fire = fromSet("fire"),
	aimStand = fromSet("aimStand"), -- [none: the aim alone] whole body, for standing still
	fireStand = fromSet("fireStand"), -- [none: the fire alone]
	gunSpin = fromSet("spin"), -- [none]
	draw = fromSet("draw"), -- [none]
	holster = fromSet("holster"), -- [none]
	reload = fromSet("reload"), -- [none]
	burst = fromSet("burst"), -- [none]
	crouchIdle = fromSet("crouchIdle"),
	crouchWalk = fromSet("crouchWalk"),
	slide = fromSet("slide"),
	slidePistol = fromSet("slidePistol"), -- [slide]
	slideAimLeft = fromSet("slideAimLeft"), -- [slide]
	slideAimRight = fromSet("slideAimRight"), -- [slide]
	slideAimBack = fromSet("slideAimBack"), -- [slide]
	-- Brands (Tables.Brands names these slots in each Brand's `clips`).
	dustDevilRise = fromSet("dustDevilRise"), -- [none]
	dustDevilSpin = fromSet("dustDevilSpin"), -- [none]
	deadeyeShot = fromSet("deadeyeShot"), -- [none]
	hailstormShot = fromSet("hailstormShot"), -- [none]
	ghostTrainShot = fromSet("ghostTrainShot"), -- [none]
	roundupThrow = fromSet("roundupThrow"), -- [none]
	deadMansHand = fromSet("deadMansHand"), -- [none]
	sheriffStarThrow = fromSet("sheriffStarThrow"), -- [none]
	flashDraw = fromSet("flashDraw"), -- [none]
	gunKata = fromSet("gunKata"), -- [none]
	ironDeputy = fromSet("ironDeputy"), -- [none]
	powderKeg = fromSet("powderKeg"), -- [none]
	curtainCall = fromSet("curtainCall"), -- [none]
	collateralDamage = fromSet("collateralDamage"), -- [none]
	highNoon = fromSet("highNoon"), -- [none]
	inkBrand = fromSet("inkBrand"), -- [none]
	ricochet = fromSet("ricochet"), -- [none]
	lightsOut = fromSet("lightsOut"), -- [none]
	buzzardCircle = fromSet("buzzardCircle"), -- [none]
	hotIron = fromSet("hotIron"), -- [none]
	blackGold = fromSet("blackGold"), -- [none]
	telegraphLine = fromSet("telegraphLine"), -- [none]
}

-- The long guns' clips (2026-12-02). Each row of Tables.Guns with `clips`
-- gets one slot per role in Config.Clips, named "<gun>/<role>" (for example
-- "TrailbossRepeater/aim"), so Animate plays and stops them like any other.
-- Config.LongGunSlots[gun][role] is that slot name. A role whose library
-- clip has no id yet (the carries) gets no slot; Animate covers for it.
local Guns = require(script.Parent.Parent.Tables.Guns)
Config.LongGunSlots = {} :: { [string]: { [string]: string } }
do
	local library: any = Config.Library
	local clips: any = Config.Clips
	for key, gun in Guns do
		if gun.clips == nil then
			continue
		end
		local slots = {}
		for role, name in gun.clips :: { [string]: string } do
			local entry = library[name]
			if entry and entry.id then
				local slot = key .. "/" .. role
				clips[slot] = clip(entry.id)
				slots[role] = slot
			end
		end
		Config.LongGunSlots[key] = slots
	end
end

-- Dash, roll and land on Action; the gun on top, so a shot plays over a run;
-- the Brand over all of it.
Config.Priority = {
	idle = Enum.AnimationPriority.Idle,
	locomotion = Enum.AnimationPriority.Movement,
	action = Enum.AnimationPriority.Action,
	aim = Enum.AnimationPriority.Action2,
	fire = Enum.AnimationPriority.Action3,
	brand = Enum.AnimationPriority.Action4,
}

-- Client-side look of the dash (Anime look page: "a drawn dust burst at the
-- feet, speed lines and a quick FOV punch").
Config.DashLook = {
	fovPunch = 8, -- degrees added at the peak
	fovSeconds = 0.25,
	dustCount = 14,
}

-- Client-side look of the roll: dust as the hands hit the ground, a second
-- puff as the character comes up on one knee, and a softer, longer FOV punch.
Config.RollLook = {
	fovPunch = 5,
	fovSeconds = 0.5,
	dustCount = 10,
	recoverAt = 0.5, -- seconds into the roll for the second puff
	recoverDustCount = 16,
}

-- Client-side look of a Brand: a wide FOV punch for your own
-- (MovementController), and how fast its shots are drawn (BrandController).
-- The effects themselves (wind, dust, ring, light) are BrandController's
-- DustDevilArt, with their own numbers.
Config.BrandLook = {
	fovPunch = 12,
	fovSeconds = 0.7,
	tracerSpeed = 260, -- studs a second; the Brand's shots are drawn a little faster than a pistol's
	-- Your own camera pulls back for the Brand so the whole wind dome (22
	-- studs out) is in view (user, 2026-12-01: "during the animation, lets
	-- also make hte camera more zoomed oput"). AimController.
	cameraDistance = 32, -- studs from the character, at least (further if you were already further)
	cameraSeconds = 0.45, -- to ease out, and back in after
}

-- Client-side look of a shot: a small, quick camera kick (your own shots only).
Config.GunLook = {
	fovPunch = 1.5,
	fovSeconds = 0.12,
}

return Config
