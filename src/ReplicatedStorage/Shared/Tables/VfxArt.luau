--!strict
--[[
	VfxArt: the drawn effect textures, as asset ids.

	Made 2026-11-30: the user asked for the effect pictures in one Higgsfield
	image (Z Image), to put into the game. The sheet is art/vfx/source_sheet.png;
	tools/vfx/cut_sheet.ps1 keys out its green background and cuts it into the
	PNGs beside it, which were uploaded as Image assets under the owner
	account (3976431761). To change one: edit or re-cut the PNG, upload it as a
	new Image asset and swap its id here.

	Square ones are for billboards and particles. The long ones (muzzleBlast,
	dustTrail, slashStreak) are for beams and are stored standing up: a Beam
	lays its texture transposed, the image's top at Attachment0 and its height
	running along the beam (checked in Studio 2026-11-30; the first, lying-down
	uploads showed as a little tent). ASPECT is each one's length along the
	beam over its width across it.
]]

local VfxArt = {
	-- NOT USED: the orange anime flipbooks (2026-12-01, with ink outlines),
	-- drawn by tools/vfx/draw_hit_art.ps1. The user didn't like them; hits
	-- and muzzle flashes are now white cuts drawn with Beams in ShotArt.
	-- Sheets are 2x2 drawings (SHEET).
	impactSheet = "rbxassetid://97342624820680", -- hit burst: star, spikes split, shards + ring, slivers
	muzzleStarSheet = "rbxassetid://130304217383504", -- muzzle star: big, turned, shards, last spark
	muzzleFlame = "rbxassetid://77127149735515", -- flame along the barrel, barrel end at the top
	-- NOT USED by ShotArt either: the first, Higgsfield-drawn set (2026-11-30).
	muzzleStar = "rbxassetid://86586136597282", -- four-point star, white-hot core
	muzzleBlast = "rbxassetid://92743485500750", -- flame cone, barrel end at the top
	impactBurst = "rbxassetid://119721880323166", -- yellow starburst
	shockRing = "rbxassetid://129150158871149", -- broken white ring
	smokePuff = "rbxassetid://130277841866301", -- cream cloud, grey cel shadow. NOT USED since 2026-12-06: smoke and dust are VfxArt.SMOKE
	dustTrail = "rbxassetid://81065038670149", -- dust cloud at the top, its tail below (not used yet)
	slashStreak = "rbxassetid://104768307102288", -- thin curved swoosh, start at the top (not used yet)
}

-- Effect meshes: Model assets (owner account) that ArtService loads on the
-- server into ReplicatedStorage.Art.<key>, a Folder of MeshParts.
VfxArt.MODELS = {
	-- The Dust Devil dome's 34 circular wind whirls (2026-12-01), made by
	-- tools/vfx/dust_devil_dome.py; where each sits and how it moves is
	-- Shared.Tables.DustDevilDome. New shapes = upload the glb again.
	-- (97027949361423 is the first, slanted-strand version, no longer used.)
	dustDevilDome = 119920006575909,
	-- Deadeye's beam pieces and sniper rifle (2026-12-01), tools/vfx/deadeye_beam.py; Shared.Tables.DeadeyeArtTable.
	deadeye = 107811242428553,
	-- Deadeye's glass shield, one bevelled hexagon panel facing +Y, 2 studs
	-- across its corners (tools/vfx/deadeye_shield.py); cloned six times.
	deadeyeShield = 79617556892562,
	-- Deadeye's 3D beam pieces (2026-12-01, tools/vfx/deadeye_meshes.py):
	-- Tube0..2, Burst0..3, Crescent0..1, Filament0..2; BrandController.DeadeyeArt.
	deadeyeMeshes = 81434135888588,
	-- The snakes' venom spit (2026-12-02, tools/vfx/venom.py): Blob, Drop
	-- (long axis Z, tail toward +Z), Splash (sprays toward -Z), Splat. Mesh
	-- vertex colours: leave the parts white. Drawn by SnakeRenderer.Look.
	-- v2 anime (flat cel bands, painted gleams, pointed spikes, a starburst
	-- puddle); v1 139369746712749 was smooth-shaded.
	venom = 78803190830624,
	-- The Mother Scorpion's boulders (2026-12-02, tools/vfx/boulder.py):
	-- Boulder1, Boulder2, Rock1-3 (shatter chunks), SandMound (round a
	-- boulder breaking out of the sand). Vertex colours: leave them white.
	-- Shared.Monsters.Boulder and ScorpionRenderer.RockArt.
	boulder = 104366190093657,
	-- The Judge fight's effects (2026-12-02, tools/vfx/judge_fx.py): Wave
	-- (the shock wall to jump), Disc (a warning disc), Crater and Cracks
	-- (where he lands), Shade (False Witness), Note (off the fiddle), Gust
	-- and Whirl (wind: the leap's coil, launch and landing, the stomp).
	-- Vertex colours: Wave, Disc, Note, Gust and Whirl are white and grey for
	-- a tint; leave the others white. Boxes: Shared.Tables.JudgeFxMesh.
	judgeFx = 136560315224329, -- v3 2026-12-03 adds Gust and Whirl (71594152954671 before)
}

-- Flat cel flipbooks, first drawn for the 2026-12-01 Legendaries
-- (tools/vfx/draw_legendary_textures.py; skills vfx-draw-layered-textures +
-- vfx-anime-look) and now stacked by BrandController.LegendFx for the Judge
-- fight. Uploaded as Decals under the owner account; these are the Decals'
-- IMAGE ids (what a ParticleEmitter, Beam or Decal texture takes). White
-- layers are tinted in game; all are 4x4 flipbooks (Grid4x4, 16 frames).
VfxArt.LEGENDARY = {
	-- puffBody/Shade/Light: NOT USED since 2026-12-06 (LegendFx.puff draws VfxArt.SMOKE now)
	puffBody = "rbxassetid://111268249503476", -- a cloud: the whole lumpy shape (decal 125127302708975)
	puffShade = "rbxassetid://80109570796937", -- its dark side (lit from the upper left)
	puffLight = "rbxassetid://86545824488734", -- its bright side
	burstBody = "rbxassetid://111589266667882", -- a hit burst, spikes splitting into shards
	burstCore = "rbxassetid://86250585266390", -- its hot middle, gone halfway
	ring = "rbxassetid://76264053455531", -- a torn shock ring, widening and thinning
}

-- The realistic Deadeye's soft textures (2026-12-01, tools/vfx/draw_beam_textures.ps1):
-- white with soft alpha, tinted by the Beam or billboard. Beam ones are stored
-- with X across the beam and Y along it (a Beam lays its texture transposed).
-- In a table of their own, so ShotArt.preload leaves them to DeadeyeArt.
-- Deadeye's gold beam (2026-12-01, the look the user picked), drawn by
-- tools/vfx/draw_deadeye_gold.py: crisp edges, the colour ramp baked in
-- (white-hot -> warm -> gold -> ember), so tint them white. Beam textures are
-- stored with X across the beam and Y along it.
-- NOT USED: a gradient strip for Deadeye's crescents and filaments
-- (tools/vfx/deadeye_meshes.py). Roblox doesn't let a textured part glow, so
-- they are nested Neon layers instead.
VfxArt.DEADEYE_RAMP = "rbxassetid://128079157349157"

-- coreA/B, bodyA/B and crescent are no longer used (the beam is 3D now);
-- burst is not either. teardrop and chunk are the sparks' and debris'.
VfxArt.DEADEYE_GOLD = {
	coreA = "rbxassetid://87684652739816",
	coreB = "rbxassetid://121698390514627",
	bodyA = "rbxassetid://110909914628397",
	bodyB = "rbxassetid://77227732326510",
	crescent = "rbxassetid://109365434355570",
	burst = "rbxassetid://76952574574570", -- 2x2 sheet of 512 px drawings
	teardrop = "rbxassetid://71016173695878", -- head at the top
	chunk = "rbxassetid://119403142311805",
}

-- NOT USED: the "realistic" Deadeye's soft textures (replaced by DEADEYE_GOLD).
VfxArt.DEADEYE = {
	beamCore = "rbxassetid://138987596667314",
	beamHalo = "rbxassetid://93780864766903",
	glow = "rbxassetid://125717690709487",
	ring = "rbxassetid://73203076822481",
}

-- How the flipbook sheets are laid out: drawings `cell` pixels square,
-- `columns` across, read left to right, top to bottom.
VfxArt.SHEET = { cell = 512, columns = 2 }

VfxArt.ASPECT = {
	muzzleFlame = 640 / 256,
	muzzleBlast = 614 / 247,
	dustTrail = 794 / 307,
	slashStreak = 605 / 74,
}

-- The breakable rocks (2026-12-03, tools/terrain/breakables.py, Model "Breakable
-- Rocks"): ThrowRock (the Mother Scorpion's rock: colour + normal map, origin
-- at its centre of mass) with ThrowRock_P1..P8, and Boulder_P1..P12 (the
-- desert Boulder of art/rocks/Rocks.glb cut along its painted cracks; origin
-- on the ground). Each piece sits where the glb put it, measured from its
-- rock's origin. Colour maps: leave the parts white. Hull corners for the
-- falling pieces: Shared.Tables.BreakableHulls. Used by Shared.Monsters.Boulder
-- and ScorpionRenderer.RockBreak. Added apart from the MODELS list so branches
-- that add to that list merge without a conflict.
local laterModels = VfxArt.MODELS :: any
laterModels.breakables = 99562498043535
-- The swing wind (2026-12-05, tools/vfx/swing_wind.py, Model "Swing Wind VFX"):
-- Ribbon1..3 (airflow ribbons round a slash or a spin; the slash itself is
-- the drawn flipbook VfxArt.slash), Band1..3 and Band1..3Edge (a roll's 3D
-- wind: wide sheets and their bright edges) and Wake (a roll's speed lines on
-- the ground), both NOT USED since 2026-12-14 (the roll's air is
-- VfxArt.AIR.wisp), Crown (a plunge's or landing's dust crown, two-tone) and Rays
-- (streaks along the ground), Mist (a spin's swirl), Cone (a thrust's
-- straight streaks). White: the game tints them. Boxes:
-- Shared.Tables.SwingWindMesh. Spawned by Client WindController.Pieces for
-- the swings (TestKitController.SwingWind), under the wind rules in
-- Shared.Tables.SwingWind.
-- v7 2026-12-06 adds the wind bands (v6 76891829625123: airflow ribbons and
-- the wake replaced the thin strokes; v5 111143318469096 dropped Edge for the
-- drawn slash; v4 97948958001421 had the battleground lines; v3
-- 108827759445780 added Crown; v2 70466687510278; v1 140727348549323).
laterModels.swingWind = 107929628056654

-- The swing slash, drawn the YorusDevs way (2026-12-05,
-- tools/vfx/slash_flipbook.py): three white flipbook sheets the game tints
-- and stacks (rim at the back, core in front); layout in
-- Shared.Tables.SlashFlipbook. Image ids (v2, thicker rim; the Decal
-- uploads are 109922241429970, 94045464317943, 122534288458685).
VfxArt.slash = {
	rim = "rbxassetid://135832315659377",
	body = "rbxassetid://92388964519807",
	core = "rbxassetid://92301449359232",
}

-- Smoke and dust (2026-12-06, the user's pick "wisp" from
-- tools/vfx/smoke_flipbook.py; source art/vfx/smoke_wisp.png): a grey 4x4
-- flipbook (256 px cells) of a soft raymarched puff, tinted per preset.
-- Every puff in the game draws it (Client SmokeController.SmokeFx, presets
-- in Shared.Tables.Smoke). Uploaded as an Image asset; its Decal twin is
-- 87605817566481.
VfxArt.SMOKE = {
	wisp = "rbxassetid://128191077982219",
}

-- The roll's air (2026-12-14, tools/vfx/air_wisp_flipbook.py; source
-- art/vfx/air_wisp.png): a grey 4x4 flipbook (256 px cells) of soft,
-- see-through wind wisps, head at the top, tinted in game. Thrown by Client
-- WindController.RollWind, tuned in Shared.Tables.SwingWind.ROLL.air.
-- TODO: upload art/vfx/air_wisp.png as an Image asset (Studio, the owner
-- account) and put its image id here; until then rolls throw no air and
-- RollWind warns once at start.
VfxArt.AIR = {
	wisp = nil :: string?,
}

return VfxArt
