--!strict
--[[
	SwingWind: the wind a swing throws, for every clip that swings something
	(drawn by Client TestKitController.SwingWind with the Blender pieces of
	VfxArt.MODELS.swingWind, tools/vfx/swing_wind.py).

	User, 2026-12-05, from the wind style board
	(https://claude.ai/artifact/CvVNV1WJmpRV7YowfgcxmV): "build the effects to
	be like the battleground shells one or the frosted crescent", then, after
	a first pass of plain Roblox Trails "look nothing like the ones from the
	demo": "maybe you use blender to build the effects?". So:
	  - Frosted Crescent: on a hit, crescents in the swing's own plane, full
	    size on their first frame (a white Neon blade inside an icy halo, an
	    echo further out), sweeping on and cut away; sparkles off the tip
	    while it moves fast; a pinpoint flash.
	  - Battleground Shells: heavy blows add two counter-spinning domes of wind
	    strokes, a swirl of mist on the ground, a torn shock
	    ring, sand puffs, thrown rocks and a camera shake.
	  - Punches throw a cone of twisted air along the fist.

	clips[name]  (names as in Tables.TestKit)
	  blade   which blade draws the wind: a prop in Tables.TestKit.props, or
	          "fist" (the swing hand's knuckles)
	  hand    "Right" or "Left": the fist that swings (fists only)
	  hits    { { seconds into the clip, kind } }: kind is a key of HITS
	  land    the hit kind played when the clip ends on landing (air moves)

	The hit times are the clips' own (Movement.Config.Library notes).
]]

export type Clip = {
	blade: string,
	hand: string?,
	hits: { { any } },
	land: string?,
}

local SwingWind = {}

-- Sparkles shed off the tip while it moves this fast (studs a second); they
-- stop below OFF, so the wind-up and the settle stay clean.
SwingWind.SPEED_ON = 16
SwingWind.SPEED_OFF = 10
SwingWind.SPARKLES_PER_STUD = 0.9

-- A prop blade runs from BASE of the way to its tip, out to the tip.
SwingWind.BASE = 0.3

-- A fist's blade, in its grip frame: across the knuckles.
SwingWind.FIST = { base = Vector3.new(0, 0, 0.3), tip = Vector3.new(0, 0, -0.3) }

-- The swing turns round this point: the swinger's root, raised to the chest.
SwingWind.CHEST = 1.0

-- Tip positions kept to measure the swing's way (frames).
SwingWind.HISTORY = 4

SwingWind.FROST = {
	core = Color3.fromRGB(255, 255, 255),
	rim = Color3.fromRGB(90, 170, 255), -- deep enough to stay blue through Neon bloom on sand
}

SwingWind.SHELL = Color3.fromRGB(236, 246, 255)

-- How see-through each piece starts (Neon, so it glows through).
SwingWind.LOOK = {
	arc = 0,
	glow = 0.72,
	-- Strokes and mist stay faint: any more Neon and the dome blooms into a
	-- white blob on bright sand (tried 2026-12-05; the Veil skin did too, so
	-- it is left out).
	shell = 0.6,
	mist = 0.55,
	cone = 0.2,
}

-- Every piece holds its look until this share of its life, then is cut away
-- over the rest (a quick wipe, not a slow fade).
SwingWind.CUT = 0.55

-- Sand puffs: body, shade, light (LegendFx.puff tones).
SwingWind.SAND = {
	Color3.fromRGB(222, 196, 152),
	Color3.fromRGB(178, 146, 104),
	Color3.fromRGB(246, 230, 198),
}

-- What each kind of hit adds. Every piece is optional.
--   flash   pinpoint star at the tip: size, seconds
--   burst   sparkles thrown out of the hit
--   arcs    crescents in the swing plane: how many (each further out and a
--           beat later), reach (radius over the tip's distance from the
--           chest), at least `min` studs, seconds, sweep (degrees they turn on)
--   cone    a punch's air along the swing: scale from -> to (X, Y across,
--           Z along), seconds, spin (radians a second about its axis)
--   shells  the wind dome on the ground under the hit: scale from -> to
--           (radius, height, radius), seconds, spin
--   mist    the ground swirl: radius from -> to, seconds, spin
--   ring    torn shock ring flat on the ground: size, seconds
--   rings   torn rings across the swing's way: count, first size, spacing
--   puffs   sand puffs: count, size, radius; round the ground under the
--           hit, or round the tip with at = "tip" (a pick biting rock)
--   rocks   rocks thrown out of the ground: count
--   shake   camera trauma (Feel.CameraShake)
local ARCS = { count = 2, reach = 1.3, min = 3, life = 0.24, sweep = 40 }
-- Radius 6 at most: bigger, and the dome round a hit a few studs ahead
-- swallows the camera (seen 2026-12-05 as giant white walls).
local DOME = { from = Vector3.new(1.5, 1, 1.5), to = Vector3.new(6, 3.4, 6), life = 0.42, spin = 2.5 }
local MIST = { from = 3, to = 13, life = 0.5, spin = 1.5 }
SwingWind.HITS = {
	light = {
		flash = { size = 2.4, life = 0.07 },
		burst = 6,
		arcs = ARCS,
	},
	punch = {
		flash = { size = 2, life = 0.06 },
		burst = 4,
		cone = { from = Vector3.new(0.6, 0.6, 0.8), to = Vector3.new(2, 2, 4), life = 0.2, spin = 8 },
		rings = { count = 1, size = 3, spacing = 2.2 },
		shake = 0.06,
	},
	chip = {
		flash = { size = 2, life = 0.06 },
		burst = 10,
		arcs = { count = 1, reach = 1.15, min = 3, life = 0.2, sweep = 30 },
		puffs = { count = 2, size = 2.6, radius = 0.6, at = "tip" },
		shake = 0.08,
	},
	rising = {
		flash = { size = 3, life = 0.08 },
		burst = 8,
		arcs = ARCS,
		cone = { from = Vector3.new(0.8, 0.8, 1), to = Vector3.new(2.6, 2.6, 5.5), life = 0.26, spin = 10 },
		shake = 0.18,
	},
	heavy = {
		flash = { size = 3.4, life = 0.08 },
		burst = 10,
		arcs = ARCS,
		shells = DOME,
		mist = MIST,
		ring = { size = 17, life = 0.55 },
		puffs = { count = 5, size = 4.5, radius = 4 },
		rocks = 6,
		shake = 0.32,
	},
	-- Coming down on the ground from the air: the heavy blow without arcs
	-- (the blade only drops, there is no swing plane).
	slam = {
		flash = { size = 3.4, life = 0.08 },
		burst = 10,
		shells = DOME,
		mist = MIST,
		ring = { size = 17, life = 0.55 },
		puffs = { count = 5, size = 4.5, radius = 4 },
		rocks = 6,
		shake = 0.32,
	},
}

-- Thrown rocks: speed out and up (studs a second), size (studs), seconds.
SwingWind.ROCK = { out = { 8, 16 }, up = { 16, 26 }, size = { 0.35, 0.7 }, life = 0.9 }

-- How far from the swinger a hit still shakes the camera (studs).
SwingWind.SHAKE_REACH = 60

SwingWind.clips = {
	KnifeSlash1 = { blade = "knife", hits = { { 0.13, "light" } } },
	KnifeSlash2 = { blade = "knife", hits = { { 0.13, "light" } } },
	-- The finisher's second hit plunges straight down: no swing plane, so a slam.
	KnifeSlash3 = { blade = "knife", hits = { { 0.27, "light" }, { 0.5, "slam" } } },
	KnifeAirStab = { blade = "knife", hits = { { 0.17, "light" } }, land = "slam" },
	Jab = { blade = "fist", hand = "Left", hits = { { 0.08, "punch" } } },
	Cross = { blade = "fist", hand = "Right", hits = { { 0.12, "punch" } } },
	Uppercut = { blade = "fist", hand = "Right", hits = { { 0.2, "rising" } } },
	PickSwing = { blade = "pick", hits = { { 0.6, "chip" } } },
	PickSwingSide = { blade = "pick", hits = { { 0.32, "chip" } } },
	PickPowerSwing = { blade = "pick", hits = { { 1, "heavy" }, { 1.6, "heavy" } } },
} :: { [string]: Clip }

return SwingWind
