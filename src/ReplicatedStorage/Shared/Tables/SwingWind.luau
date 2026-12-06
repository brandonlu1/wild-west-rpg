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
	       cut     a blade swept across: crescents in the swing's plane,
	               sweeping on the way it moved, echoes trailing as its wake
	       spin    the body turning round with the blade out: crescents, and a
	               swirl at blade height turning the same way as the body
	       thrust  a punch or a stab straight ahead: a cone of straight streaks
	               and rings travelling out along it
	       rise    a blow upward: crescents in the upright plane, a cone up
	       bite    a pick biting rock: small crescents, dust thrown back out of
	               the bite (against the swing, and up)
	       plunge  a blade driven into the ground: no swing plane, so the
	               air and dust are squeezed out along the ground (rule 7)
	       landing the whole body coming down: a bigger plunge
	       chop    a cut that ends in the ground: a cut, then a plunge
	  4. Ground pieces sit on the ground under the point that hit it; dust and
	     rocks only ever move away from that point.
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

	clips[name]  (names as in Tables.TestKit)
	  blade   which blade pushes the air: a prop in Tables.TestKit.props, or
	          "fist" (the swing hand's knuckles)
	  hand    "Right" or "Left": the fist that swings (fists only)
	  hits    { { seconds into the clip, kind } }: kind is a key of HITS
	  land    the kind played when the clip ends on landing (air moves)

	The hit times are the clips' own (Movement.Config.Library notes).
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

-- The swing turns round this point: the swinger's root, raised to the chest.
SwingWind.CHEST = 1.0

-- Tip positions kept to measure the swing's way (frames).
SwingWind.HISTORY = 4

SwingWind.FROST = {
	core = Color3.fromRGB(255, 255, 255),
	rim = Color3.fromRGB(90, 170, 255), -- the icy rim round the slash's blade
}

-- What the pieces are made of. The slash (Arc, Strands, ArcGlow) is plain
-- SmoothPlastic, lit by the world like any part, so it does not glow (user,
-- 2026-12-05: "make the slash not have a light value, so it doesnt glow");
-- dust is plain too; the rest of the wind stays Neon.
SwingWind.MATERIAL = {
	slash = Enum.Material.SmoothPlastic,
	dust = Enum.Material.SmoothPlastic,
	wind = Enum.Material.Neon,
}

SwingWind.SHELL = Color3.fromRGB(236, 246, 255)

-- How see-through each piece starts. The Neon wind strokes stay faint: any
-- more and they bloom into a white blob on bright sand (tried 2026-12-05).
-- The slash does not glow, so it can be nearly solid.
SwingWind.LOOK = {
	arc = 0.15, -- the slash's blade; the strands carry its edge
	strands = 0,
	glow = 0.55, -- the icy rim round the blade (ArcGlow; no longer a glow)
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
--   arcs    crescents in the swing plane: how many (each further out, a beat
--           later and turned back: the wake), reach (radius over the tip's
--           distance from the chest), at least `min` studs, seconds, sweep
--           (degrees they turn on, the way the blade went)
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
--   ring    torn shock ring flat on the ground: size, seconds
--   cracks  the cracked mark left on the ground: size (studs across), how
--           long it stays, how long it then takes to go (seconds)
--   rocks   rocks thrown out of the ground, low: count
--   shake   camera trauma (Feel.CameraShake)
local ARCS = { count = 3, reach = 1.3, min = 3, life = 0.4, sweep = 40 }
-- Radius 6 at most: bigger, and a dome round a hit a few studs ahead
-- swallows the camera (seen 2026-12-05 as giant white walls).
local PLUNGE = {
	crown = { from = Vector3.new(1, 0.8, 1), to = Vector3.new(3.4, 2.6, 3.4), life = 0.55 },
	roll = { count = 9, radius = 1.2, size = { 1.4, 2.8 }, speed = { 12, 18 }, life = 0.7 },
	rays = { from = 1.5, to = 9, life = 0.4 },
	ring = { size = 12, life = 0.55 },
	cracks = { size = 5, stay = 1.2, fade = 0.5 },
	rocks = 4,
	shake = 0.26,
}
local LANDING = {
	crown = { from = Vector3.new(1.6, 1.1, 1.6), to = Vector3.new(5.4, 3.6, 5.4), life = 0.6 },
	roll = { count = 10, radius = 2.4, size = { 2, 3.6 }, speed = { 14, 22 }, life = 0.8 },
	rays = { from = 2, to = 12, life = 0.45 },
	ring = { size = 16, life = 0.6 },
	cracks = { size = 7, stay = 1.4, fade = 0.6 },
	rocks = 6,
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
	cut = { arcs = ARCS },
	spin = { arcs = ARCS, swirl = { from = 2.5, to = 7, life = 0.45, turn = 6 } },
	thrust = {
		jet = { from = Vector3.new(0.6, 0.6, 0.8), to = Vector3.new(2, 2, 4.5), life = 0.3 },
		rings = { count = 2, size = 3, spacing = 1.6, every = 0.05 },
		shake = 0.06,
	},
	rise = {
		arcs = ARCS,
		jet = { from = Vector3.new(0.8, 0.8, 1), to = Vector3.new(2.6, 2.6, 5.5), life = 0.35 },
		shake = 0.18,
	},
	bite = {
		arcs = { count = 2, reach = 1.15, min = 3, life = 0.3, sweep = 30 },
		kickup = { count = 3, size = 2.4, distance = 1.4 },
		shake = 0.08,
	},
	plunge = PLUNGE,
	landing = LANDING,
	chop = with(PLUNGE, { arcs = ARCS }),
}

-- Thrown rocks: speed out and up (studs a second; low arcs, rule 7), size
-- (studs), seconds.
SwingWind.ROCK = { out = { 10, 18 }, up = { 7, 12 }, size = { 0.35, 0.7 }, life = 0.8 }

-- How far from the swinger a hit still shakes the camera (studs).
SwingWind.SHAKE_REACH = 60

SwingWind.clips = {
	KnifeSlash1 = { blade = "knife", hits = { { 0.13, "cut" } } }, -- swept flat across
	KnifeSlash2 = { blade = "knife", hits = { { 0.13, "cut" } } }, -- rising backhand
	-- The finisher: a jumping full spin with the arm out, then the knife
	-- driven straight down into the ground.
	KnifeSlash3 = { blade = "knife", hits = { { 0.27, "spin" }, { 0.5, "plunge" } } },
	-- Plunged straight down below the feet in the air, then the landing.
	KnifeAirStab = { blade = "knife", hits = { { 0.17, "thrust" } }, land = "landing" },
	Jab = { blade = "fist", hand = "Left", hits = { { 0.08, "thrust" } } },
	Cross = { blade = "fist", hand = "Right", hits = { { 0.12, "thrust" } } },
	Uppercut = { blade = "fist", hand = "Right", hits = { { 0.2, "rise" } } },
	PickSwing = { blade = "pick", hits = { { 0.6, "bite" } } }, -- cut down on a diagonal into the rock
	PickSwingSide = { blade = "pick", hits = { { 0.32, "bite" } } }, -- whipped round flat into the rock face
	PickPowerSwing = { blade = "pick", hits = { { 1, "chop" }, { 1.6, "chop" } } }, -- two deep overhead hits
} :: { [string]: Clip }

return SwingWind
