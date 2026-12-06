--!strict
--[[
	SwingWind: the wind a swing throws, for every clip that swings something
	(drawn by Client TestKitController.SwingWind with the Blender pieces of
	VfxArt.MODELS.swingWind, tools/vfx/swing_wind.py).

	User, 2026-12-05, from the wind style board
	(https://claude.ai/artifact/CvVNV1WJmpRV7YowfgcxmV): "build the effects to
	be like the battleground shells one or the frosted crescent"; after plain
	Roblox Trails: "maybe you use blender to build the effects?"; then "get rid
	of the sparkles" and "make sure each wind VFX makes sense ... there needs
	to be rules for them".

	THE WIND RULES
	  1. Air goes the way the thing that pushed it went. Every piece takes its
	     direction from the move at the hit (the blade tip's path round the
	     swinger over its last few frames, the body's turn), never from fixed
	     world axes; only "up" and the ground are fixed. The path is measured
	     from the swinger's root, so a jump, lunge or dash carrying the whole
	     body does not tilt the swing (a jumping spin first came out upright).
	  2. Nothing turns unless the move turns. Spirals and spin (Mist) only on
	     spins; everything else is straight.
	  3. The kind of push decides the pieces (HITS):
	       cut     a blade swept across: the drawn slash (YorusDevs' way) in
	               the swing's plane, its head on the blade and riding it,
	               its tail trailing back along the path; a few thin wind
	               lines round it; it drifts on the way the blade went
	       spin    the body turning round with the blade out: the cut's slash,
	               and a swirl at blade height turning the same way as the body
	       thrust  a punch or a stab straight ahead: a cone of straight streaks
	               and rings travelling out along it
	       rise    a blow upward: the cut's slash in the upright plane, a cone up
	       bite    a pick biting rock: a small slash, dust thrown back out of
	               the bite (against the swing, and up)
	       plunge  a blade driven into the ground: no swing plane, so the
	               air and dust are squeezed out along the ground (rule 7)
	       landing the whole body coming down: a bigger plunge
	       chop    a cut that ends in the ground: a cut, then a plunge
	  4. Ground pieces sit on the ground under the point that hit it; dust and
	     rocks only ever move away from that point. A swing on the ground also
	     stirs the sand at the feet (the step under it); in the air it doesn't.
	  5. Size follows force: a cut is smaller than a chop or a plunge.
	  6. Wind lingers and thins away (the reference arcs hold about 0.4 s);
	     only a light flash would cut off at once.
	  7. Ground hits stay LOW and go OUT (user, 2026-12-05: "i dont like the
	     ... wind movement VFX for when we land on the ground"; references:
	     CGHOW's stylized dust impact, ActionVFX dust waves, Unity and Unreal
	     ground slams, stylised ground wind). Nothing domes up over the
	     swinger: a dust crown splashes up and out a little and sinks back,
	     dust rolls outward along the ground and slows, thin wind streaks and a
	     shock ring run out flat, rocks fly out low, and a cracked mark stays
	     on the ground a moment after the dust is gone.
	  8. Every swing is heard and felt (user, 2026-12-05: "it doesn't feel
	     impactful"): a sound at the blade, and this player's camera kicked
	     the way their swing went, springing back.

	clips[name]  (names as in Tables.TestKit)
	  blade   which blade pushes the air: a prop in Tables.TestKit.props, or
	          "fist" (the swing hand's knuckles)
	  hand    "Right" or "Left": the fist that swings (fists only)
	  hits    { { seconds into the clip, kind } }: kind is a key of HITS
	  land    the kind played when the clip ends on landing (air moves)

	A hit fires where the blade's sweep ENDS, not where it starts: the wind
	is measured off the path just before the hit (WAY_WINDOW), so a hit on
	the wind-up throws the wind backwards. Knife and fist times were measured
	in Studio from the tip's path; the pick's are the Library's contact times
	(each held after the hit).
]]

export type Clip = {
	blade: string,
	hand: string?,
	hits: { { any } },
	land: string?,
}

local SwingWind = {}

-- A prop blade runs from BASE of the way to its tip, out to the tip.
SwingWind.BASE = 0.3

-- A fist's blade, in its grip frame: across the knuckles.
SwingWind.FIST = { base = Vector3.new(0, 0, 0.3), tip = Vector3.new(0, 0, -0.3) }

-- The swing turns round this point: the swinger's root, raised to the
-- shoulder (the arm's pivot).
SwingWind.CHEST = 1.5

-- Seconds of clip time the swing's way is measured over. The anime clips
-- snap between held poses (a knife sweep is one 7-stud jump inside 0.07 s),
-- so the window is in clip time, not frames, and must reach back past the
-- pose before the sweep.
SwingWind.WAY_WINDOW = 0.08

-- The airflow ribbons' colours: white, a few pale blue.
SwingWind.FROST = {
	core = Color3.fromRGB(255, 255, 255),
	pale = Color3.fromRGB(190, 222, 255),
	band = Color3.fromRGB(150, 205, 255), -- a wind band's sheet (its edge is core)
}

-- The slash's layers (white drawings, VfxArt.slash), each tinted on its own:
-- one drawing takes any element. Textures are lit by the world, so the slash
-- does not glow (user rule); without a glow the deep blue rim is what holds
-- it on bright sand (a pale body alone washed out, seen 2026-12-05).
SwingWind.SLASH_TINT = {
	rim = Color3.fromRGB(40, 125, 235),
	body = Color3.fromRGB(175, 215, 255),
	core = Color3.fromRGB(255, 255, 255),
}

-- A flat slash seen edge-on is invisible (a flat cut seen from behind the
-- shoulder faced the camera at 0.09). When it faces this player's camera
-- less than `facing` (|cos| of the angle), it is tilted toward the camera
-- about the line from the pivot to its head, at most `tilt` degrees: the
-- head stays on the blade and the tail still trails back. A readability
-- cheat on top of rule 1, kept small.
SwingWind.SLASH_FACE = { facing = 0.5, tilt = 40 }

-- What the pieces are made of. The airflow ribbons and the wake are plain
-- SmoothPlastic, lit by the world like any part, so they do not glow (user,
-- 2026-12-05: "make the slash not have a light value, so it doesnt glow");
-- dust is plain too; the rest of the wind stays Neon.
SwingWind.MATERIAL = {
	slash = Enum.Material.SmoothPlastic,
	dust = Enum.Material.SmoothPlastic,
	wind = Enum.Material.Neon,
}

SwingWind.SHELL = Color3.fromRGB(236, 246, 255)

-- Sounds (Roblox audio ids, the Judge fight's own uploads, JudgeArt.sounds).
SwingWind.SOUNDS = {
	whoosh = 138269694368715,
	rubble = 93220377112152, -- stone breaking: a pick biting rock
	slam = 94552730819110,
}

-- How see-through each piece starts. The Neon wind strokes stay faint: any
-- more and they bloom into a white blob on bright sand (tried 2026-12-05).
-- The slash does not glow, so it can be solid.
SwingWind.LOOK = {
	slash = 0, -- the flipbook slash's layers (the drawing's alpha carries the shape)
	lines = 0.1, -- the airflow ribbons round a slash or a spin
	bandSheet = 0.4, -- a roll's wind band, half see-through (Genshin's bands are clear in the middle)
	bandEdge = 0, -- the band's bright edge, solid
	crown = 0,
	rays = 0.5,
	swirl = 0.5,
	jet = 0.25,
}

-- Every piece holds its look until this share of its life, then thins away
-- over the rest.
SwingWind.CUT = 0.4

-- Sand: body, shade, light (LegendFx.puff tones; the crown and the rolling
-- dust take the body).
SwingWind.SAND = {
	Color3.fromRGB(222, 196, 152),
	Color3.fromRGB(178, 146, 104),
	Color3.fromRGB(246, 230, 198),
}

-- What each kind of push adds. Every piece is optional.
--   slash   the YorusDevs slash in the swing plane (TestKitController.SwingSlash:
--           the drawn flipbook, VfxArt.slash): its outer edge on radius
--           reach times the tip's distance from the pivot, at least `min`
--           studs; seconds (its 16 frames play over them), sweep (degrees it
--           drifts on, the way the blade went), ride (seconds its head
--           follows the blade after the hit). A steep swing's circle is
--           shrunk so it reaches at most `dip` studs into the ground (air
--           does not go into the ground; at a 6.5 radius round the chest a
--           backhand lost half its arc in the sand), but never below
--           `floor`. Round it, `lines` airflow ribbons (user, 2026-12-06:
--           "lets implement airflow ribbons for the knife and roll"), each
--           `spread` of the radius in or out, `lift` of it above or below
--           the plane, lagging up to `lag` degrees behind, fanned up to
--           `fan` degrees off the plane and `every` seconds after the last,
--           snapping out from `snap` of their size and turning on
--           `lineSweep` degrees the way the blade went, fast, then slowing.
--   wrap    airflow ribbons wrapped round the swinger's body, turning the
--           way the body spun (spins only, rule 2): how many, radius range
--           (studs), height range (studs from the root), seconds range,
--           sweep (degrees), every (seconds between them)
--   swirl   Mist round the swinger at blade height, turning the way the body
--           turns: radius from -> to, seconds, turn (radians a second)
--   jet     the Cone along the push: scale from -> to (X, Y across, Z along),
--           seconds
--   rings   torn rings standing across the push, each further along and a
--           beat later: count, size, spacing (studs), every (seconds)
--   kickup  dust thrown back out of a bite: count, size, distance (studs)
--   crown   the dust crown round the ground point: scale from -> to (radius,
--           height, radius; the mesh is radius 1, 0.57 tall), seconds
--   roll    dust puffs thrown out along the ground from a ring round the
--           point, slowing as they roll: count, ring radius, size from -> to,
--           speed (studs a second), seconds
--   rays    Rays out along the ground: radius from -> to, seconds
--   ring    dust rolling out low all round, as far as a ring this many studs
--           across (LegendFx.dustRing; a flat cel shock ring until the user
--           found the smoke "SUPER cartoony", 2026-12-06)
--   cracks  the cracked mark left on the ground: size (studs across), how
--           long it stays, how long it then takes to go (seconds)
--   rocks   rocks thrown out of the ground, low: count
--   footing the sand stirred at the feet of a grounded swing: ring (as ring),
--           dust (as roll)
--   sound   at the blade: id (a key of SOUNDS), volume, speed range (pitch)
--   kick    studs this player's camera is pushed the way the swing went
--   shake   camera trauma (Feel.CameraShake)
local SLASH = {
	reach = 1.6,
	min = 4.5,
	dip = 1,
	floor = 3,
	life = 0.45,
	sweep = 25,
	ride = 0.12,
	lines = 3,
	lineSweep = 90,
	snap = 0.7,
	spread = { 0.85, 1.2 },
	lift = 0.12,
	lag = 30,
	fan = 20,
	every = 0.012,
}
-- Small on purpose: at 7 studs and light sand the ring outshone the slash.
local FOOTING = {
	ring = 4.5,
	dust = { count = 4, radius = 0.7, size = { 0.8, 1.4 }, speed = { 5, 8 }, life = 0.45 },
}
local function whoosh(low: number, high: number, volume: number)
	return { id = "whoosh", speed = { low, high }, volume = volume }
end
-- Radius 6 at most: bigger, and a dome round a hit a few studs ahead
-- swallows the camera (seen 2026-12-05 as giant white walls).
local PLUNGE = {
	crown = { from = Vector3.new(1, 0.8, 1), to = Vector3.new(3.4, 2.6, 3.4), life = 0.55 },
	roll = { count = 9, radius = 1.2, size = { 1.4, 2.8 }, speed = { 12, 18 }, life = 0.7 },
	rays = { from = 1.5, to = 9, life = 0.4 },
	ring = 12,
	cracks = { size = 5, stay = 1.2, fade = 0.5 },
	rocks = 4,
	sound = { id = "slam", speed = { 1.15, 1.3 }, volume = 0.6 },
	kick = 0.35,
	shake = 0.26,
}
local LANDING = {
	crown = { from = Vector3.new(1.6, 1.1, 1.6), to = Vector3.new(5.4, 3.6, 5.4), life = 0.6 },
	roll = { count = 10, radius = 2.4, size = { 2, 3.6 }, speed = { 14, 22 }, life = 0.8 },
	rays = { from = 2, to = 12, life = 0.45 },
	ring = 16,
	cracks = { size = 7, stay = 1.4, fade = 0.6 },
	rocks = 6,
	sound = { id = "slam", speed = { 0.95, 1.05 }, volume = 0.8 },
	kick = 0.5,
	shake = 0.34,
}

local function with(base: { [string]: any }, more: { [string]: any }): { [string]: any }
	local out = table.clone(base)
	for key, value in more do
		out[key] = value
	end
	return out
end

SwingWind.HITS = {
	cut = { slash = SLASH, footing = FOOTING, sound = whoosh(1.05, 1.2, 0.6), kick = 0.35 },
	spin = {
		slash = with(SLASH, { lines = 5 }),
		swirl = { from = 2.5, to = 7, life = 0.45, turn = 6 },
		wrap = { count = 4, radius = { 2.4, 3.2 }, height = { -1.8, 1.2 }, life = { 0.45, 0.6 }, sweep = 140, every = 0.03 },
		footing = FOOTING,
		sound = whoosh(0.85, 0.95, 0.7),
		kick = 0.3,
	},
	thrust = {
		jet = { from = Vector3.new(0.6, 0.6, 0.8), to = Vector3.new(2, 2, 4.5), life = 0.3 },
		rings = { count = 2, size = 3, spacing = 1.6, every = 0.05 },
		sound = whoosh(1.3, 1.45, 0.45),
		kick = 0.4,
		shake = 0.06,
	},
	rise = {
		slash = SLASH,
		jet = { from = Vector3.new(0.8, 0.8, 1), to = Vector3.new(2.6, 2.6, 5.5), life = 0.35 },
		footing = FOOTING,
		sound = whoosh(0.95, 1.05, 0.6),
		kick = 0.4,
		shake = 0.18,
	},
	bite = {
		slash = with(SLASH, { lines = 2, reach = 1.4, min = 3.5, life = 0.35, sweep = 20 }),
		kickup = { count = 3, size = 2.4, distance = 1.4 },
		footing = FOOTING,
		sound = { id = "rubble", speed = { 1.1, 1.25 }, volume = 0.5 },
		kick = 0.3,
		shake = 0.08,
	},
	plunge = PLUNGE,
	landing = LANDING,
	chop = with(PLUNGE, { slash = SLASH }),
}

-- A roll's air (WindController.RollWind; user, 2026-12-06: "lets implement
-- airflow ribbons for the knife and roll"). Timed to the Shoulder Roll clip's
-- keys (tools/animations/make_clips.py roll()): the dive at 0.09 s, the
-- right shoulder on the ground at 0.20 s, up on a knee at 0.52 s; the body
-- turns once forward round the hips from 0.09 to 0.52 s. A roll is a routine
-- move (roll rulebook: small dust, no shake), so it stays smaller than a hit.
--   at     seconds after the roll starts that its air starts (the dive)
--   bands  the 3D wind round the tumbling body (user, 2026-12-06: "i want the
--          roll to have the wind around the player in like a 3D manner, look
--          at how wind burst work in genshin"; preview page
--          https://claude.ai/artifact/7P7Tc6iRhWDSjjza7RLD4a): wide pale
--          bands with a white edge, after Kazuha's skill. Each is { mesh,
--          tilt (degrees its axis leans off the tumble axis towards the
--          roll's way; the tumble axis alone is edge-on to the camera behind
--          the player), radius range (studs) }; the first is the tight ring
--          round the body. All turn the way the body tumbles (rule 2):
--          `spread` along their axis (studs), `ride` (seconds they move with
--          the body before it leaves them), seconds range, sweep (degrees),
--          every (seconds between them), snap (start size share)
--   wake   Wake speed lines flat on the ground behind the dive: scale from ->
--          to (width, 1, length), seconds
--   dust   at the shoulder's contact: seconds after `at`, ring size and
--          seconds, puff size
SwingWind.ROLL = {
	at = 0.06,
	bands = {
		list = {
			{ mesh = "Band3", tilt = 15, radius = { 1.4, 1.6 } },
			{ mesh = "Band1", tilt = 40, radius = { 2.6, 3.0 } },
			{ mesh = "Band2", tilt = -35, radius = { 2.4, 2.8 } },
			{ mesh = "Band1", tilt = -60, radius = { 3.0, 3.4 } },
			{ mesh = "Band3", tilt = 55, radius = { 2.8, 3.2 } },
		},
		spread = 0.3,
		ride = 0.45,
		life = { 0.6, 0.75 },
		sweep = 300,
		every = 0.03,
		snap = 0.75,
	},
	wake = { from = Vector3.new(2, 1, 1.5), to = Vector3.new(2.6, 1, 6), life = 0.45 },
	dust = { at = 0.14, ring = 3.5, ringLife = 0.35, puff = 1.6 },
}

-- Thrown rocks: speed out and up (studs a second; low arcs, rule 7), size
-- (studs), seconds.
SwingWind.ROCK = { out = { 10, 18 }, up = { 7, 12 }, size = { 0.35, 0.7 }, life = 0.8 }

-- How far from the swinger a hit still shakes the camera (studs).
SwingWind.SHAKE_REACH = 60

SwingWind.clips = {
	-- Knife hit times measured in Studio (2026-12-05) from the tip's path: each
	-- sweep is one pose jump, and its cut fires just after the jump lands, so
	-- the way and the trail come from the sweep, not the wind-up before it.
	KnifeSlash1 = { blade = "knife", hits = { { 0.22, "cut" } } }, -- swept flat across, right to left (lands 0.16 to 0.21)
	KnifeSlash2 = { blade = "knife", hits = { { 0.18, "cut" } } }, -- rising backhand, left-low to front-right (lands 0.15)
	-- The finisher: a jumping full spin with the arm out (right-front to
	-- front-left lands 0.30), then the knife driven straight down into the
	-- ground (lands 0.51).
	KnifeSlash3 = { blade = "knife", hits = { { 0.32, "spin" }, { 0.53, "plunge" } } },
	-- Plunged straight down below the feet in the air, then the landing.
	KnifeAirStab = { blade = "knife", hits = { { 0.17, "thrust" } }, land = "landing" },
	-- Fist hit times measured in Studio (2026-12-05): the Library's times are
	-- where each punch starts; these are where the fist reaches full extension.
	Jab = { blade = "fist", hand = "Left", hits = { { 0.13, "thrust" } } }, -- out 0.08 to 0.13
	Cross = { blade = "fist", hand = "Right", hits = { { 0.18, "thrust" } } }, -- out 0.12 to 0.18
	Uppercut = { blade = "fist", hand = "Right", hits = { { 0.31, "rise" } } }, -- dips to 0.18, up 0.25 to 0.32
	PickSwing = { blade = "pick", hits = { { 0.6, "bite" } } }, -- cut down on a diagonal into the rock
	PickSwingSide = { blade = "pick", hits = { { 0.32, "bite" } } }, -- whipped round flat into the rock face
	PickPowerSwing = { blade = "pick", hits = { { 1, "chop" }, { 1.6, "chop" } } }, -- two deep overhead hits
} :: { [string]: Clip }

return SwingWind
