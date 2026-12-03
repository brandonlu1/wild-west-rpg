--!strict
--[[
	Brands: the starsteel powers, once per Brand ("Shared tables" in the
	architecture). The design calls them the rolled power at the heart of the
	game (Common and Rare: passives; Epic: an active power with its own button;
	Legendary: a signature power with its own look and sound).

	Brands are the player's ultimate (user, 2026-11-30: "like ultimate smash
	abilities in super smash bros"). The active ones sit on the Brand input
	(Q). How hard one hits grows with the player's power: Brands.scaled().

	Power is the number attribute "Power" on the Player, set on the server
	(1 when missing). Nothing raises it yet; whatever does later (level, Brand
	mastery, gear) only has to set that attribute. In Studio, to try it:
	  game.Players.<name>:SetAttribute("Power", 10)

	Which Brand a character carries is the string attribute "Brand" on the
	character, also set on the server (BrandService gives everyone Dust Devil
	until Brand rolls exist). In Studio, to try another: give Workspace the
	string attribute "DevBrand" (for example "Deadeye"); BrandService hands it
	to every player's character at once and on every respawn.

	An active Brand's timings are read inside the movement simulation
	(Shared.Movement.Brand) on the server and the predicting client, so both
	agree on when it rises, spins and lands. Its damage is worked out only on
	the server (BrandService).
]]

export type Brand = {
	key: string,
	name: string,
	rarity: "Common" | "Rare" | "Epic" | "Legendary",
	text: string,
	-- What kind of active power: "spin" (Dust Devil: rise, spin and spray
	-- shots all round), "beam" (Deadeye: kneel, charge, one beam ahead) or
	-- "barrage" (Hailstorm: a gatling sprays rounds up in a spiral, and they
	-- rain down round the shooter). The 2026-12-01 Legendaries add "train"
	-- (Ghost Train: a ghost locomotive runs down a line ahead), "lasso"
	-- (Roundup: a giant loop pulls everyone in, ties them and slams them),
	-- "cards" (Dead Man's Hand: cards mark up to five targets, then a shot
	-- each) and "star" (Sheriff's Star: a giant badge thrown out like a
	-- boomerang, grinding where it stops, then home). The 2026-12-02 set
	-- adds "dash" (Flash Draw: a blink past everyone in a line, who are all
	-- hit a beat later), "kata" (Gun Kata: a vanish, a point-blank shot into
	-- up to six foes from impossible angles, then all of them again on the
	-- holster click), "turret" (Iron Deputy: a twin-revolver
	-- tripod that shoots on its own) and "keg" (Powder Keg: kicked rolling,
	-- then shot). Then "snipe" (Curtain Call: four kneeling rifle shots
	-- across the map, the last a crit) and "slug" (Collateral Damage: one
	-- explosive shotgun slug, the kick throwing the shooter back). Then
	-- "duel" (High Noon), "ink" (Ink Brand), "ricochet" and "lightsout".
	-- Then the ranged Wild West set: "buzzards" (Buzzard Circle), "iron"
	-- (Hot Iron), "gusher" (Black Gold) and "telegraph" (Telegraph Line).
	kind: "spin" | "beam" | "barrage" | "train" | "lasso" | "cards" | "star" | "dash" | "kata" | "turret" | "keg" | "snipe" | "slug" | "duel" | "ink" | "ricochet" | "lightsout" | "buzzards" | "iron" | "gusher" | "telegraph",
	cooldown: number, -- seconds from the end of one use to the next
	-- The active power, in two halves: before the shooting starts
	-- (riseSeconds: Dust Devil's rise, Deadeye's kneel, draw and charge) and
	-- from it on (fireSeconds: Dust Devil's spin, Deadeye's beam and recovery).
	riseSeconds: number,
	fireSeconds: number,
	hover: number, -- studs above where it started
	drift: number, -- studs a second the player can steer while floating (0: held in place)
	turnsPerSecond: number, -- how fast the body spins while firing
	shotEvery: number, -- seconds between shots, the pistols taking turns (right first)
	-- Each shot hits everyone in `radius` studs with a clear line to them.
	-- Measured across the ground from under the character; clients draw the
	-- border at the same distance.
	radius: number,
	damage: number, -- per shot, to each target, at power 1
	finisher: string, -- the hit weight of the last shot (FeelTuning.weights); the rest are "Gunshot"
	hitsPlayers: boolean, -- other players get hit too (no PvP zone rules exist yet)
	-- Growth with power, per point above 1.
	damagePerPower: number, -- share of `damage` added
	radiusPerPower: number, -- share of `radius` added
	maxPower: number, -- power above this counts as this
	-- Movement Config.Clips slots. A spin Brand has `rise` and `spin` (held
	-- poses, one per half); a beam Brand has `whole`, one clip for the whole
	-- power, started with it.
	clips: { [string]: string },
	-- Beam Brands only. The phases inside the two halves, in seconds:
	-- drawSeconds + chargeSeconds = riseSeconds, beamSeconds +
	-- recoverSeconds = fireSeconds. `radius` is the beam's reach (it stops
	-- at the first solid thing) and `width` its thickness for hits.
	drawSeconds: number?,
	chargeSeconds: number?,
	beamSeconds: number?,
	recoverSeconds: number?,
	width: number?,
	sniperIn: number?, -- seconds in that the rifle appears in the hand
	sniperOut: number?, -- and is put away
	cameraDistance: number?, -- your camera pulls back to this (default Config.BrandLook.cameraDistance)
	-- Barrage Brands only (Hailstorm). Phases: draw (drawSeconds), charge
	-- (chargeSeconds: the barrels spin up), fire (spraySeconds: a round goes
	-- up every shotEvery while the body turns at turnsPerSecond) and recover
	-- (recoverSeconds). Each round lands rainDelay seconds after it went up,
	-- somewhere between innerRadius and radius studs out from where the
	-- shooter stood, the way the gun pointed as it fired it (so the rain
	-- follows the spiral). It hits everyone within `splash` studs of where it
	-- lands (not the shooter) for `damage`, up to `cap` in all to any one
	-- target in one use. Brand.round works out each round for the server and
	-- every client alike.
	spraySeconds: number?,
	rainDelay: number?,
	innerRadius: number?,
	splash: number?,
	cap: number?,
	elevation: number?, -- degrees the gatling points above level while it sprays
	gatlingIn: number?, -- seconds in that the gatling appears in the hands
	gatlingOut: number?, -- and is put away
	-- The 2026-12-01 Legendaries all use the four phases draw, charge, fire
	-- ("act": actSeconds) and recover, like the beam. Their own numbers:
	actSeconds: number?, -- the "fire" phase: the train's run, the loop's flight, the card shots, the throw
	pistolIn: number?, -- train, cards: seconds in that the right pistol is drawn
	pistolOut: number?, -- and holstered again
	-- Ghost Train. The locomotive's nose starts trainBehind studs behind
	-- where the shooter stood and runs trainSpeed studs a second along the
	-- aim through the fire phase, out to `radius`. It is a ghost: walls don't
	-- stop it. Everyone whose body is within width/2 of its line when the
	-- nose passes is hit once and thrown (launch: studs a second ahead, up).
	trainBehind: number?,
	trainSpeed: number?,
	trainLength: number?,
	launch: Vector2?,
	-- Roundup. The loop lands throwDistance studs ahead at the end of the
	-- fire phase with `radius` studs across its middle. Everyone inside is
	-- pulled to the middle (cinchSeconds, cinchDamage), held tied
	-- (holdSeconds), then hauled up slamLift studs and slammed down
	-- (slamSeconds) for `damage` with the finisher weight. cinch + hold +
	-- slam = recoverSeconds.
	throwDistance: number?,
	cinchSeconds: number?,
	holdSeconds: number?,
	slamSeconds: number?,
	slamLift: number?,
	cinchDamage: number?,
	-- Dead Man's Hand. At the start of the charge up to `cards` targets
	-- within `radius` (the domain) are picked, nearest first, and a card
	-- flies to each (cardFlight seconds) and hangs over it. In the fire phase
	-- the pistol fires one shot per card, firstShot seconds in and then every
	-- shotGap: the card bursts, `damage` to its target and splashDamage to
	-- anyone else within `splash`. With fewer targets than cards, they take
	-- more than one; with none, the cards burst on the ground ahead.
	cards: number?,
	cardThrow: number?, -- seconds into the charge the cards leave the hand
	cardFlight: number?,
	firstShot: number?,
	shotGap: number?,
	splashDamage: number?,
	-- Sheriff's Star. Thrown at the end of the charge (plus throwAt): it flies
	-- out throwDistance studs over outSeconds, grinds there for
	-- grindSeconds (pulling anyone within pullRadius in at pullSpeed), then
	-- flies back to the thrower over backSeconds. The thrower can move once
	-- the throw's recovery ends. Every `tick` seconds everyone within
	-- `radius` of it takes `damage`, up to `cap` in all per target.
	throwAt: number?,
	outSeconds: number?,
	grindSeconds: number?,
	backSeconds: number?,
	tick: number?,
	pullRadius: number?,
	pullSpeed: number?,
	-- Flash Draw. Through the fire phase's first actSeconds the body dashes
	-- dashDistance studs along the aim (walls stop it). Everyone within
	-- width/2 of the line it really ran is marked as it stops and is hit
	-- cutAt seconds after that, all at once (the finisher weight).
	dashDistance: number?,
	cutAt: number?,
	-- Gun Kata. As the charge ends the body vanishes (it stays where it is,
	-- unseen) and up to `jumps` targets within `radius` are picked, nearest
	-- first (round again if there are fewer). Jump n starts jumpGap seconds
	-- after the one before; kataShot seconds into it both pistols fire
	-- point-blank into that jump's target (`damage`). After the last jump the
	-- body is back; clickAt seconds later the pistols click into their
	-- holsters and everyone the kata shot takes clickDamage (the finisher).
	jumps: number?,
	jumpGap: number?,
	kataShot: number?,
	clickAt: number?,
	clickDamage: number?,
	-- Iron Deputy. Slammed down placeAhead studs ahead at the end of the
	-- charge; it unfolds (unfoldSeconds), then for turretSeconds fires one
	-- shot every shotEvery at the nearest target within `radius` it can see
	-- (`damage` each), then folds up and is gone (foldSeconds). The thrower
	-- can move once the throw's recovery ends.
	placeAhead: number?,
	unfoldSeconds: number?,
	turretSeconds: number?,
	foldSeconds: number?,
	-- Powder Keg. Kicked at the end of the charge, the keg rolls rollDistance
	-- studs along the aim over rollSeconds (slowing); shotDelay seconds into
	-- the fire phase the pistol shoots it and it blows: everyone within
	-- `radius` takes `damage` at the middle down to damage * edgeShare at the
	-- edge, and NPCs are thrown out (launch: studs a second out, up).
	rollDistance: number?,
	rollSeconds: number?,
	shotDelay: number?,
	edgeShare: number?,
	-- Curtain Call. Down on one knee with the long rifle (sniperIn to
	-- sniperOut); shot n goes off shotTimes[n] seconds into the fire phase.
	-- Each finds the target nearest the aim line within `cone` degrees across
	-- and `radius` studs that it can see, and hits it for `damage`; the last
	-- shot does critMultiplier times that (the finisher) and throws NPCs back.
	shotTimes: { number }?,
	cone: number?,
	critMultiplier: number?,
	-- Collateral Damage. One explosive slug as the fire phase starts: the
	-- kick throws the body kickDistance studs back over kickSeconds (easing
	-- out). The slug flies slugSpeed studs a second along the aim, `width`
	-- across, and stops at the first target (`damage`), the first wall, or
	-- slugRange; there it bursts into a cone `radius` long and `cone` degrees
	-- across, on along the aim: everyone in it takes coneDamage and NPCs are
	-- thrown (launch: studs a second out, up). The shotgun is in the hands
	-- from shotgunIn to shotgunOut.
	kickDistance: number?,
	kickSeconds: number?,
	slugSpeed: number?,
	slugRange: number?,
	coneDamage: number?,
	shotgunIn: number?,
	shotgunOut: number?,
	-- High Noon. The bell tolls tolls[n] seconds into the fire phase and the
	-- draw (the shot) comes drawAt seconds in; the foe nearest the aim line
	-- within `cone` degrees and `radius` studs is called out at the start of
	-- the fire phase (NPCs held where they stand until the shot).
	tolls: { number }?,
	drawAt: number?,
	-- Ink Brand. `strokes` shots into the dirt, the first strokeAt seconds
	-- into the fire phase and strokeGap apart, paint a circle `radius` studs
	-- across, inkAhead studs ahead of where the shooter stood. At sealAt it
	-- closes: NPCs inside are held; at eruptAt the ink erupts and everyone
	-- inside takes `damage`.
	strokes: number?,
	strokeAt: number?,
	strokeGap: number?,
	sealAt: number?,
	eruptAt: number?,
	inkAhead: number?,
	-- Ricochet. One bolt at the start of the fire phase to the foe nearest
	-- the aim line (within `cone` degrees and `radius` studs), then on to the
	-- nearest new foe within bounceRange, up to `bounces` foes. It flies
	-- boltSpeed studs a second, faster by a fifth each bounce; hit n does
	-- damage * (1 + bounceGrowth * (n - 1)).
	bounces: number?,
	bounceRange: number?,
	boltSpeed: number?,
	bounceGrowth: number?,
	-- Lights Out. The dash is dashDistance studs over the act; at its end
	-- the foe right in front takes `damage` and (an NPC) is launched
	-- launchSpeed studs a second along the aim; everyone within width/2 of
	-- its line for `radius` studs takes `collateral` as it passes.
	launchSpeed: number?,
	collateral: number?,
	-- The ranged Wild West set (2026-12-02). Each lands where the shooter's
	-- camera ray met the ground as it began (BrandTarget, Movement.Brand
	-- .target): at most aimRange and at least aimMin studs across the ground
	-- from where they stood. What it calls up outlives the pose: the use
	-- lasts riseSeconds + lingerSeconds (Brands.lasts, the cooldown counts
	-- from there) though the body is free after riseSeconds + fireSeconds.
	aimRange: number?,
	aimMin: number?,
	lingerSeconds: number?,
	-- Buzzard Circle. `buzzards` birds gather over the target for
	-- gatherSeconds and wheel there for circleSeconds, circleRadius studs out
	-- and circleHeight up; then one dives every diveGap seconds, landing
	-- diveSeconds later on a foe within `radius` of the target for `damage`.
	buzzards: number?,
	gatherSeconds: number?,
	circleSeconds: number?,
	circleRadius: number?,
	circleHeight: number?,
	diveGap: number?,
	diveSeconds: number?,
	-- Hot Iron. The iron slams dropAt seconds into the fire phase: `damage`
	-- to everyone within `radius`. The brand it leaves then burns everyone
	-- within burnRadius for burnDamage every burnEvery seconds, burnTicks
	-- times. (Black Gold's burning rain uses the same three.)
	dropAt: number?,
	burnRadius: number?,
	burnDamage: number?,
	burnEvery: number?,
	burnTicks: number?,
	-- Black Gold. The gusher erupts gushAt seconds into the fire phase and
	-- rains oil `radius` studs round, holding the NPCs in it; the second
	-- shot ignites it igniteAt seconds in: `damage` to everyone in the oil,
	-- then the burning rain.
	gushAt: number?,
	igniteAt: number?,
	-- Telegraph Line. Two poles, shot in poleGap apart, `radius` studs either
	-- side of the target across the aim and poleHeight tall. From pulsesAt
	-- seconds into the fire phase the wire taps out `message` in Morse,
	-- morseUnit seconds a dot; each pulse runs the wire in pulseSeconds and
	-- hits everyone within width/2 of it as it passes, `damage` for a dot
	-- and dashMultiplier times that for a dash. Then STOP: the wire snaps,
	-- damage * snapMultiplier to everyone along it.
	poleGap: number?,
	poleHeight: number?,
	message: string?,
	pulsesAt: number?,
	morseUnit: number?,
	pulseSeconds: number?,
	dashMultiplier: number?,
	snapMultiplier: number?,
}

local Brands: { [string]: Brand } = {
	-- Legendary. The first Brand built (user, 2026-11-30: the player floats up
	-- and spins in a circle firing both pistols, and everyone in the radius is
	-- hit). Named from the design's list of Brands.
	DustDevil = {
		key = "DustDevil",
		name = "Dust Devil",
		rarity = "Legendary",
		text = "Rise into the air and spin like a whirlwind, both pistols blazing at everyone around you.",
		kind = "spin",
		cooldown = 2, -- dev value (user, 2026-11-30); a real ultimate wants far longer
		riseSeconds = 0.3,
		fireSeconds = 2.2,
		hover = 4.5,
		drift = 4,
		turnsPerSecond = 1.5,
		shotEvery = 0.1, -- 22 shots, 11 from each pistol
		radius = 22,
		damage = 6, -- 132 over the whole spin at power 1: a Gunslinger (120) caught for all of it drops
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1, -- power 10: x1.9
		radiusPerPower = 0.02, -- power 10: x1.18
		maxPower = 100,
		clips = { rise = "dustDevilRise", spin = "dustDevilSpin" },
	},
	-- Legendary. User, 2026-12-01: "a sniper special move where the player
	-- crouches down, pulls out their sniper, and fires a big anime style
	-- energy beam in front of them, dealing massive damage to those hit".
	-- Named from the design's list of Brands. The timings must match the
	-- DeadeyeShot clip (make_clips.py DEADEYE_*).
	Deadeye = {
		key = "Deadeye",
		name = "Deadeye",
		rarity = "Legendary",
		text = "Drop to one knee, shoulder your rifle and fire a beam that tears through everyone in front of you.",
		kind = "beam",
		cooldown = 2, -- dev value, like Dust Devil's
		-- One big wind-up, then the flash and a beam that fades (user,
		-- 2026-12-01). The charge was 0.5 s at first: too short to read as big.
		riseSeconds = 1.35, -- kneel and draw 0.5, charge 0.85
		fireSeconds = 1.2, -- beam 0.7, recover 0.5
		drawSeconds = 0.5,
		chargeSeconds = 0.85,
		beamSeconds = 0.7,
		recoverSeconds = 0.5,
		sniperIn = 0.2,
		sniperOut = 2.35,
		hover = 0, -- stays on the ground
		drift = 0, -- planted
		turnsPerSecond = 0,
		shotEvery = 1.2, -- one shot: the beam (Brands.shots)
		radius = 180, -- the beam's reach, studs (90 at first; user, 2026-12-02: "make it twice as long", a sniper shot)
		width = 6, -- a target whose body is within 3 studs of the beam's line is hit
		damage = 100, -- once to each target the beam touches: a Gunslinger (120) is left on 20
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1, -- power 10: x1.9
		radiusPerPower = 0.01,
		maxPower = 100,
		clips = { whole = "deadeyeShot" },
		cameraDistance = 16, -- back over the shoulder, looking down the beam
	},
	-- Legendary. User, 2026-12-01: "like a gattling gun. so basically we would
	-- shoot the gattling gun in a spiral into the air, and the bullets would
	-- fall down and do AOE damage to everyone in a radius". Not one of the
	-- design's named Brands. The timings must match the HailstormShot clip
	-- (make_clips.py HAILSTORM_*).
	Hailstorm = {
		key = "Hailstorm",
		name = "Hailstorm",
		rarity = "Legendary",
		text = "Plant your feet and hose a gatling at the sky; the rounds come down as a storm on everyone around you.",
		kind = "barrage",
		cooldown = 2, -- dev value, like the others
		riseSeconds = 0.7, -- draw 0.4, spin-up 0.3
		fireSeconds = 1.9, -- spray 1.4, recover 0.5
		drawSeconds = 0.4,
		chargeSeconds = 0.3,
		spraySeconds = 1.4,
		recoverSeconds = 0.5,
		gatlingIn = 0.1,
		gatlingOut = 2.5,
		hover = 0, -- stays on the ground
		drift = 0, -- planted
		turnsPerSecond = 0.75, -- just over one full turn while spraying, so the rain rings the shooter
		shotEvery = 0.04, -- 35 rounds
		elevation = 62,
		rainDelay = 1.0, -- the rain falls from 1.7 s to 3.1 s, after the shooter can move again
		radius = 22, -- Dust Devil's reach; the warning ring is drawn here
		innerRadius = 4, -- nothing lands this close: the shooter's own spot is safe
		splash = 5.5,
		damage = 16, -- per round, to each target within `splash`
		cap = 80, -- most one target takes from one use (power 1): a Gunslinger (120) survives on 40
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1, -- power 10: x1.9 (the cap grows the same)
		radiusPerPower = 0.02,
		maxPower = 100,
		clips = { whole = "hailstormShot" },
		cameraDistance = 30, -- far enough to see the whole circle
	},

	-- The 2026-12-01 Legendaries. User: "things that are a little different
	-- from dust devil and deadeye but still in the same realm of being cool
	-- ... a massive anime ghost train forwards, or ... a lasso that is huge
	-- and grabs everything in the center"; "the legendaries should be pretty
	-- OP"; inspired by Genshin Impact and Honkai: Star Rail ultimates, but
	-- cowboy themed. Each is a different kind of power from the first three.
	-- The timings must match their clips (make_clips.py GHOST_TRAIN_*,
	-- ROUNDUP_*, DEAD_MANS_HAND_*, SHERIFF_STAR_*).

	-- A line that moves: a ghost locomotive.
	GhostTrain = {
		key = "GhostTrain",
		name = "Ghost Train",
		rarity = "Legendary",
		text = "Fire your revolver at the sky and a ghost locomotive thunders out behind you, running down everyone ahead.",
		kind = "train",
		cooldown = 2, -- dev value, like the others
		riseSeconds = 1.0, -- draw 0.3, charge 0.7
		fireSeconds = 1.8, -- the run 1.3, recover 0.5
		drawSeconds = 0.3,
		chargeSeconds = 0.7,
		actSeconds = 1.3,
		recoverSeconds = 0.5,
		pistolIn = 0.08,
		pistolOut = 2.7,
		hover = 0,
		drift = 0,
		turnsPerSecond = 0,
		shotEvery = 1.3, -- one shot: the whistle round
		radius = 110, -- how far the train runs past the shooter
		width = 12, -- the track's width for hits
		trainBehind = 14,
		trainSpeed = 95, -- (110 + 14) / 95 = 1.3 s, the fire phase
		trainLength = 30,
		launch = Vector2.new(40, 55),
		damage = 110, -- once to each target: a Gunslinger (120) is left on 10
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1,
		radiusPerPower = 0.01,
		maxPower = 100,
		clips = { whole = "ghostTrainShot" },
		cameraDistance = 24,
	},

	-- Crowd control: pull everything to one spot and slam it.
	Roundup = {
		key = "Roundup",
		name = "Roundup",
		rarity = "Legendary",
		text = "Whirl a giant starsteel lasso and throw it: everyone inside is hauled to the middle, hogtied, and slammed into the dirt.",
		kind = "lasso",
		cooldown = 2,
		riseSeconds = 1.1, -- draw 0.25, swing 0.85
		fireSeconds = 2.4, -- throw 0.35, cinch 0.35, hold 1.1, slam 0.6
		drawSeconds = 0.25,
		chargeSeconds = 0.85,
		actSeconds = 0.35,
		recoverSeconds = 2.05,
		cinchSeconds = 0.35,
		holdSeconds = 1.1,
		slamSeconds = 0.6,
		slamLift = 9,
		hover = 0,
		drift = 0,
		turnsPerSecond = 0,
		shotEvery = 2.4,
		throwDistance = 26,
		radius = 13, -- the loop's reach round its middle
		cinchDamage = 15,
		damage = 120, -- the slam: a Gunslinger (120) caught in it drops
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1,
		radiusPerPower = 0.02,
		maxPower = 100,
		clips = { whole = "roundupThrow" },
		cameraDistance = 26,
	},

	-- Marks, then a shot each: a domain of cards.
	DeadMansHand = {
		key = "DeadMansHand",
		name = "Dead Man's Hand",
		rarity = "Legendary",
		text = "The world fades to sepia. Five cards, aces and eights, fly out and hang over your foes; draw and shoot each card and it bursts.",
		kind = "cards",
		cooldown = 2,
		riseSeconds = 1.2, -- fan the cards 0.35, fling 0.85
		fireSeconds = 1.4, -- five shots 0.9, recover 0.5
		drawSeconds = 0.35,
		chargeSeconds = 0.85,
		actSeconds = 0.9,
		recoverSeconds = 0.5,
		pistolIn = 1.15,
		pistolOut = 2.45,
		cards = 5,
		cardThrow = 0.15,
		cardFlight = 0.45,
		firstShot = 0.12,
		shotGap = 0.15,
		hover = 0,
		drift = 0,
		turnsPerSecond = 0,
		shotEvery = 0.15,
		radius = 40, -- the domain
		damage = 65, -- per card, to its target
		splash = 7,
		splashDamage = 30,
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1,
		radiusPerPower = 0.01,
		maxPower = 100,
		clips = { whole = "deadMansHand" },
		cameraDistance = 20,
	},

	-- Something that stays out in the world: a grinding boomerang.
	SheriffStar = {
		key = "SheriffStar",
		name = "Sheriff's Star",
		rarity = "Legendary",
		text = "Hurl a giant spinning sheriff's star. It saws through everything in its path, grinds in place dragging foes in, then flies back to your hand.",
		kind = "star",
		cooldown = 2, -- from when the star is home again
		riseSeconds = 0.65, -- draw 0.3, wind-up 0.35
		fireSeconds = 0.65, -- throw 0.25, recover 0.4
		drawSeconds = 0.3,
		chargeSeconds = 0.35,
		actSeconds = 0.25,
		recoverSeconds = 0.4,
		throwAt = 0.05,
		outSeconds = 0.5,
		grindSeconds = 1.4,
		backSeconds = 0.55,
		throwDistance = 42,
		hover = 0,
		drift = 0,
		turnsPerSecond = 0,
		shotEvery = 0.1,
		tick = 0.1,
		radius = 6, -- the star's reach round itself
		damage = 8, -- per tick
		cap = 150,
		pullRadius = 16,
		pullSpeed = 16,
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1,
		radiusPerPower = 0.02,
		maxPower = 100,
		clips = { whole = "sheriffStarThrow" },
		cameraDistance = 22,
	},

	-- The 2026-12-02 Legendaries (user: "make 4 more completely unique
	-- abilities, they can be gun themed too"). Each is a mechanic none of
	-- the others has: a dash, a chain, a summon, a thrown explosive.

	-- Flash Draw: the quick-draw anime beat. One blink and you are past
	-- them, the revolver already back in its holster; then they all drop.
	FlashDraw = {
		key = "FlashDraw",
		name = "Flash Draw",
		rarity = "Legendary",
		text = "Vanish in a blink and reappear 36 studs ahead, fanning the hammer as you pass. Holster the gun, and everyone you passed is hit at once.",
		kind = "dash",
		cooldown = 2,
		riseSeconds = 0.45, -- hand on the grip 0.25, coiled 0.2
		fireSeconds = 1.2, -- the dash 0.2, the stand and holster 1.0
		drawSeconds = 0.25,
		chargeSeconds = 0.2,
		actSeconds = 0.2,
		recoverSeconds = 1.0,
		pistolIn = 0.4,
		pistolOut = 1.15,
		dashDistance = 36,
		cutAt = 0.55, -- after the dash ends: just after the holster clicks
		width = 10,
		hover = 0,
		drift = 0,
		turnsPerSecond = 0,
		shotEvery = 0.1,
		radius = 36,
		damage = 140,
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1,
		radiusPerPower = 0,
		maxPower = 100,
		clips = { whole = "flashDraw" },
		cameraDistance = 22,
	},

	-- Gun Kata (user, 2026-12-02: "something flashier", picked over the
	-- other pitches): omnislash with two revolvers. Vanish, flicker between
	-- up to six foes shooting each one point-blank from an impossible angle,
	-- reappear, spin the guns home, and on the click they all drop.
	GunKata = {
		key = "GunKata",
		name = "Gun Kata",
		rarity = "Legendary",
		text = "Vanish and flicker between up to six foes, shooting each one point-blank from an impossible angle. Reappear, spin both guns home, and on the click they all drop.",
		kind = "kata",
		cooldown = 2,
		riseSeconds = 0.45, -- both hands to the holsters 0.3, coiled 0.15
		fireSeconds = 2.25, -- six jumps 1.2, back, the spin and the click 1.05
		drawSeconds = 0.3,
		chargeSeconds = 0.15,
		actSeconds = 1.2,
		recoverSeconds = 1.05,
		pistolIn = 0.15,
		pistolOut = 2.25, -- holstered on the click
		jumps = 6,
		jumpGap = 0.2,
		kataShot = 0.07,
		clickAt = 0.6,
		clickDamage = 90,
		hover = 0,
		drift = 0,
		turnsPerSecond = 0,
		shotEvery = 0.2,
		radius = 40, -- who it can jump to
		damage = 35, -- each jump's two shots; one foe alone takes all six and the click (300)
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1,
		radiusPerPower = 0.01,
		maxPower = 100,
		clips = { whole = "gunKata" },
		cameraDistance = 26,
	},

	-- Iron Deputy: a summon (like a Genshin construct), cowboy style: a
	-- tripod with two starsteel revolvers and a deputy's badge, slammed down
	-- to hold the ground while you move on.
	IronDeputy = {
		key = "IronDeputy",
		name = "Iron Deputy",
		rarity = "Legendary",
		text = "Slam down a tripod with two revolvers and a deputy's badge. For 6 seconds it turns and shoots every foe it can see.",
		kind = "turret",
		cooldown = 2, -- from when it folds up
		riseSeconds = 0.6, -- over the shoulder 0.3, slammed down 0.3
		fireSeconds = 0.6, -- held 0.2, standing up 0.4
		drawSeconds = 0.3,
		chargeSeconds = 0.3,
		actSeconds = 0.2,
		recoverSeconds = 0.4,
		placeAhead = 5,
		unfoldSeconds = 0.45,
		turretSeconds = 6,
		foldSeconds = 0.35,
		hover = 0,
		drift = 0,
		turnsPerSecond = 0,
		shotEvery = 0.18,
		radius = 32,
		damage = 9, -- a shot
		finisher = "Gunshot",
		hitsPlayers = true,
		damagePerPower = 0.1,
		radiusPerPower = 0.01,
		maxPower = 100,
		clips = { whole = "ironDeputy" },
		cameraDistance = 22,
	},

	-- Powder Keg: kicked rolling down the street, then shot. The blast has
	-- a visible cause (a shot-up explosive), so it may throw people.
	PowderKeg = {
		key = "PowderKeg",
		name = "Powder Keg",
		rarity = "Legendary",
		text = "Kick a lit powder keg rolling ahead, then draw and shoot it. The blast hits everything near it and throws foes into the air.",
		kind = "keg",
		cooldown = 2,
		riseSeconds = 0.55, -- set down 0.3, the kick drawn back 0.25
		fireSeconds = 1.45, -- the roll and the shot 0.95, braced 0.5
		drawSeconds = 0.3,
		chargeSeconds = 0.25,
		actSeconds = 0.95,
		recoverSeconds = 0.5,
		pistolIn = 1.0,
		pistolOut = 1.85,
		rollDistance = 22,
		rollSeconds = 0.8,
		shotDelay = 0.85,
		edgeShare = 0.4,
		launch = Vector2.new(45, 55),
		hover = 0,
		drift = 0,
		turnsPerSecond = 0,
		shotEvery = 0.1,
		radius = 18, -- the blast
		damage = 150, -- at the middle
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1,
		radiusPerPower = 0.01,
		maxPower = 100,
		clips = { whole = "powderKeg" },
		cameraDistance = 24,
	},

	-- The League of Legends inspired pair (user, 2026-12-02: High Noon and
	-- "gun abilities that make sense in league", picked 2 and 3 of five).

	-- Curtain Call (after Jhin's ult): down on one knee, four slow heavy
	-- rifle shots across the map, the fourth a crit.
	CurtainCall = {
		key = "CurtainCall",
		name = "Curtain Call",
		rarity = "Legendary",
		text = "Kneel with the long rifle and fire four heavy shots at whoever is in your sights, clear across the map. The fourth always crits.",
		kind = "snipe",
		cooldown = 2,
		riseSeconds = 0.8, -- down on the knee, the rifle off the back 0.5; sighting 0.3
		fireSeconds = 2.65, -- the four shots 2.1, the rifle back over the shoulder 0.55
		drawSeconds = 0.5,
		chargeSeconds = 0.3,
		actSeconds = 2.1,
		recoverSeconds = 0.55,
		sniperIn = 0.2,
		sniperOut = 3.2,
		shotTimes = { 0.05, 0.65, 1.25, 2.0 }, -- the last after a held breath
		cone = 50,
		critMultiplier = 3,
		hover = 0,
		drift = 0,
		turnsPerSecond = 0,
		shotEvery = 0.6,
		radius = 150,
		damage = 70, -- each of the first three; the fourth 210
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1,
		radiusPerPower = 0,
		maxPower = 100,
		clips = { whole = "curtainCall" },
		cameraDistance = 16,
	},

	-- Collateral Damage (after Graves' ult): one explosive shotgun slug, the
	-- kick throwing the shooter back, a cone of fire past the first target.
	CollateralDamage = {
		key = "CollateralDamage",
		name = "Collateral Damage",
		rarity = "Legendary",
		text = "One explosive slug from the shotgun, with a kick that throws you back through the dirt. It blasts the first foe it meets and bursts into a cone of fire behind them.",
		kind = "slug",
		cooldown = 2,
		riseSeconds = 0.45, -- the shotgun up 0.25, braced 0.2
		fireSeconds = 1.1, -- the kick and skid 0.5, the pump and the shotgun away 0.6
		drawSeconds = 0.25,
		chargeSeconds = 0.2,
		actSeconds = 0.5,
		recoverSeconds = 0.6,
		shotgunIn = 0.08,
		shotgunOut = 1.4,
		kickDistance = 14,
		kickSeconds = 0.3,
		slugSpeed = 180,
		slugRange = 28,
		width = 3,
		cone = 70,
		coneDamage = 85,
		launch = Vector2.new(40, 22),
		hover = 0,
		drift = 0,
		turnsPerSecond = 0,
		shotEvery = 1,
		radius = 20, -- the burst cone's length
		damage = 110, -- the slug's own hit
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1,
		radiusPerPower = 0.01,
		maxPower = 100,
		clips = { whole = "collateralDamage" },
		cameraDistance = 22,
	},

	-- The anime-styles set (user, 2026-12-02: "completely new and different
	-- ... different anime styles but have the same underlying stuff"). Each
	-- plays in its own look from BrandController.StyleKit: High Noon the
	-- spaghetti-western sunset silhouette, Ink Brand sumi-e ink, Ricochet neon
	-- polygons, Lights Out manga impact frames.

	-- High Noon: a called-out duel. The sun drops behind the foe, the two of
	-- you go black against it, three bells, then the draw.
	HighNoon = {
		key = "HighNoon",
		name = "High Noon",
		rarity = "Legendary",
		text = "Call out the foe in your sights. The sun sets behind them, the bell tolls three times, and on the last one you draw faster than they can blink.",
		kind = "duel",
		cooldown = 2,
		riseSeconds = 0.6, -- squared up 0.3, the hand over the gun 0.3
		fireSeconds = 3.1, -- the standoff and the draw 2.2, the twirl, holster and hat tip 0.9
		drawSeconds = 0.3,
		chargeSeconds = 0.3,
		actSeconds = 2.2,
		recoverSeconds = 0.9,
		pistolIn = 2.55,
		pistolOut = 3.35,
		tolls = { 0.25, 0.85, 1.45 },
		drawAt = 2.0,
		cone = 60,
		hover = 0,
		drift = 0,
		turnsPerSecond = 0,
		shotEvery = 1,
		radius = 70,
		damage = 260,
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1,
		radiusPerPower = 0,
		maxPower = 100,
		clips = { whole = "highNoon" },
		cameraDistance = 18,
	},

	-- Ink Brand: six fanned shots paint an ink circle in the dirt, it closes
	-- and holds everyone inside, then the ink erupts.
	InkBrand = {
		key = "InkBrand",
		name = "Ink Brand",
		rarity = "Legendary",
		text = "Fan the hammer into the dirt: every shot paints a stroke of ink. The circle closes and holds everyone inside, then the ink erupts under them.",
		kind = "ink",
		cooldown = 2,
		riseSeconds = 0.45, -- drawn low 0.3, set 0.15
		fireSeconds = 2.0, -- six strokes and the seal 1.1, held and erupting 0.9
		drawSeconds = 0.3,
		chargeSeconds = 0.15,
		actSeconds = 1.1,
		recoverSeconds = 0.9,
		pistolIn = 0.15,
		pistolOut = 1.5,
		strokes = 6,
		strokeAt = 0.05,
		strokeGap = 0.17,
		sealAt = 1.05,
		eruptAt = 1.85,
		inkAhead = 13,
		hover = 0,
		drift = 0,
		turnsPerSecond = 0,
		shotEvery = 0.17,
		radius = 13, -- the circle's radius
		damage = 120,
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1,
		radiusPerPower = 0.01,
		maxPower = 100,
		clips = { whole = "inkBrand" },
		cameraDistance = 24,
	},

	-- Ricochet: a no-look shot that bounces from foe to foe, faster and
	-- harder each time.
	Ricochet = {
		key = "Ricochet",
		name = "Ricochet",
		rarity = "Legendary",
		text = "A no-look shot that never stops: it bounces from foe to foe, up to seven, faster and harder with every hit.",
		kind = "ricochet",
		cooldown = 2,
		riseSeconds = 0.5, -- drawn and flipped up 0.25, looking away 0.25
		fireSeconds = 1.9, -- the bolt's run 1.3, holstered 0.6
		drawSeconds = 0.25,
		chargeSeconds = 0.25,
		actSeconds = 1.3,
		recoverSeconds = 0.6,
		pistolIn = 0.12,
		pistolOut = 1.9,
		bounces = 7,
		bounceRange = 26,
		boltSpeed = 140,
		bounceGrowth = 0.25,
		cone = 70,
		hover = 0,
		drift = 0,
		turnsPerSecond = 0,
		shotEvery = 1,
		radius = 45, -- how far the first foe can be
		damage = 40, -- the first hit; the seventh 100
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1,
		radiusPerPower = 0,
		maxPower = 100,
		clips = { whole = "ricochet" },
		cameraDistance = 22,
	},

	-- Lights Out: dash in, the gun jammed into the foe, one shot that
	-- launches them like a bowling ball through everyone behind.
	LightsOut = {
		key = "LightsOut",
		name = "Lights Out",
		rarity = "Legendary",
		text = "Dash in, jam the gun into the foe and fire. They fly off like a cannonball, bowling through everyone behind them.",
		kind = "lightsout",
		cooldown = 2,
		riseSeconds = 0.35, -- hand on the grip 0.2, coiled 0.15
		fireSeconds = 1.25, -- the dash 0.2, the shot and the follow-through 1.05
		drawSeconds = 0.2,
		chargeSeconds = 0.15,
		actSeconds = 0.2,
		recoverSeconds = 1.05,
		pistolIn = 0.15,
		pistolOut = 1.3,
		dashDistance = 14,
		launchSpeed = 120,
		width = 5,
		collateral = 70,
		hover = 0,
		drift = 0,
		turnsPerSecond = 0,
		shotEvery = 1,
		radius = 32, -- the launch line's length
		damage = 150,
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1,
		radiusPerPower = 0,
		maxPower = 100,
		clips = { whole = "lightsOut" },
		cameraDistance = 20,
	},

	-- The ranged Wild West set (2026-12-02): each calls up a piece of the
	-- frontier where the shooter aims, like Ghost Train's locomotive (user:
	-- "ranged abilities instead of melee ... cowboy themed or wild west
	-- themed"), each in its own look (BrandController/StyleKit).

	-- Buzzard Circle: the Western omen. One shot over the spot calls the
	-- buzzards; they wheel there with their shadows in the dirt, then drop
	-- on whoever is underneath.
	BuzzardCircle = {
		key = "BuzzardCircle",
		name = "Buzzard Circle",
		rarity = "Legendary",
		text = "Fire one shot over the spot you aim at. Buzzards gather and wheel above it, their shadows circling in the dirt, then dive one by one onto whoever is below.",
		kind = "buzzards",
		cooldown = 2,
		riseSeconds = 0.5, -- drawn 0.25, thrust at the sky 0.25
		fireSeconds = 0.9, -- the shot 0.3, pointing at the spot and holstered 0.6
		drawSeconds = 0.25,
		chargeSeconds = 0.25,
		actSeconds = 0.3,
		recoverSeconds = 0.6,
		pistolIn = 0.1,
		pistolOut = 1.15,
		aimRange = 70,
		aimMin = 12,
		lingerSeconds = 3.9, -- the last dive lands 3.35 in, then they fly off
		buzzards = 6,
		gatherSeconds = 0.9,
		circleSeconds = 0.9,
		circleRadius = 9,
		circleHeight = 26,
		diveGap = 0.25,
		diveSeconds = 0.3,
		hover = 0,
		drift = 0,
		turnsPerSecond = 0,
		shotEvery = 1,
		radius = 16, -- the circle the dives look for foes in
		damage = 45, -- a dive
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1,
		radiusPerPower = 0.01,
		maxPower = 100,
		clips = { whole = "buzzardCircle" },
		cameraDistance = 22,
	},

	-- Hot Iron: the Brand system's own namesake. A giant red-hot ranch
	-- branding iron drops out of the sky and stamps the ground; the brand
	-- glows and burns, cooling from white-hot to char.
	HotIron = {
		key = "HotIron",
		name = "Hot Iron",
		rarity = "Legendary",
		text = "Fire a shot at the sky and a giant red-hot branding iron drops on the spot you aim at. It stamps your brand into the ground, and the brand keeps burning whoever stands on it.",
		kind = "iron",
		cooldown = 2,
		riseSeconds = 0.55, -- drawn 0.25, thrust at the sky 0.3
		fireSeconds = 0.95, -- the shot, the arm brought down like a gavel 0.35, holstered 0.6
		drawSeconds = 0.25,
		chargeSeconds = 0.3,
		actSeconds = 0.35,
		recoverSeconds = 0.6,
		pistolIn = 0.12,
		pistolOut = 1.38,
		aimRange = 60,
		aimMin = 10,
		lingerSeconds = 4.1, -- the slam at 0.6, six burns 0.5 apart, then cold
		dropAt = 0.6,
		burnRadius = 8,
		burnDamage = 14,
		burnEvery = 0.5,
		burnTicks = 6,
		hover = 0,
		drift = 0,
		turnsPerSecond = 0,
		shotEvery = 1,
		radius = 10, -- the slam
		damage = 150,
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1,
		radiusPerPower = 0.01,
		maxPower = 100,
		clips = { whole = "hotIron" },
		cameraDistance = 22,
	},

	-- Black Gold: a boomtown oil strike. The first shot strikes oil, the
	-- gusher rains black over everyone near, the second shot sets it all
	-- alight.
	BlackGold = {
		key = "BlackGold",
		name = "Black Gold",
		rarity = "Legendary",
		text = "Shoot the ground where you aim and strike oil: a black gusher erupts, raining on everyone near and gluing them in place. Then take aim once more, and one shot turns the whole thing into a column of fire.",
		kind = "gusher",
		cooldown = 2,
		riseSeconds = 0.4, -- drawn 0.2, aimed at the dirt 0.2
		fireSeconds = 1.85, -- the strike, watching the gusher, the second shot at 1.3, holstered
		drawSeconds = 0.2,
		chargeSeconds = 0.2,
		actSeconds = 1.25,
		recoverSeconds = 0.6,
		pistolIn = 0.1,
		pistolOut = 2.0,
		aimRange = 55,
		aimMin = 10,
		lingerSeconds = 2.7, -- lit at 1.3, the burning rain 0.8, the smoke
		gushAt = 0.3,
		igniteAt = 1.3,
		burnDamage = 12,
		burnEvery = 0.4,
		burnTicks = 2,
		hover = 0,
		drift = 0,
		turnsPerSecond = 0,
		shotEvery = 1,
		radius = 12, -- the oil
		damage = 150, -- the ignition
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1,
		radiusPerPower = 0.01,
		maxPower = 100,
		clips = { whole = "blackGold" },
		cameraDistance = 24,
	},

	-- Telegraph Line: the frontier's wire. Two shots plant the poles, the
	-- line taps D-R-A-W in Morse through whoever stands under it, then STOP.
	TelegraphLine = {
		key = "TelegraphLine",
		name = "Telegraph Line",
		rarity = "Legendary",
		text = "Two shots plant telegraph poles where you aim, a wire strung between them. The line taps out D-R-A-W in Morse, every pulse jolting whoever is under it, then STOP, and the wire snaps.",
		kind = "telegraph",
		cooldown = 2,
		riseSeconds = 0.45, -- drawn 0.2, aimed at the first pole 0.25
		fireSeconds = 1.1, -- the two shots 0.2 apart, the hammer tapped 0.5, holstered 0.6
		drawSeconds = 0.2,
		chargeSeconds = 0.25,
		actSeconds = 0.5,
		recoverSeconds = 0.6,
		pistolIn = 0.1,
		pistolOut = 1.3,
		aimRange = 60,
		aimMin = 14,
		lingerSeconds = 4.4, -- the message runs 3 seconds, STOP at 4.52 into the use
		poleGap = 0.2,
		poleHeight = 10,
		message = "DRAW",
		pulsesAt = 0.6,
		morseUnit = 0.075,
		pulseSeconds = 0.32,
		dashMultiplier = 2.2,
		snapMultiplier = 6,
		hover = 0,
		drift = 0,
		turnsPerSecond = 0,
		shotEvery = 1,
		radius = 13, -- either side of the target: the poles
		width = 8, -- the corridor under the wire
		damage = 9, -- a dot
		finisher = "Finisher",
		hitsPlayers = true,
		damagePerPower = 0.1,
		radiusPerPower = 0,
		maxPower = 100,
		clips = { whole = "telegraphLine" },
		cameraDistance = 22,
	},
}


local module = {}
module.list = Brands

-- The order the Legendary test panel lists them in (Client BrandTester).
module.ORDER = { "DustDevil", "Deadeye", "Hailstorm", "GhostTrain", "Roundup", "DeadMansHand", "SheriffStar",
	"FlashDraw", "GunKata", "IronDeputy", "PowderKeg",
	"CurtainCall", "CollateralDamage", "HighNoon", "InkBrand", "Ricochet", "LightsOut",
	"BuzzardCircle", "HotIron", "BlackGold", "TelegraphLine" }

-- The CollectionService tag the server puts on every NPC model that can use
-- a Brand (players' characters need none). Clients draw a Brand's effects
-- for players' characters and for every model with this tag. Such a model
-- carries the same attributes a character does ("Brand", "BrandStart", ...)
-- and its own "Power".
module.USER_TAG = "BrandUser"

-- The Brand a key names, or nil.
function module.get(key: any): Brand?
	if type(key) ~= "string" then
		return nil
	end
	return Brands[key]
end

-- Seconds the whole active power lasts (rise and spin).
function module.seconds(brand: Brand): number
	return brand.riseSeconds + brand.fireSeconds
end

-- Seconds from the start until everything the power sent out is done: the
-- use itself, or longer for a Sheriff's Star still flying home. The cooldown
-- counts from here.
function module.lasts(brand: Brand): number
	local seconds = module.seconds(brand)
	if brand.kind == "star" then
		local flight = (brand.outSeconds or 0) + (brand.grindSeconds or 0) + (brand.backSeconds or 0)
		return math.max(seconds, brand.riseSeconds + (brand.throwAt or 0) + flight)
	elseif brand.kind == "turret" then
		local standing = (brand.unfoldSeconds or 0) + (brand.turretSeconds or 0) + (brand.foldSeconds or 0)
		return math.max(seconds, brand.riseSeconds + standing)
	elseif brand.lingerSeconds then
		-- the ranged Wild West set: what it called up is still out
		return math.max(seconds, brand.riseSeconds + brand.lingerSeconds)
	end
	return seconds
end

-- How many shots one use fires (a barrage: rounds sprayed up).
function module.shots(brand: Brand): number
	if brand.kind == "barrage" then
		return math.floor((brand.spraySeconds or 0) / brand.shotEvery + 1e-6)
	elseif brand.kind == "cards" then
		return brand.cards or 5
	elseif brand.kind == "kata" then
		return brand.jumps or 6
	elseif brand.kind == "snipe" then
		return if brand.shotTimes then #brand.shotTimes else 4
	elseif brand.kind == "slug" or brand.kind == "duel" or brand.kind == "lightsout" then
		return 1
	elseif brand.kind == "ink" then
		return brand.strokes or 6
	elseif brand.kind == "ricochet" then
		return brand.bounces or 7
	elseif brand.kind == "buzzards" then
		return brand.buzzards or 6
	elseif brand.kind == "iron" then
		return 1
	elseif brand.kind == "gusher" or brand.kind == "telegraph" then
		return 2
	elseif brand.kind == "turret" then
		return math.floor((brand.turretSeconds or 0) / brand.shotEvery + 1e-6)
	end
	return math.floor(brand.fireSeconds / brand.shotEvery + 1e-6)
end

-- Damage per shot and radius for a player's power (nil or below 1 counts as 1).
function module.scaled(brand: Brand, power: any): { damage: number, radius: number }
	local p = if type(power) == "number" and power == power then math.clamp(power, 1, brand.maxPower) else 1
	local above = p - 1
	return {
		damage = brand.damage * (1 + brand.damagePerPower * above),
		radius = brand.radius * (1 + brand.radiusPerPower * above),
	}
end

return module
