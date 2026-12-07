--[[
	territory.luau: builds the whole Meridian Territory as Roblox terrain
	(Studio, Edit mode).

	User 2026-12-03: "lets just build the entire map for now, make it pretty
	big, maybe 10 minutes on horse to go from one side to the other? ... make
	it look like the map document. ... a grass land area, and different
	biomes. maybe a mesa / rocky area too? + rocks spread through out? use
	roblox's terrain generator to help you."

	SIZE: 12,288 studs a side: the design doc's 3 x 3 regions at 4,096 each
	(twice the doc's 2,048). A horse averages about 22 studs/s on a long ride
	(gallop 28 until it tires about every 9 s, then trot 15; Shared/Mounts/
	Horse.luau), so about 9 minutes from one side to the other.

	LAYOUT: the doc's two map renders (design PDF page 3; memory
	wildwest-map-design). Positions are written in the renders' own pixels
	(1400 a side) so they can be checked against them: T(px, py) = the
	territory render (8.78 studs a px), L(px, py) = the launch-region render
	(2.93 studs a px).

	BIOMES (2026-12-04): seed-grown, not a 3x3 grid (see "biomes" below):
	pines, prairie, sagebrush, salt flats, red rock mesas, badlands, saguaro
	desert, granite highlands, and the malpais of the Dead Man's Zone round the
	crater; four dry ranges on the edges (Sawtooth Sierra north, Red Rock Range
	east, Ponderosa Ridges west, Sundown Cliffs south). No snow: the user wants
	only land the Old West had. The plan: claude.ai/artifact/3RNZizXW5B4ATNo86qUd4G.

	The map sits so the Dustwater already built is where the doc puts it, on
	the Sweetwater River at the west edge of the Salt Flats. Every town is a
	"town flat" (WorldMap.Towns, shaped by Shared/Util/TownGround): Dustwater
	level at y = 0 where it is built, the rest fitted to the land by
	tools/terrain/town_sites.py. Shared places (the Dead Man's Zone, the towns,
	Hollow Mesa and its cave) come from Shared/Tables/WorldMap, which this tool
	requires, so sync it (and TownGround) first.

	HOW: like Roblox's own terrain generator: a noise height field per biome,
	blended at the borders, landforms stamped on top (mesas, the crater, the
	canyon, salt flats, dunes, the nest pit, town flats, roads), rivers and
	lakes carved last, written 256 studs at a time with WriteVoxels. The
	terrain is a shell: each chunk is solid from a little below its lowest
	point up to the surface, nothing deeper (less memory; nothing sees under).

	RUN: paste the whole file into execute_luau (Edit). It starts a background
	job and returns at once (or drive it in steps, below); workspace attribute TerritoryProgress goes 0 to 1
	and TerritoryReport holds the summary. Running again clears the terrain
	first. At the end the old grey Baseplate is hidden (kept, so nothing that
	names it breaks).

	Two other modes, set before running the file:
	  _G.TerritoryProps = true   rocks, plants and trees over the built
	                             terrain (see "props" below; same attributes)
	  _G.TerritoryPreview = 128  writes nothing, returns a top-down sample for
	                             territory_preview.py (picture beside the doc)
	  _G.TerritoryStep = { first = k, count = n, clear = bool }
	                             builds chunks k .. k + n - 1 (row by row, 0
	                             based) right away and returns; clear wipes the
	                             terrain first. For a driver outside Studio:
	                             Edit-mode background threads can stall while
	                             Studio is in the background.

	Timberline's trees are cottonwood groves for now: the cottonwood is about
	4,400 triangles, too heavy for a real forest; a light pine is the next
	asset for it.
]]

local Terrain = workspace.Terrain

-- _G.TerritoryNoYield: run straight through without task.wait, for a driver
-- calling from outside (Edit-mode threads that yield may never resume)
local NO_YIELD = _G.TerritoryNoYield == true
_G.TerritoryNoYield = nil
local function breathe()
	if not NO_YIELD then
		task.wait()
	end
end

-- Studio caches require() per session; a clone reads an edited WorldMap fresh
local function freshRequire(module)
	local sandbox = Instance.new("Folder")
	sandbox.Name = "TerritorySandbox"
	local copy = module:Clone()
	copy.Parent = sandbox
	sandbox.Parent = game:GetService("ServerStorage")
	local ok, result = pcall(require, copy)
	sandbox:Destroy()
	assert(ok, result)
	return result
end
local WorldMap = freshRequire(game:GetService("ReplicatedStorage").Shared.Tables.WorldMap)
local TownGround = freshRequire(game:GetService("ReplicatedStorage").Shared.Util.TownGround)
-- The region this place is (Workspace attribute MapRegion, a WorldMap.Regions key): only it and
-- WorldMap.REGION_MARGIN studs past its border are built and propped; unset, the whole map.
local MAP_REGION = workspace:GetAttribute("MapRegion")
assert(MAP_REGION == nil or WorldMap.Regions[MAP_REGION], "Workspace MapRegion names no WorldMap.Regions entry: " .. tostring(MAP_REGION))
local function inMapRegion(x: number, z: number, reach: number?): boolean
	return MAP_REGION == nil or WorldMap.outsideRegion(MAP_REGION, x, z) <= WorldMap.REGION_MARGIN + (reach or 0)
end

local SIZE = 12288
local CX, CZ = 1380, -692 -- the map's middle (the launch region's middle)
local X0, Z0 = CX - SIZE / 2, CZ - SIZE / 2
local VOX = 4
local CHUNK = 64 -- voxels a side: 256 studs
local NCH = SIZE / (VOX * CHUNK)
local TPX = SIZE / 1400
local LPX = 4096 / 1400

local function T(px, py)
	return { CX + (px - 700) * TPX, CZ + (py - 700) * TPX }
end
local function L(px, py)
	return { CX + (px - 700) * LPX, CZ + (py - 700) * LPX }
end

-- ---------------------------------------------------------------- materials
local M = Enum.Material
local SAND, SANDSTONE, LIMESTONE, GROUND = M.Sand, M.Sandstone, M.Limestone, M.Ground
local GRASS, LEAFY, ROCK, SLATE, BASALT = M.Grass, M.LeafyGrass, M.Rock, M.Slate, M.Basalt
local SALT, MUD, SNOW, WATER, AIR = M.Salt, M.Mud, M.Snow, M.Water, M.Air
-- roads: built-in materials nothing else in the place uses, painted by apply_ground_textures.luau
local DIRT_ROAD, HARDPAN = M.Pavement, M.Asphalt
local STRATA = "strata" -- a sub-surface "material": banded rock by height

-- painted desert palette (sRGB), matched to the rocks (rocklib.py: SAND, SIDE_*, TOP)
local COLOURS = {
	[SAND] = { 226, 194, 138 },
	[SANDSTONE] = { 190, 106, 68 },
	[LIMESTONE] = { 228, 190, 140 },
	[GROUND] = { 176, 140, 100 }, -- 148, 112, 76 read as dark blotches on the sand (2026-12-03)
	[GRASS] = { 150, 158, 80 },
	[LEAFY] = { 106, 134, 62 },
	[ROCK] = { 128, 117, 106 },
	[SLATE] = { 94, 90, 92 },
	[BASALT] = { 46, 42, 48 }, -- near-black lava rock (the malpais, the crater floor)
	[SALT] = { 238, 233, 220 },
	[MUD] = { 108, 88, 66 },
	[SNOW] = { 236, 242, 248 },
}
local WATER_COLOUR = Color3.fromRGB(64, 116, 124)

local BANDS = { SANDSTONE, SANDSTONE, LIMESTONE, SANDSTONE, GROUND, SANDSTONE }
local function strata(y, wob)
	local k = math.floor((y + wob) / 11) % #BANDS
	return BANDS[k + 1]
end

-- ---------------------------------------------------------------- noise
local noise = math.noise
local function fbm(x, z, scale, oct, seed)
	local sum, amp, f, norm = 0, 1, 1 / scale, 0
	for i = 1, oct do
		sum += noise(x * f, z * f, seed + i * 7.31) * amp
		norm += amp
		amp *= 0.5
		f *= 2.03
	end
	return sum / norm
end
local function ridged(x, z, scale, oct, seed)
	local sum, amp, f, norm = 0, 1, 1 / scale, 0
	for i = 1, oct do
		local n = 1 - math.abs(noise(x * f, z * f, seed + i * 3.77) * 1.7)
		if n < 0 then
			n = 0
		end
		sum += n * n * amp
		norm += amp
		amp *= 0.5
		f *= 2.1
	end
	return sum / norm
end
local function ss(e0, e1, x)
	local t = (x - e0) / (e1 - e0)
	if t <= 0 then
		return 0
	elseif t >= 1 then
		return 1
	end
	return t * t * (3 - 2 * t)
end
local function lerp(a, b, t)
	return a + (b - a) * t
end
local function floor4(v)
	return math.floor(v / 4) * 4
end
local function terrace(h, step, sharp)
	local q = h / step
	local base = math.floor(q)
	return (base + ss(1 - sharp, 1, q - base)) * step
end

-- what the current chunk can touch (cullFor sets it; ALL, below, covers the whole map)
local F
-- sample() sets it: ground() leaves the towns' ground natural (homes keep their pads)
local TOWNS_NATURAL = false

-- ---------------------------------------------------------------- biomes
-- User, 2026-12-04: "lets make the map biomes more dynamic instead of a 3x3
-- grid" and "i want to only have landscape that was in the wild west" (so no
-- snow). Biomes grow from seed points as a weighted Voronoi: each seed claims
-- ground in proportion to its size and noise bends every border, so patches
-- come in many shapes and sizes and interlock. Heights blend over a wide band
-- (BLEND_H), the top material over a narrow, dithered one (DITHER). Four dry
-- ranges stand on the edges, and the malpais of the Dead Man's Zone
-- (WorldMap) lies round the crater.
local PINES, PRAIRIE, SAGE, SALTLAND, MESA, BADLANDS, SAGUARO, GRANITE, MALPAIS = 1, 2, 3, 4, 5, 6, 7, 8, 9
local SIERRA, REDROCK, RIDGES, CLIFFS = 10, 11, 12, 13 -- the edge ranges: north, east, west, south
-- the open desert round the dunes: no sage, but boulders, spires, cactus stands and Joshua trees (user,
-- 2026-12-06: "make two different deserts, one where sage bush grow and one without"; "I would like to
-- have like rocks, boulders, cactus, Joshua tree, etc in the open desert"); SAGE is the one with sage
local SANDS = 14

-- plan px, biome, size; the plan page's mock (wild-west-rpg-tools/biomes.py) uses the same list
local SEED_PLAN = {
	{ 230, 270, PINES, 1.25 }, { 420, 190, PINES, 0.8 }, { 1110, 230, PINES, 0.75 }, { 1230, 430, PINES, 0.55 },
	{ 1235, 905, PINES, 0.32 }, { 1010, 1180, PINES, 0.22 }, -- pine islands on desert high ground
	{ 230, 650, PRAIRIE, 1.3 }, { 330, 880, PRAIRIE, 0.95 }, { 1060, 760, PRAIRIE, 0.85 }, { 1230, 640, PRAIRIE, 0.65 },
	{ 560, 660, SAGE, 1.0 }, { 600, 930, SAGE, 0.85 }, { 470, 1040, SAGE, 0.7 }, { 560, 400, SAGE, 0.75 },
	{ 1150, 860, SANDS, 0.7 }, { 940, 1000, SANDS, 0.6 }, { 330, 420, SAGE, 0.35 }, { 1180, 560, SAGE, 0.3 },
	{ 760, 790, SALTLAND, 0.95 }, { 880, 860, SALTLAND, 0.55 },
	{ 700, 1060, MESA, 1.0 }, { 860, 1140, MESA, 0.8 }, { 1270, 1180, MESA, 0.85 }, { 440, 580, MESA, 0.3 },
	{ 200, 1150, BADLANDS, 1.2 }, { 660, 210, BADLANDS, 0.8 }, { 380, 1210, BADLANDS, 0.55 },
	{ 1100, 1000, SAGUARO, 1.05 }, { 1170, 1260, SAGUARO, 0.8 }, { 980, 1260, SAGUARO, 0.7 }, { 980, 860, SAGUARO, 0.3 },
	{ 1250, 160, GRANITE, 1.0 }, { 990, 120, GRANITE, 0.65 },
}
local SEEDS = {}
for _, s in SEED_PLAN do
	local p = T(s[1], s[2])
	table.insert(SEEDS, { x = p[1], z = p[2], b = s[3], w = s[4], id = #SEEDS + 1 })
end
-- math.noise swings about a third of its nominal range, so the amplitudes are large
local WARP = { { 1400, 2985, 3 }, { 950, 965, 2 }, { 260, 307, 2 } } -- amplitude, scale, octaves (studs)
local WARP_REACH = 2650 -- the most the warp can move a point, rounded up
local BLEND_H = 180 -- studs: how far heights blend across a border
local DITHER = 60 -- studs: how far materials interleave across a border
-- Border noise: each of the few nearest seeds gets its own noise added to its
-- distance, so every border wiggles on its own; the big warp alone leaves the
-- border between two like-sized seeds nearly straight (probed 2026-12-04).
local NEAREST = 4 -- seeds that can own or blend into a spot
local BORDER = 1400 -- studs of border wobble before math.noise's damping
local BORDER_SCALE = 650

local HEIGHT = {
	[PINES] = function(x, z)
		return 70 + 80 * fbm(x, z, 1100, 3, 11) + 30 * fbm(x, z, 380, 2, 12)
	end,
	[PRAIRIE] = function(x, z)
		return 14 + 24 * fbm(x, z, 1500, 3, 41) + 8 * fbm(x, z, 420, 2, 42)
	end,
	[SAGE] = function(x, z)
		return 12 + 22 * fbm(x, z, 1300, 3, 61) + 7 * fbm(x, z, 400, 2, 62)
	end,
	[SANDS] = function(x, z) -- long, low sand swells
		return 8 + 14 * fbm(x, z, 1700, 3, 121) + 5 * fbm(x, z, 560, 2, 122)
	end,
	[SALTLAND] = function(x, z)
		return 2 + 2 * fbm(x, z, 900, 2, 51)
	end,
	[MESA] = function(x, z)
		local tables = fbm(x, z, 1230, 2, 102) -- where the flat-topped tables stand
		return 20 + 14 * fbm(x, z, 1000, 3, 101) + 85 * ss(0.17, 0.22, tables)
	end,
	[BADLANDS] = function(x, z)
		local h = 36 + 70 * fbm(x, z, 900, 3, 71)
		local hp = noise(x / 38, z / 38, 7.7) -- hoodoo pillars
		if hp > 0.36 then
			h += (hp - 0.36) * 230
		end
		return terrace(h, 14, 0.3)
	end,
	[SAGUARO] = function(x, z)
		return 9 + 12 * fbm(x, z, 1300, 3, 91) + 5 * fbm(x, z, 400, 2, 92) + 60 * ss(0.40, 0.45, fbm(x, z, 1050, 2, 93))
	end,
	[GRANITE] = function(x, z)
		return 110 + 360 * ridged(x, z, 1500, 5, 31) + 30 * fbm(x, z, 260, 2, 32)
	end,
	[MALPAIS] = function(x, z)
		-- lava flows: lobes ending in low steps, sharp pressure ridges, broken
		-- crust (seen flat and dull from the trail, 2026-12-04)
		local flows = terrace(26 + 22 * fbm(x, z, 650, 3, 111), 7, 0.55)
		local ridges = 30 * ridged(x, z, 220, 3, 112) ^ 1.6
		return flows + ridges + 4 * noise(x / 18, z / 18, 113)
	end,
}
-- top, sub (under the top two voxels), cliff (steep faces)
local MATS = {
	[PINES] = { LEAFY, GROUND, ROCK },
	[PRAIRIE] = { GRASS, GROUND, GROUND },
	[SAGE] = { SAND, GROUND, STRATA },
	[SANDS] = { SAND, SAND, STRATA },
	[SALTLAND] = { SALT, SAND, SANDSTONE },
	[MESA] = { SAND, STRATA, STRATA },
	[BADLANDS] = { SAND, STRATA, STRATA },
	[SAGUARO] = { SAND, STRATA, STRATA },
	[GRANITE] = { ROCK, ROCK, SLATE },
	[MALPAIS] = { BASALT, BASALT, BASALT },
	[SIERRA] = { ROCK, ROCK, SLATE },
	[REDROCK] = { SANDSTONE, STRATA, STRATA },
	[RIDGES] = { LEAFY, GROUND, ROCK },
	[CLIFFS] = { SAND, STRATA, STRATA },
}

-- The edge ranges (the plan page draws the same shapes): how far each reaches
-- in from its side in plan px, by position t along the side (0 to 1); how
-- tall it stands; how sharp its inner foot is (the south is a cliff wall).
local EDGES = {
	-- 220, not 420: the granite peaks (WorldMap.Peaks, 370 to 475 studs) make the Sierra's skyline,
	-- the voxel range only the foothills behind them (2026-12-06)
	{ b = SIERRA, tall = 220, sharp = 0.7, depth = function(t)
		return 110 + 120 * math.max(0, (t - 0.72) / 0.28)
	end },
	-- Red Rock and Ponderosa lowered too: their kit peaks make the skyline (2026-12-06)
	{ b = REDROCK, tall = 200, sharp = 0.7, depth = function(t)
		return 105 + 120 * math.max(0, (0.28 - t) / 0.28)
	end },
	{ b = RIDGES, tall = 180, sharp = 0.7, depth = function()
		return 100
	end },
	-- the Sundown wall: as tall as the kit's cliffs (WorldMap.CliffLines.Sundown stands them at the
	-- foot) and steep, so it rises inside their back mass instead of showing above them
	{ b = CLIFFS, tall = 120, sharp = 0.08, depth = function(t)
		return 55 + 45 * t
	end },
}
-- the strongest side's weight (0 outside, 1 deep in) and its index
local function edgeWeight(x, z)
	local u, v = (x - X0) / SIZE, (z - Z0) / SIZE
	local along = { { v, u }, { 1 - u, v }, { u, v }, { 1 - v, u } } -- share of the map in from the side, position along it
	local best, bi = 0, 1
	for i, e in EDGES do
		local d, t = along[i][1] * 1400, along[i][2]
		local D = e.depth(t) + 16 * math.sin(t * 23 + (i - 1) * 1.7) + 9 * math.sin(t * 57 + (i - 1) * 3.1)
		local w = ss(D, D * (1 - e.sharp), d)
		if w > best then
			best, bi = w, i
		end
	end
	return best, bi
end

-- How much of a granite peak's footprint (x, z) is in: 1 well inside (PEAK_BASE[1] of its half
-- size), 0 past PEAK_BASE[2]. The Sierra's lift is kept off it, so the peak stands on the plains.
local PEAK_BASE = { 0.85, 1.3 }
local function peakBase(x, z)
	local most = 0
	for _, peak in WorldMap.Peaks do
		local half = WorldMap.PeakVersion.half * peak.scale
		local d = math.sqrt((x - peak.x) ^ 2 + (z - peak.z) ^ 2)
		if d < half * PEAK_BASE[2] then
			most = math.max(most, ss(half * PEAK_BASE[2], half * PEAK_BASE[1], d))
		end
	end
	return most
end

local function warped(x, z)
	local wx, wz = x, z
	for i, w in WARP do
		wx += w[1] * fbm(x, z, w[2], w[3], 200 + i * 10)
		wz += w[1] * fbm(x, z, w[2], w[3], 300 + i * 10)
	end
	return wx, wz
end

-- the blended height and the biome that owns the spot
local function biome(x, z)
	local wx, wz = warped(x, z)
	local seeds = F.seeds or SEEDS
	-- the NEAREST seeds by weighted distance, closest first
	local near, nearD = {}, {}
	for _, sd in seeds do
		local d = math.sqrt((wx - sd.x) ^ 2 + (wz - sd.z) ^ 2) / sd.w
		if #near < NEAREST or d < nearD[#near] then
			local k = math.min(#near + 1, NEAREST)
			while k > 1 and nearD[k - 1] > d do
				near[k], nearD[k] = near[k - 1], nearD[k - 1]
				k -= 1
			end
			near[k], nearD[k] = sd, d
		end
	end
	local nearest = math.huge
	for k, sd in near do
		nearD[k] += BORDER * fbm(x, z, BORDER_SCALE, 3, sd.id * 13.7) / sd.w
		nearest = math.min(nearest, nearD[k])
	end
	local weightOf, total = {}, 0
	local best, bestD = SAGE, math.huge
	for k, sd in near do
		local over = (nearD[k] - nearest) * sd.w -- roughly studs past the border
		if over < BLEND_H * 3 then
			local w = math.exp(-over / BLEND_H)
			weightOf[sd.b] = (weightOf[sd.b] or 0) + w
			total += w
		end
		local dithered = nearD[k] + DITHER * noise(x / 70, z / 70, sd.b * 9.1) / sd.w
		if dithered < bestD then
			bestD, best = dithered, sd.b
		end
	end
	local h = 0
	for b, w in weightOf do
		h += w / total * HEIGHT[b](x, z)
	end

	-- the malpais round the crater
	local zq = WorldMap.deadMansDepth(x, z)
	if zq < 1.15 then
		h = lerp(h, HEIGHT[MALPAIS](x, z), ss(1.15, 0.95, zq))
		if zq < 1 + 0.04 * noise(x / 60, z / 60, 31.7) then
			best = MALPAIS
		end
	end

	-- the edge ranges (the rivers cut gorges through them)
	local e, side = edgeWeight(x, z)
	if e > 0 then
		local range = EDGES[side]
		local lift
		if range.b == CLIFFS then
			lift = range.tall * e * (0.85 + 0.3 * fbm(x, z, 600, 2, 130))
			lift = terrace(lift, 22, 0.35)
		else
			-- big ridges, then spurs and gullies that grow stronger deeper in, so a
			-- slope reads as a mountain from the trail, not a smooth hump
			local rugged = 0.45 + 0.65 * ridged(x, z, 1100, 3, 120 + side)
				+ e * (0.35 * ridged(x, z, 340, 3, 140 + side) + 0.12 * ridged(x, z, 120, 2, 160 + side))
			lift = range.tall * e ^ 1.25 * rugged
			if range.b == SIERRA then
				lift *= 0.75 + 0.5 * ridged(x, z, 520, 2, 170) ^ 1.5 -- sharper granite crests
			elseif range.b == REDROCK then
				lift = terrace(lift, 26, 0.5) -- red rock steps up in ledges
			end
			lift *= 1 - peakBase(x, z) -- a peak stands on the plains, its back in the range
		end
		h += lift
		if e > 0.3 + 0.12 * noise(x / 80, z / 80, 33.3) then
			best = range.b
		end
	end
	return h, best
end

-- ---------------------------------------------------------------- landforms
-- Town flats (user, 2026-12-06: towns lie on the land, not on platforms; "as long as its flat and
-- looks natural"). Each town's ground is its fitted level (TownGround.levelAt) inside its wandering
-- edge, eased back into the land: slowly where it raised the ground, so no bank looks built; sooner
-- where it cut into rising land, so a hill still rises close to town.
local TOWNS = {}
for _, town in WorldMap.Towns do
	table.insert(TOWNS, town)
end
local TOWN_FILL_BLEND = 400 -- studs from the edge back to the land where the town raised it
local TOWN_CUT_BLEND = 160 -- ... and where it cut into rising land
local TOWN_WORN_IN = 100 -- an unbuilt town's worn ground: solid this far inside its edge ...
local TOWN_WORN_OUT = 40 -- ... thinning out in patches to this far outside
local TOWN_WORN_GRAIN = 24 -- studs: the size of the worn patches

-- Dunes at the pan's south-east corner (launch render 1090..1260, 980..1170)
local DUNES = { cx = 2770, cz = 410, rx = 330, rz = 320 }
-- Mesas and buttes (WorldMap.Mesas): x, z, half-x, half-z, height. A mesa with a model keeps its
-- ground natural, since the painted model stands there (tools/terrain/place_mesas.luau), but it is
-- still raised while the rivers are traced so they route round it; a mesa without one (Hollow Mesa,
-- whose cave is carved in voxels) is raised in voxels as before.
local MESAS = {}
for _, m in WorldMap.Mesas do
	table.insert(MESAS, { m.x, m.z, m.halfX, m.halfZ, m.height, model = m.model })
end
-- Starfall Crater (launch render centre 1055,375, radius 180 px)
local CRATER = { x = 2419, z = -1641, r = 530 }
-- Rattlesnake Canyon: from inside the crater's south wall, south past the trestle and Old Rattler's lair
local CANYON = WorldMap.Canyons.Rattlesnake.path
local CANYON_FLOOR = WorldMap.Canyons.Rattlesnake.floorHalf -- studs: the sand track's half width
local CANYON_CLIFF = WorldMap.Canyons.Rattlesnake.cliffAt -- studs out to each wall's cliff line (the kit stands there)
local CANYON_WALL = { 8, 44 } -- studs behind the cliff line the voxel wall climbs over: inside the kit's back mass
local CANYON_REACH = CANYON_CLIFF + CANYON_WALL[2] + 6
-- The Scorpion Queen's nest: a pit in the pan (launch render 780,1105)
local PIT = { x = 1614, z = 495, r = 48, depth = 34 }

-- Flat pads: monster homes and the demo arenas (towns are town flats, above)
local PADS = {}
-- Monster homes (WorldMap Homes): flat pads for the dens and boss arenas
for name, home in WorldMap.Homes do
	table.insert(PADS, { "Home:" .. name, { home.x, home.z }, home.radius })
end
-- The demo key's arenas (Shared/Tables/DemoStations): fights not on the map
-- yet (Ironsides), each on a flat pad reaching past where the warp stands you
do
	local DemoStations = freshRequire(game:GetService("ReplicatedStorage").Shared.Tables.DemoStations)
	local spawn = workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	local frame = if spawn then spawn.CFrame else CFrame.new()
	for _, station in DemoStations do
		if station.keep > 0 then
			local middle = frame:PointToWorldSpace(station.offset)
			table.insert(PADS, { "Demo:" .. station.name, { middle.X, middle.Z }, station.keep + 8 })
		end
	end
end
-- Dirt roads between the towns (caravan routes), to each town's middle
local function P(key)
	local town = WorldMap.Towns[key]
	assert(town, "a road goes to a town WorldMap.Towns doesn't have: " .. key)
	return { town.x, town.z }
end
local ROADS = {
	{ { 335, 60 }, { 1500, -300 }, P("RelayStation"), P("MeridianCity") },
	{ { -175, 60 }, { -1200, -500 }, P("Longhorn"), { -2850, -2600 }, P("Elkhorn") },
	{ { 100, -470 }, { 330, -2100 }, { 700, -3500 }, P("BootHill") },
	{ { 100, 770 }, P("Waystation"), { 200, 2400 }, P("SanLazaro") },
	{ P("SanLazaro"), { -1200, 3900 }, P("Perdition") },
	{ P("SanLazaro"), { 2400, 3600 }, P("FortRansom") },
	{ P("MeridianCity"), { 4300, -2600 }, P("Bonanza") },
	{ P("MeridianCity"), { 4100, 1200 }, P("FortRansom") },
}
local ROAD_HALF = 9

-- Rivers (territory render px), main stem first: Rio Lazaro from the mountain
-- tarn, joined by the Sweetwater (from Silver Lake, past Dustwater) and the
-- Red Fork (through cattle country), out at the west edge past San Lazaro.
local RIVERS = {
	{
		name = "Rio Lazaro",
		px = { { 1300, 45 }, { 1262, 100 }, { 1222, 200 }, { 1204, 300 }, { 1196, 400 }, { 1182, 500 }, { 1155, 640 },
			{ 1118, 820 }, { 1060, 960 }, { 960, 1080 }, { 850, 1160 }, { 720, 1230 }, { 578, 1275 }, { 440, 1305 },
			{ 310, 1330 }, { 160, 1345 }, { -10, 1360 } },
		half = { 26, 62 },
		lake = "tarn",
	},
	{
		name = "Sweetwater",
		px = { { 285, 255 }, { 360, 300 }, { 420, 350 }, { 470, 420 }, { 495, 510 }, { 503, 600 }, { 503, 700 },
			{ 500, 800 }, { 504, 900 }, { 512, 1000 }, { 530, 1100 }, { 552, 1200 }, { 578, 1275 } },
		half = { 22, 34 },
		lake = "silver",
		joins = 1,
	},
	{
		name = "Red Fork",
		px = { { 100, 415 }, { 108, 500 }, { 122, 600 }, { 132, 700 }, { 140, 800 }, { 155, 900 }, { 180, 980 },
			{ 215, 1050 }, { 255, 1140 }, { 290, 1240 }, { 310, 1330 } },
		half = { 20, 30 },
		joins = 1,
	},
}
-- WorldMap.Lakes, copied: the water levels worked out below are written onto these
local LAKES = {}
for name, lake in WorldMap.Lakes do
	LAKES[name] = { at = { lake.x, lake.z }, rx = lake.rx, rz = lake.rz, depth = lake.depth, river = lake.river }
end

-- ---------------------------------------------------------------- the ground (no water)
local function mesaLift(x, z, m)
	local dx, dz = math.abs(x - m[1]) / m[3], math.abs(z - m[2]) / m[4]
	-- a rough outline: a long wobble and a short one, so tables don't read as boxes
	local rn = (dx ^ 3 + dz ^ 3) ^ (1 / 3) * (1 + 0.16 * noise(x / 160, z / 160, m[1] * 0.01) + 0.07 * noise(x / 45, z / 45, m[2] * 0.01))
	if rn >= 1.45 then
		return nil
	end
	local H = m[5] * (1 + 0.03 * noise(x / 200, z / 200, 3.3))
	if rn <= 0.86 then
		return H, true
	elseif rn <= 1.0 then
		return lerp(H, H * 0.22, ss(0.86, 1.0, rn)), false
	end
	return lerp(H * 0.22, 0, ss(1.0, 1.45, rn)), false
end

local function segDist(px, pz, ax, az, bx, bz)
	local vx, vz = bx - ax, bz - az
	local len2 = vx * vx + vz * vz
	local t = 0
	if len2 > 0 then
		t = math.clamp(((px - ax) * vx + (pz - az) * vz) / len2, 0, 1)
	end
	local qx, qz = ax + vx * t, az + vz * t
	return math.sqrt((px - qx) ^ 2 + (pz - qz) ^ 2), t
end

local function polyDist(x, z, pts)
	local best, bi, bt = math.huge, 1, 0
	for i = 1, #pts - 1 do
		local a, b = pts[i], pts[i + 1]
		local d, t = segDist(x, z, a[1], a[2], b[1], b[2])
		if d < best then
			best, bi, bt = d, i, t
		end
	end
	return best, bi, bt
end

-- What ground() looks at: everything (ALL) when tracing the rivers, only what
-- is near the current chunk while writing (cullFor), so a column checks a few
-- features instead of every road and mesa on the map.
local ALL = { mesas = MESAS, pads = PADS, towns = TOWNS, roads = {}, crater = true, canyon = true, pit = true, dunes = true }
for _, r in ROADS do
	for i = 1, #r - 1 do
		table.insert(ALL.roads, { r[i], r[i + 1] })
	end
end
-- river tracing sees model mesas raised, so rivers route round them (see MESAS)
local ROUTING = table.clone(ALL)
ROUTING.routing = true
F = ROUTING

local function boxHit(x0, z0, x1, z1, bx0, bz0, bx1, bz1)
	return x1 >= bx0 and x0 <= bx1 and z1 >= bz0 and z0 <= bz1
end
local function cullFor(x0, z0, x1, z1)
	local f = { mesas = {}, pads = {}, towns = {}, roads = {} }
	for _, m in MESAS do
		if boxHit(x0, z0, x1, z1, m[1] - m[3] * 1.6, m[2] - m[4] * 1.6, m[1] + m[3] * 1.6, m[2] + m[4] * 1.6) then
			table.insert(f.mesas, m)
		end
	end
	for _, p in PADS do
		local r = p[3] + 230
		if boxHit(x0, z0, x1, z1, p[2][1] - r, p[2][2] - r, p[2][1] + r, p[2][2] + r) then
			table.insert(f.pads, p)
		end
	end
	for _, t in TOWNS do
		local r = TownGround.reach(t) + TOWN_FILL_BLEND + 8
		if boxHit(x0, z0, x1, z1, t.x - r, t.z - r, t.x + r, t.z + r) then
			table.insert(f.towns, t)
		end
	end
	for _, s in ALL.roads do
		local a, b = s[1], s[2]
		if boxHit(x0, z0, x1, z1, math.min(a[1], b[1]) - 16, math.min(a[2], b[2]) - 16, math.max(a[1], b[1]) + 16, math.max(a[2], b[2]) + 16) then
			table.insert(f.roads, s)
		end
	end
	local cr = CRATER.r * 1.7
	f.crater = boxHit(x0, z0, x1, z1, CRATER.x - cr, CRATER.z - cr, CRATER.x + cr, CRATER.z + cr)
	f.canyon = false
	for i = 1, #CANYON - 1 do
		local a, b = CANYON[i], CANYON[i + 1]
		local m = CANYON_REACH + 10
		if boxHit(x0, z0, x1, z1, math.min(a[1], b[1]) - m, math.min(a[2], b[2]) - m, math.max(a[1], b[1]) + m, math.max(a[2], b[2]) + m) then
			f.canyon = true
		end
	end
	f.pit = boxHit(x0, z0, x1, z1, PIT.x - 80, PIT.z - 80, PIT.x + 80, PIT.z + 80)
	f.dunes = boxHit(x0, z0, x1, z1, DUNES.cx - DUNES.rx * 1.35, DUNES.cz - DUNES.rz * 1.35, DUNES.cx + DUNES.rx * 1.35, DUNES.cz + DUNES.rz * 1.35)
	-- seeds that can own or blend into any spot of the box
	local cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
	local reach = WARP_REACH + math.sqrt((x1 - x0) ^ 2 + (z1 - z0) ^ 2) / 2
	local farthest = math.huge
	for _, sd in SEEDS do
		farthest = math.min(farthest, (math.sqrt((cx - sd.x) ^ 2 + (cz - sd.z) ^ 2) + reach) / sd.w)
	end
	f.seeds = {}
	for _, sd in SEEDS do
		local near = (math.sqrt((cx - sd.x) ^ 2 + (cz - sd.z) ^ 2) - reach) / sd.w
		if near <= farthest + (BLEND_H * 3 + DITHER + 2 * BORDER) / sd.w then
			table.insert(f.seeds, sd)
		end
	end
	return f
end

-- returns height, top material, sub, cliff material, flags
local function ground(x, z)
	local h, b = biome(x, z)
	local mats = MATS[b]
	local top, sub, cliff = mats[1], mats[2], mats[3]
	local fixedTop = false -- a landform chose the top; slope can't turn it to cliff

	-- patches inside biomes
	if b == PRAIRIE then
		if noise(x / 160, z / 160, 8.8) > 0.22 then
			top = LEAFY
		end
	elseif b == PINES or b == RIDGES then
		local n = noise(x / 140, z / 140, 9.9)
		if n > 0.3 then
			top = GRASS
		elseif n < -0.32 then
			top = GROUND
		end
	-- the sand deserts (sage, saguaro, badlands, mesa, cliffs) stay plain sand: their dirt and sandstone
	-- patches read as dark blobs on the plain textures (user, 2026-12-06: "remove them")
	elseif b == GRANITE or b == SIERRA then
		if h < 170 + 50 * noise(x / 220, z / 220, 2.2) then
			top = if noise(x / 120, z / 120, 4.4) > 0 then GROUND else LEAFY -- pines low down
		end
	elseif b == MALPAIS then
		local n = noise(x / 45, z / 45, 34.4)
		if n > 0.3 then
			top = MUD -- scorched ground between the lava rock
		elseif n < -0.35 then
			top = SLATE
		end
	end

	-- Dunes
	if F.dunes then
		local dx, dz = (x - DUNES.cx) / DUNES.rx, (z - DUNES.cz) / DUNES.rz
		local q = math.sqrt(dx * dx + dz * dz)
		if q < 1.3 then
			local w = ss(1.3, 0.7, q)
			local warp = noise(x / 260, z / 260, 5.0) * 3
			local d = math.abs(math.sin((x * 0.8 + z * 0.6) / 55 + warp))
			local dune = (1 - d) ^ 1.6 * (0.6 + 0.4 * noise(x / 400, z / 400, 6.0))
			h = math.max(h, lerp(h, 2 + 30 * dune, w))
			if w > 0.3 then
				top, fixedTop = SAND, true
			end
		end
	end
	-- Mesas and buttes
	for _, m in F.mesas do
		if m.model and not F.routing then
			continue -- its model stands here; the voxels keep the natural ground
		end
		if math.abs(x - m[1]) < m[3] * 1.6 and math.abs(z - m[2]) < m[4] * 1.6 then
			local lift, onTop = mesaLift(x, z, m)
			if lift then
				local base = 0.5 * h
				if base + lift > h then
					h = base + lift
					sub, cliff = STRATA, STRATA
					if onTop and b == MALPAIS then
						top = BASALT
					elseif onTop then
						top, fixedTop = if noise(x / 50, z / 50, 1.7) > 0 then SAND else GROUND, false
					end
				end
			end
		end
	end
	-- Starfall Crater
	if F.crater then
		local q = math.sqrt((x - CRATER.x) ^ 2 + (z - CRATER.z) ^ 2) / CRATER.r * (1 + 0.05 * noise(x / 90, z / 90, 14.4))
		if q < 1.6 then
			local rim = h + 45
			local c
			if q < 0.97 then
				c = lerp(-70 + 6 * noise(x / 70, z / 70, 15.5), rim, ss(0.52, 0.97, q))
			else
				c = lerp(rim, h, ss(1.0, 1.6, q))
			end
			h = c
			sub, cliff = ROCK, SLATE
			if q < 0.58 then
				top, fixedTop = BASALT, true
			elseif q < 0.95 then
				top = SLATE
			elseif q < 1.05 then
				top = ROCK
			elseif q < 1.4 and noise(x / 40, z / 40, 16.6) > 0 then
				top = GROUND
			end
		end
	end
	-- Rattlesnake Canyon
	if F.canyon then
		local d, i, t = polyDist(x, z, CANYON)
		if d < CANYON_REACH then
			local along = (i - 1 + t) / (#CANYON - 1)
			local floor = lerp(-60, -95, ss(0, 0.6, along))
			floor = lerp(floor, h - 6, ss(0.82, 1.0, along))
			-- flat out to the cliff lines, where the kit's slopes of fallen rock lie, then a steep wall
			-- hidden in the kit's columns and back mass (place_landforms.luau); the old terraced voxel
			-- wall filled the canyon with the kit's slopes and showed above its cliffs (2026-12-06)
			local s = ss(CANYON_CLIFF + CANYON_WALL[1], CANYON_CLIFF + CANYON_WALL[2], d)
			local c = lerp(floor, h, s)
			if c < h then
				h = c
				sub, cliff = STRATA, STRATA
				if d < 30 then
					top, fixedTop = SAND, true
				end
			end
		end
	end
	-- The Scorpion Queen's nest
	if F.pit then
		local d = math.sqrt((x - PIT.x) ^ 2 + (z - PIT.z) ^ 2)
		if d < PIT.r * 1.5 then
			if d < PIT.r then
				h = math.min(h, -PIT.depth * (1 - (d / PIT.r) ^ 2) + 2)
				top, fixedTop = if d < PIT.r * 0.6 then BASALT else GROUND, true
			else
				h += 4 * ss(PIT.r * 1.5, PIT.r * 1.15, d)
				top = GROUND
			end
		end
	end
	-- Monster homes' and demo arenas' pads
	for _, p in F.pads do
		local d = math.sqrt((x - p[2][1]) ^ 2 + (z - p[2][2]) ^ 2)
		if d < p[3] + 220 and p.h then
			h = lerp(h, p.h, ss(p[3] + 220, p[3], d))
			if d < p[3] then
				top, fixedTop = if noise(x / 40, z / 40, 18.8) > 0.1 then GROUND else SAND, true
			end
		end
	end
	-- Town flats (win over everything above)
	if not TOWNS_NATURAL then
		for _, t in F.towns do
			local out = TownGround.outside(t, x, z)
			if out < TOWN_FILL_BLEND then
				local level = TownGround.levelAt(t, x, z)
				h = lerp(level, h, ss(0, if h > level then TOWN_CUT_BLEND else TOWN_FILL_BLEND, out))
				local paint = if out < 0 then TownGround.paintAt(t, x, z) else nil
				if paint then
					top, fixedTop = if paint == "street" then DIRT_ROAD else HARDPAN, true -- yards and the rail bed: hardpan
				elseif not t.ground then
					-- an unbuilt town's trodden ground; a built one shows its own streets and yards
					local worn = ss(TOWN_WORN_OUT, -TOWN_WORN_IN, out)
					if noise(x / TOWN_WORN_GRAIN, z / TOWN_WORN_GRAIN, 21.7) < worn - 0.5 then
						top, fixedTop = if top == SAND or top == SALT then HARDPAN else GROUND, true
					end
				end
			end
		end
	end
	-- Roads (paint only)
	for _, r in F.roads do
		local d = polyDist(x, z, r)
		if d < ROAD_HALF + 4 * noise(x / 30, z / 30, 19.9) then
			-- the approved road look: a dirt bed, hardpan where it crosses sand or salt
			top, fixedTop = if top == SAND or top == SALT then HARDPAN else DIRT_ROAD, true
			break
		end
	end
	return h, top, sub, cliff, fixedTop, b
end

-- pad heights: the ground at each pad's middle
for _, p in PADS do
	p.h = (biome(p[2][1], p[2][2]))
end

-- ---------------------------------------------------------------- water: profiles
local function densify(pts, step)
	local out = {}
	for i = 1, #pts - 1 do
		local a, b = pts[i], pts[i + 1]
		local len = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
		local n = math.max(1, math.ceil(len / step))
		for k = 0, n - 1 do
			local t = k / n
			table.insert(out, { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t })
		end
	end
	table.insert(out, pts[#pts])
	return out
end

local function lakeLevel(lake)
	local lo = math.huge
	for k = 0, 31 do
		local a = k / 32 * 2 * math.pi
		local x, z = lake.at[1] + math.cos(a) * lake.rx * 1.15, lake.at[2] + math.sin(a) * lake.rz * 1.15
		lo = math.min(lo, (ground(x, z)))
	end
	return lo
end
for _, lake in LAKES do
	if not lake.river then
		lake.bank = lakeLevel(lake)
		lake.W = floor4(lake.bank - 3)
	end
end

-- Rivers wander: each point moves sideways by smooth noise along the river
-- (none at the ends or where a tributary meets the main stem, so the
-- channels stay joined). Without it the Sweetwater ran past town like a canal.
local JOINS = { T(578, 1275), T(310, 1330) }
local function meander(pts, ri, amp)
	local n = #pts
	local s, acc = table.create(n), 0
	s[1] = 0
	for i = 2, n do
		acc += math.sqrt((pts[i][1] - pts[i - 1][1]) ^ 2 + (pts[i][2] - pts[i - 1][2]) ^ 2)
		s[i] = acc
	end
	local out = table.create(n)
	for i = 1, n do
		local a, b = pts[math.max(i - 1, 1)], pts[math.min(i + 1, n)]
		local tx, tz = b[1] - a[1], b[2] - a[2]
		local len = math.sqrt(tx * tx + tz * tz)
		if len < 1e-6 then
			out[i] = pts[i]
		else
			local taper = ss(0, 400, s[i]) * ss(0, 400, acc - s[i])
			for _, j in JOINS do
				taper *= ss(0, 500, math.sqrt((pts[i][1] - j[1]) ^ 2 + (pts[i][2] - j[2]) ^ 2))
			end
			local w = amp * taper * 1.6 * (0.7 * noise(s[i] / 700, ri * 13.1, 0.5) + 0.3 * noise(s[i] / 260, ri * 7.7, 2.5))
			out[i] = { pts[i][1] - tz / len * w, pts[i][2] + tx / len * w }
		end
	end
	return out
end

for ri, river in RIVERS do
	local pts = {}
	for _, p in river.px do
		table.insert(pts, T(p[1], p[2]))
	end
	river.pts = meander(densify(pts, 24), ri, if ri == 1 then 110 else 80)
	local n = #river.pts
	river.L, river.W, river.hw = {}, {}, {}
	-- the water can only run downhill: the lowest ground met so far
	local run = if river.lake then LAKES[river.lake].bank else math.huge
	for i, p in river.pts do
		run = math.min(run, (ground(p[1], p[2])))
		river.L[i] = run
	end
	if river.joins then
		-- the main stem drops to the tributary's level from the junction on, so
		-- the tributary always falls into it (never a wall of water)
		local main = RIVERS[river.joins]
		local last = river.pts[n]
		local _, mi = polyDist(last[1], last[2], main.pts)
		for i = mi, #main.pts do
			main.L[i] = math.min(main.L[i], river.L[n])
		end
		-- and its last 600 studs ease down to the main stem's level there
		local mainL = main.L[mi]
		local tail = math.min(n - 1, 25)
		for k = 0, tail do
			local i = n - tail + k
			river.L[i] = math.min(river.L[i], lerp(river.L[n - tail], mainL, k / tail))
		end
	end
	for i = 1, n do
		river.hw[i] = lerp(river.half[1], river.half[2], (i - 1) / math.max(1, n - 1))
	end
	-- the main stem widens past each tributary (the Sweetwater joins 72% of the
	-- way down, the Red Fork 85%)
	if ri == 1 then
		for i = 1, n do
			local f = (i - 1) / (n - 1)
			river.hw[i] = if f > 0.85 then 62 elseif f > 0.722 then 52 else lerp(26, 40, f / 0.722)
		end
	end
	-- bounding box for culling
	local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
	for _, p in river.pts do
		x0, x1 = math.min(x0, p[1]), math.max(x1, p[1])
		z0, z1 = math.min(z0, p[2]), math.max(z1, p[2])
	end
	river.box = { x0 - 500, x1 + 500, z0 - 500, z1 + 500 }
end
for _, river in RIVERS do
	for i = 1, #river.pts do
		river.W[i] = floor4(river.L[i] - 3)
	end
end
LAKES.gap.W = (function()
	local main = RIVERS[1]
	local _, mi = polyDist(LAKES.gap.at[1], LAKES.gap.at[2], main.pts)
	LAKES.gap.bank = main.L[mi]
	return main.W[mi]
end)()

-- ---------------------------------------------------------------- the column: ground + water
-- dry tops a river or lake bank turns green (not salt, lava rock or bare rock)
local GREENABLE = { [SAND] = true, [GROUND] = true, [GRASS] = true, [LEAFY] = true, [SANDSTONE] = true, [LIMESTONE] = true }
-- tops a river's sand shore covers (a rock or salt bank keeps its own)
local SHOREABLE = { [SAND] = true, [GROUND] = true, [GRASS] = true, [LEAFY] = true }
local RIVER_SHORE = { 10, 18 } -- studs of sand from the water: least, plus up to this much more
local RIVER_SHALLOWS = 0.45 -- share of a river's half width, from its edge in, that is sand underwater
-- rivers/lakes near this chunk only
local function waterFor(x, z, rivers, lakes, h, top)
	local W = nil
	for _, river in rivers do
		local pts = river.pts
		local best, bi, bt = math.huge, 1, 0
		for i = river.i0, river.i1 do
			local a, b = pts[i], pts[i + 1]
			local d, t = segDist(x, z, a[1], a[2], b[1], b[2])
			if d < best then
				best, bi, bt = d, i, t
			end
		end
		if best < 500 then
			local Lv = lerp(river.L[bi], river.L[bi + 1], bt)
			local Wv = math.min(river.W[bi], river.W[bi + 1])
			local hw = lerp(river.hw[bi], river.hw[bi + 1], bt) * (1 + 0.12 * noise(x / 90, z / 90, 21.1))
			if best < hw then
				local bed = floor4(Wv - 4 - 8 * (1 - (best / hw) ^ 2))
				if bed < h then
					h = bed
				end
				W = math.max(W or -math.huge, Wv)
				-- the bed: sand in the shallows, dirt down the middle (user, 2026-12-06: "just make the
				-- bottom sand or dirt")
				top = if best > hw * RIVER_SHALLOWS then SAND else GROUND
			else
				local bw = math.clamp(30 + (h - Lv) * 0.9, 30, 380)
				if best < hw + bw then
					local s = ss(hw, hw + bw, best)
					local target = math.max(Wv + 2, math.min(h, Lv + 4))
					h = lerp(target, h, s)
					-- a sand shore along the water (grass ran right to the edge, like a canal), then a
					-- green valley along the banks, wider and narrower as it goes
					local shore = RIVER_SHORE[1] + RIVER_SHORE[2] * (0.5 + 0.5 * noise(x / 70, z / 70, 25.5))
					local valley = 40 + 120 * math.max(0, noise(x / 260, z / 260, 24.4) + 0.15)
					if best < hw + shore and SHOREABLE[top] then
						top = SAND
					elseif best < hw + valley and GREENABLE[top] then
						top = if best < hw + 40 then LEAFY else GRASS
					end
				end
			end
		end
	end
	for _, lake in lakes do
		local dx, dz = (x - lake.at[1]) / lake.rx, (z - lake.at[2]) / lake.rz
		local q = math.sqrt(dx * dx + dz * dz) * (1 + 0.08 * noise(x / 120, z / 120, 22.2))
		if q < 1 then
			local bed = floor4(lake.W - 4 - lake.depth * (1 - q * q))
			if bed < h then
				h = bed
			end
			W = math.max(W or -math.huge, lake.W)
			top = if q > 0.75 then SAND else GROUND -- sand shallows, a dirt bed (no mud)
		elseif q < 1.3 then
			local s = ss(1, 1.3, q)
			local target = math.max(lake.W + 2, math.min(h, lake.bank + 4))
			h = lerp(target, h, s)
			if q < 1.12 then
				top = SAND
			elseif GREENABLE[top] then
				top = LEAFY
			end
		end
	end
	return h, top, W
end

-- ---------------------------------------------------------------- writing
local function chunkRivers(x0, z0, x1, z1)
	local list = {}
	for _, river in RIVERS do
		local b = river.box
		if x1 >= b[1] and x0 <= b[2] and z1 >= b[3] and z0 <= b[4] then
			-- only the segments within reach
			local i0, i1 = nil, nil
			for i = 1, #river.pts - 1 do
				local a, c = river.pts[i], river.pts[i + 1]
				local sx0, sx1 = math.min(a[1], c[1]) - 500, math.max(a[1], c[1]) + 500
				local sz0, sz1 = math.min(a[2], c[2]) - 500, math.max(a[2], c[2]) + 500
				if x1 >= sx0 and x0 <= sx1 and z1 >= sz0 and z0 <= sz1 then
					i0 = i0 or i
					i1 = i
				end
			end
			if i0 then
				table.insert(list, { pts = river.pts, L = river.L, W = river.W, hw = river.hw, i0 = i0, i1 = i1 })
			end
		end
	end
	return list
end
local function chunkLakes(x0, z0, x1, z1)
	local list = {}
	for _, lake in LAKES do
		if x1 >= lake.at[1] - lake.rx * 1.4 and x0 <= lake.at[1] + lake.rx * 1.4
			and z1 >= lake.at[2] - lake.rz * 1.4 and z0 <= lake.at[2] + lake.rz * 1.4 then
			table.insert(list, lake)
		end
	end
	return list
end

local N = CHUNK + 2 -- with a one-column apron for slopes and the fill depth
-- does chunk (ci, cj) reach into the place's region (and its margin)?
local CHUNK_HALF_DIAGONAL = CHUNK * VOX * 0.71
local function chunkInRegion(ci: number, cj: number): boolean
	return inMapRegion(X0 + (ci + 0.5) * CHUNK * VOX, Z0 + (cj + 0.5) * CHUNK * VOX, CHUNK_HALF_DIAGONAL)
end

local function buildChunk(ci, cj)
	local x0 = X0 + ci * CHUNK * VOX
	local z0 = Z0 + cj * CHUNK * VOX
	F = cullFor(x0 - 8, z0 - 8, x0 + CHUNK * VOX + 8, z0 + CHUNK * VOX + 8)
	local rivers = chunkRivers(x0 - 8, z0 - 8, x0 + CHUNK * VOX + 8, z0 + CHUNK * VOX + 8)
	local lakes = chunkLakes(x0 - 8, z0 - 8, x0 + CHUNK * VOX + 8, z0 + CHUNK * VOX + 8)
	local H, TOP, SUB, CLIFF, FIX, WAT = {}, {}, {}, {}, {}, {}
	local lo, hi = math.huge, -math.huge
	for i = 0, CHUNK + 1 do
		local x = x0 + (i - 1) * VOX + 2
		local hc, tc, sc, cc, fc, wc = table.create(N), table.create(N), table.create(N), table.create(N), table.create(N), table.create(N)
		for j = 0, CHUNK + 1 do
			local z = z0 + (j - 1) * VOX + 2
			local h, top, sub, cliff, fixed = ground(x, z)
			local W
			if #rivers > 0 or #lakes > 0 then
				local h2, top2
				h2, top2, W = waterFor(x, z, rivers, lakes, h, top)
				if h2 ~= h or top2 ~= top then
					fixed = fixed or W ~= nil
				end
				h, top = h2, top2
			end
			hc[j + 1], tc[j + 1], sc[j + 1], cc[j + 1], fc[j + 1], wc[j + 1] = h, top, sub, cliff, fixed, W or false
			if h < lo then
				lo = h
			end
			if i >= 1 and i <= CHUNK and j >= 1 and j <= CHUNK then
				hi = math.max(hi, h, W or -math.huge)
			end
		end
		H[i + 1], TOP[i + 1], SUB[i + 1], CLIFF[i + 1], FIX[i + 1], WAT[i + 1] = hc, tc, sc, cc, fc, wc
	end
	local yLo = floor4(lo) - 8
	local yHi = floor4(hi) + 8
	local ny = (yHi - yLo) / VOX
	local mats, occs = table.create(CHUNK), table.create(CHUNK)
	for i = 1, CHUNK do
		local mi, oi = table.create(ny), table.create(ny)
		for k = 1, ny do
			mi[k] = table.create(CHUNK)
			oi[k] = table.create(CHUNK)
		end
		local Hm, H0, Hp = H[i], H[i + 1], H[i + 2]
		local x = x0 + (i - 1) * VOX + 2
		for j = 1, CHUNK do
			local h = H0[j + 1]
			local sx = (Hp[j + 1] - Hm[j + 1]) / 8
			local sz = (H0[j + 2] - H0[j]) / 8
			local steep = sx * sx + sz * sz
			local top, sub, cliffMat = TOP[i + 1][j + 1], SUB[i + 1][j + 1], CLIFF[i + 1][j + 1]
			local isCliff = steep > 1.0 and not FIX[i + 1][j + 1]
			if not isCliff and steep > 0.45 and (top == GRASS or top == LEAFY or top == SNOW) then
				top = if sub == STRATA then SANDSTONE else GROUND
			end
			local W = WAT[i + 1][j + 1]
			local wob = 6 * noise(x / 500, (z0 + (j - 1) * VOX + 2) / 500, 23.3)
			for k = 1, ny do
				local yb = yLo + (k - 1) * VOX
				-- measured 2026-12-03: a top voxel's surface sits at its middle + 4 x
				-- occupancy (a full voxel reaches 2 studs past its top face), so the
				-- voxel holding h gets (h - 2 - its bottom) / 4. Water stops at its top.
				local occ = (h - 2 - yb) * 0.25
				local mat
				if occ > 0 then
					if occ > 1 then
						occ = 1
					end
					local depth = h - yb
					if isCliff then
						mat = if cliffMat == STRATA then strata(yb, wob) else cliffMat
					elseif depth <= 8 then
						mat = top
					else
						mat = if sub == STRATA then strata(yb, wob) else sub
					end
				elseif W and yb + VOX <= W then
					mat, occ = WATER, 1
				else
					mat, occ = AIR, 0
				end
				mi[k][j] = mat
				oi[k][j] = occ
			end
		end
		mats[i], occs[i] = mi, oi
	end
	local region = Region3.new(Vector3.new(x0, yLo, z0), Vector3.new(x0 + CHUNK * VOX, yHi, z0 + CHUNK * VOX))
	Terrain:WriteVoxels(region, VOX, mats, occs)
	return ny
end

-- ---------------------------------------------------------------- run
-- A material with a painted texture override (tools/terrain/apply_ground_textures.luau) keeps the
-- tint that tool gave it: the tint multiplies onto the texture's own colour (seen 2026-12-06: the
-- plain sand came out orange). GetBaseMaterialOverride gives the material's own name when there is none.
local function tintMaterials()
	local MaterialService = game:GetService("MaterialService")
	for mat, c in COLOURS do
		if MaterialService:GetBaseMaterialOverride(mat) == mat.Name then
			Terrain:SetMaterialColor(mat, Color3.fromRGB(c[1], c[2], c[3]))
		end
	end
	Terrain.WaterColor = WATER_COLOUR
end

local function run()
	local t0 = os.clock()
	workspace:SetAttribute("TerritoryProgress", 0)
	workspace:SetAttribute("TerritoryReport", "running")
	Terrain:Clear()
	tintMaterials()
	local voxels, done = 0, 0
	for cj = 0, NCH - 1 do
		for ci = 0, NCH - 1 do
			local ok, err = pcall(function()
				if chunkInRegion(ci, cj) then
					voxels += buildChunk(ci, cj) * CHUNK * CHUNK
				end
			end)
			if not ok then
				workspace:SetAttribute("TerritoryReport", string.format("FAILED at chunk %d,%d: %s", ci, cj, tostring(err)))
				return
			end
			done += 1
			workspace:SetAttribute("TerritoryProgress", done / (NCH * NCH))
			task.wait()
		end
	end
	local base = workspace:FindFirstChild("Baseplate")
	if base and base:IsA("BasePart") then
		base.Transparency = 1
		base.CanCollide = false
		base.CanQuery = false
		base.CanTouch = false
	end
	local riverInfo = {}
	for _, r in RIVERS do
		table.insert(riverInfo, string.format("%s %d to %d", r.name, r.W[1], r.W[#r.W]))
	end
	workspace:SetAttribute("TerritoryReport", string.format(
		"done in %.0f s: %d chunks, %.0f M voxels written; map x %d..%d, z %d..%d; water levels: %s; lakes silver %d, tarn %d, gap %d",
		os.clock() - t0, done, voxels / 1e6, X0, X0 + SIZE, Z0, Z0 + SIZE, table.concat(riverInfo, ", "),
		LAKES.silver.W, LAKES.tarn.W, LAKES.gap.W))
end

-- ---------------------------------------------------------------- props
-- Set _G.TerritoryProps = true before running, once the terrain is built.
-- No terrain is written; instead (a background job, progress and report in
-- the same attributes):
--   1. The props placed on the old baseplate (place_rocks / place_plants /
--      place_trees.luau: Workspace.DesertRocks, DesertPlants, DesertTrees)
--      are set down on the terrain. Plants and trees now standing in a
--      river go; a rock in one moves to the nearest dry ground.
--   2. Workspace.TerritoryProps (rebuilt each run from PROPS_SEED) fills the
--      rest of the map from the same kits (ServerStorage RockKit, PlantKit,
--      TreeKit, so run the place_* scripts first), by biome (MIX):
--      boulders, piles and spires everywhere, spires thick in the Badlands;
--      cactus stands and brush in the deserts; grass and sage on the
--      prairie; Joshua trees in the dry regions; cottonwood groves in
--      Timberline; cottonwoods along every river and round Silver Lake.
--      Roads, town sites, the flat test ground and the salt pan stay clear.
--      MIX is about the old baseplate's density (around 100 props per million
--      square studs, a few hundred inside the 1,024-stud streaming radius);
--      a slow noise ("thick", 0.25 to 1.75) gathers them into thick patches
--      with open ground between, so the map isn't evenly sprinkled.
--      Same tags and attributes as the place_* scripts, so the game treats
--      them alike (DesertRock boulders can still be shot to pieces).
local CollectionService = game:GetService("CollectionService")
local ServerStorage = game:GetService("ServerStorage")

local PROPS_SEED = 20261205
local OLD = 1000 -- the old baseplate's props cover |x| and |z| below this
local PER = 1 / 1e6 -- MIX numbers are per million square studs (1,000 x 1,000)

local ROCK_KINDS = {
	Boulder = { fidelity = Enum.CollisionFidelity.Hull, scale = { 0.8, 2.2 }, slope = 0.75 },
	BoulderPile = { fidelity = Enum.CollisionFidelity.PreciseConvexDecomposition, scale = { 0.8, 1.4 }, slope = 0.8 },
	Spire = { fidelity = Enum.CollisionFidelity.Default, scale = { 0.8, 1.7 }, slope = 0.8 },
	RockArch = { fidelity = Enum.CollisionFidelity.PreciseConvexDecomposition, scale = { 0.9, 1.3 }, slope = 0.92 },
	BigMesa = { fidelity = Enum.CollisionFidelity.PreciseConvexDecomposition, scale = { 1.2, 2.0 }, slope = 0.9 },
}
local ROCK_ORDER = { "Boulder", "BoulderPile", "Spire", "RockArch", "BigMesa" }
local PLANT_KINDS = { -- as place_plants.luau
	Saguaro = { solid = true, fidelity = Enum.CollisionFidelity.PreciseConvexDecomposition, shadow = true, scale = { 0.8, 1.25 } },
	SaguaroYoung = { solid = true, fidelity = Enum.CollisionFidelity.Hull, shadow = true, scale = { 0.75, 1.2 } },
	BarrelCactus = { solid = true, fidelity = Enum.CollisionFidelity.Hull, shadow = true, scale = { 0.8, 1.35 } },
	SageBush = { solid = false, fidelity = Enum.CollisionFidelity.Box, shadow = true, scale = { 0.8, 1.3 } },
	DryBrush = { solid = false, fidelity = Enum.CollisionFidelity.Box, shadow = true, scale = { 0.85, 1.25 } },
	GrassTuft = { solid = false, fidelity = Enum.CollisionFidelity.Box, shadow = false, scale = { 0.7, 1.3 } },
}
local TREE_KINDS = { -- as place_trees.luau
	JoshuaTree = { scale = { 0.8, 1.25 }, crown = 5.2, trunk = { centre = Vector3.new(0.12, 2.3, 0.05), height = 4.9, across = 1.15 } },
	Cottonwood = { scale = { 0.9, 1.2 }, crown = 10.5, trunk = { centre = Vector3.new(0.3, 3.6, 0.15), height = 7.8, across = 2.1 } },
}

-- Per biome, per million square studs: rocks { Boulder, BoulderPile, Spire,
-- RockArch, BigMesa }; cactus stands; brush patches; single fill plants (of
-- fillKinds); lone Joshua trees; cottonwood groves (3 to 7 trees).
local DESERT_MIX = { rocks = { 6, 3, 1.5, 0.2, 0.3 }, stands = 8, brush = 10, fill = 30, fillKinds = { "GrassTuft", "SageBush", "BarrelCactus" }, joshua = 10, groves = 0 }
local PINE_MIX = { rocks = { 5, 2.5, 1, 0, 0 }, stands = 0, brush = 2, fill = 30, fillKinds = { "GrassTuft", "SageBush", "GrassTuft" }, joshua = 0, groves = 9 }
local ROCKY_MIX = { rocks = { 8, 5, 3, 0, 0 }, stands = 0, brush = 0, fill = 10, fillKinds = { "GrassTuft", "SageBush" }, joshua = 0, groves = 1.5 }
local BLUFF_MIX = { rocks = { 8, 4, 4, 0.3, 0.5 }, stands = 2, brush = 10, fill = 30, fillKinds = { "SageBush", "GrassTuft", "DryBrush" }, joshua = 6, groves = 0 }
local BADLAND_MIX = { rocks = { 6, 4, 10, 0.6, 0.6 }, stands = 2.5, brush = 9, fill = 18, fillKinds = { "DryBrush", "SageBush", "BarrelCactus" }, joshua = 3, groves = 0 }
local MIX = {
	[PINES] = PINE_MIX,
	[RIDGES] = PINE_MIX,
	[PRAIRIE] = { rocks = { 2.5, 1.2, 0, 0, 0 }, stands = 0, brush = 2, fill = 35, fillKinds = { "GrassTuft", "GrassTuft", "SageBush" }, joshua = 0, groves = 1.5 },
	-- the sagebrush desert: sage thick in drifts (half the density first drawn, to look at on a phone)
	[SAGE] = { rocks = { 6, 3, 1.5, 0.2, 0.3 }, stands = 3, brush = 10, fill = 700, fillKinds = { "SageBush", "SageBush", "GrassTuft" }, joshua = 3, groves = 0 },
	-- the open desert: no sage; twice the old desert's rocks, cactus stands and Joshua trees
	[SANDS] = { rocks = { 14, 7, 4, 0.5, 0.6 }, stands = 20, brush = 0, fill = 30, fillKinds = { "BarrelCactus", "GrassTuft" }, joshua = 25, groves = 0 },
	[SALTLAND] = DESERT_MIX,
	[MESA] = BLUFF_MIX,
	[CLIFFS] = BLUFF_MIX,
	[BADLANDS] = BADLAND_MIX,
	[REDROCK] = BADLAND_MIX,
	[SAGUARO] = { rocks = { 6, 3, 2.5, 0.3, 0.5 }, stands = 12, brush = 8, fill = 25, fillKinds = { "BarrelCactus", "GrassTuft", "SageBush" }, joshua = 7, groves = 0 },
	[GRANITE] = ROCKY_MIX,
	[SIERRA] = ROCKY_MIX,
	-- the malpais: lava rock, a few boulders, dry brush, nothing green
	[MALPAIS] = { rocks = { 6, 3, 2, 0, 0 }, stands = 0, brush = 3, fill = 6, fillKinds = { "DryBrush" }, joshua = 0, groves = 0 },
}
local NO_PLANTS = { [SALT] = true, [SNOW] = true, [WATER] = true, [BASALT] = true }

local function props()
	local t0 = os.clock()
	workspace:SetAttribute("TerritoryProgress", 0)
	workspace:SetAttribute("TerritoryReport", "props running")
	local rockKit = ServerStorage:FindFirstChild("RockKit")
	local plantKit = ServerStorage:FindFirstChild("PlantKit")
	local treeKit = ServerStorage:FindFirstChild("TreeKit")
	if not (rockKit and plantKit and treeKit) then
		workspace:SetAttribute("TerritoryReport", "props FAILED: run place_rocks, place_plants and place_trees first (no kit in ServerStorage)")
		return
	end
	local rng = Random.new(PROPS_SEED)
	local counts, skipped = {}, {}
	local function count(kind)
		counts[kind] = (counts[kind] or 0) + 1
	end
	local function skip(why)
		skipped[why] = (skipped[why] or 0) + 1
		return false
	end

	local terrainOnly = RaycastParams.new()
	terrainOnly.FilterType = Enum.RaycastFilterType.Include
	terrainOnly.FilterDescendantsInstances = { Terrain }
	local function groundHit(x, z)
		return workspace:Raycast(Vector3.new(x, 1500, z), Vector3.new(0, -3000, 0), terrainOnly)
	end

	-- spacing: everything placed, in 64-stud buckets
	local buckets = {}
	local function key(x, z)
		return math.floor(x / 64) * 100000 + math.floor(z / 64)
	end
	local function addSpace(x, z, r)
		local k = key(x, z)
		local list = buckets[k]
		if not list then
			list = {}
			buckets[k] = list
		end
		table.insert(list, { x, z, r })
	end
	local function spaceFree(x, z, r, factor)
		local cx, cz = math.floor(x / 64), math.floor(z / 64)
		for i = cx - 2, cx + 2 do
			for j = cz - 2, cz + 2 do
				local list = buckets[i * 100000 + j]
				if list then
					for _, p in list do
						local need = (p[3] + r) * factor
						if (p[1] - x) ^ 2 + (p[2] - z) ^ 2 < need * need then
							return false
						end
					end
				end
			end
		end
		return true
	end

	local function shift(inst, dy)
		if inst:IsA("Model") then
			inst:PivotTo(inst:GetPivot() + Vector3.new(0, dy, 0))
		else
			for _, part in { inst, table.unpack(inst:GetDescendants()) } do
				if part:IsA("BasePart") then
					part.CFrame += Vector3.new(0, dy, 0)
				end
			end
		end
	end
	local function footprintOf(inst)
		if inst:IsA("Model") then
			local _, size = inst:GetBoundingBox()
			return math.sqrt(size.X ^ 2 + size.Z ^ 2) / 2
		elseif inst:IsA("BasePart") then
			return math.max(inst.Size.X, inst.Size.Z) * 0.45
		end
		return 2
	end
	local function wetNear(x, z, r)
		for k = 0, 4 do
			local a = k / 5 * 2 * math.pi
			local px, pz = x, z
			if k > 0 then
				px, pz = x + math.cos(a) * r, z + math.sin(a) * r
			end
			local hit = groundHit(px, pz)
			if hit == nil or hit.Material == WATER then
				return true
			end
		end
		return false
	end

	-- 1. the old baseplate's props, set down on the terrain
	local moved, removed, nudged, stuck = 0, 0, 0, {}
	for _, folderName in { "DesertRocks", "DesertPlants", "DesertTrees" } do
		local folder = workspace:FindFirstChild(folderName)
		if folder then
			for n, inst in folder:GetChildren() do
				local at = if inst:IsA("Model") then inst:GetPivot().Position elseif inst:IsA("BasePart") then inst.Position else nil
				if at then
					local r = footprintOf(inst)
					local hit = groundHit(at.X, at.Z)
					local wet = hit == nil or hit.Material == WATER or (folderName == "DesertRocks" and wetNear(at.X, at.Z, r * 0.8))
					if wet and folderName ~= "DesertRocks" then
						inst:Destroy()
						removed += 1
					else
						local x, z = at.X, at.Z
						if wet then -- a rock in the river: the nearest dry, level spot
							local found = false
							for ring = 1, 10 do
								for k = 0, 11 do
									local a = k / 12 * 2 * math.pi
									local px, pz = at.X + math.cos(a) * ring * 30, at.Z + math.sin(a) * ring * 30
									local h2 = groundHit(px, pz)
									if h2 and h2.Normal.Y > 0.85 and not TownGround.near(px, pz, r + 20, WorldMap.Towns) and not wetNear(px, pz, r * 0.8) then
										x, z, found = px, pz, true
										break
									end
								end
								if found then
									break
								end
							end
							if found then
								nudged += 1
								if inst:IsA("Model") then
									local pivot = inst:GetPivot()
									inst:PivotTo(pivot.Rotation + Vector3.new(x, pivot.Y, z))
								end
								hit = groundHit(x, z)
							else
								table.insert(stuck, inst.Name)
							end
						end
						-- on the old baseplate everything stood at y = 0 (the town's slabs at
						-- 0.1); GroundShift remembers what an earlier run added, so running
						-- this again doesn't lift them twice
						local ground = if hit then hit.Position.Y else 0
						local dy = ground - (inst:GetAttribute("GroundShift") or 0)
						if math.abs(dy) > 0.3 then
							shift(inst, dy)
							moved += 1
						end
						inst:SetAttribute("GroundShift", ground)
						addSpace(x, z, r)
					end
				end
				if n % 60 == 0 then
					breathe()
				end
			end
		end
	end
	workspace:SetAttribute("TerritoryProgress", 0.05)

	-- 2. the new props
	local old = workspace:FindFirstChild("TerritoryProps")
	if old then
		old:Destroy()
	end
	local root = Instance.new("Folder")
	root.Name = "TerritoryProps"
	root.Parent = workspace
	local rockFolder, plantFolder, treeFolder = Instance.new("Folder"), Instance.new("Folder"), Instance.new("Folder")
	rockFolder.Name, plantFolder.Name, treeFolder.Name = "Rocks", "Plants", "Trees"
	rockFolder.Parent, plantFolder.Parent, treeFolder.Parent = root, root, root

	local rockSize = {}
	for kind in ROCK_KINDS do
		local m = rockKit:FindFirstChild(kind)
		local _, size = m:GetBoundingBox()
		rockSize[kind] = math.sqrt(size.X ^ 2 + size.Z ^ 2) / 2
	end

	-- the old baseplate's area stays clear only while its hand-placed props are in the world (parked in
	-- ServerStorage since 2026-12-04, the new recipe fills it like the rest of its biome)
	local oldInWorld = workspace:FindFirstChild("DesertRocks") or workspace:FindFirstChild("DesertPlants")
		or workspace:FindFirstChild("DesertTrees")

	-- may this spot take a prop of radius r? (cheap tests first)
	local function open(x, z, r, inOld)
		local d = math.min(x - X0, X0 + SIZE - x, z - Z0, Z0 + SIZE - z)
		if d < 420 then
			return skip("the edge ridge")
		end
		if not inMapRegion(x, z) then
			return skip("outside the region")
		end
		if oldInWorld and not inOld and math.abs(x) < OLD and math.abs(z) < OLD then
			return skip("old baseplate area")
		end
		local town = TownGround.near(x, z, r + 40, WorldMap.Towns)
		if town then
			return skip(town.name)
		end
		if select(2, biome(x, z)) == SALTLAND then
			return skip("salt pan")
		end
		for _, p in F.pads do
			if math.sqrt((x - p[2][1]) ^ 2 + (z - p[2][2]) ^ 2) < p[3] + r + 30 then
				return skip("a home's pad")
			end
		end
		for _, s in F.roads do
			if (polyDist(x, z, s)) < ROAD_HALF + r + 6 then
				return skip("road")
			end
		end
		if math.sqrt((x - PIT.x) ^ 2 + (z - PIT.z) ^ 2) < PIT.r * 1.6 + r then
			return skip("the nest pit")
		end
		if peakBase(x, z) > 0 then
			return skip("a peak")
		end
		return true
	end

	local placed = 0
	local function tick()
		placed += 1
		if placed % 50 == 0 then
			breathe()
		end
	end

	local function placeRock(kind, x, z)
		local def = ROCK_KINDS[kind]
		local s = rng:NextNumber(def.scale[1], def.scale[2])
		local r = rockSize[kind] * s
		if not open(x, z, r) or not spaceFree(x, z, r, 1.1) then
			return false
		end
		local hit = groundHit(x, z)
		if hit == nil or hit.Material == WATER or hit.Material == SALT then
			return skip("water or salt")
		end
		if hit.Normal.Y < def.slope then
			return skip("too steep")
		end
		if r > 8 and wetNear(x, z, r * 0.8) then
			return skip("water or salt")
		end
		local rock = rockKit:FindFirstChild(kind):Clone()
		rock.Name = kind
		rock:ScaleTo(s)
		rock:PivotTo(CFrame.new(x, hit.Position.Y - 0.15 * s, z) * CFrame.Angles(0, rng:NextNumber(0, 2 * math.pi), 0))
		rock:SetAttribute("Kind", kind)
		CollectionService:AddTag(rock, "DesertRock")
		rock.Parent = rockFolder
		for _, part in rock:GetChildren() do
			if part:IsA("BasePart") then
				part.CollisionFidelity = def.fidelity -- in the DataModel, or it is dropped
			end
		end
		addSpace(x, z, r)
		count(kind)
		tick()
		return true
	end

	local function placePlant(kind, x, z, inOld)
		local def = PLANT_KINDS[kind]
		local template = plantKit:FindFirstChild(kind)
		local s = rng:NextNumber(def.scale[1], def.scale[2])
		local size = template.Size * s
		local r = math.max(size.X, size.Z) * 0.4
		if not open(x, z, r, inOld) or not spaceFree(x, z, r, 0.9) then
			return false
		end
		local hit = groundHit(x, z)
		if hit == nil or NO_PLANTS[hit.Material] then
			return skip("water, salt or snow")
		end
		if hit.Normal.Y < 0.82 then
			return skip("too steep")
		end
		local foot = CFrame.new(x, hit.Position.Y, z) * CFrame.Angles(0, rng:NextNumber(0, 2 * math.pi), 0)
		local plant = template:Clone()
		plant.Name = kind
		plant.Size = size
		plant.CFrame = foot * CFrame.new(template:GetAttribute("Offset") * s)
		plant.Anchored = true
		plant.CanCollide = def.solid
		plant.CanQuery = def.solid
		plant.CanTouch = false
		plant.CastShadow = def.shadow
		plant.Color = Color3.new(1, 1, 1)
		plant.Material = Enum.Material.SmoothPlastic
		plant:SetAttribute("Offset", nil)
		plant:SetAttribute("Kind", kind)
		CollectionService:AddTag(plant, "DesertPlant")
		plant.Parent = plantFolder
		plant.CollisionFidelity = def.fidelity
		addSpace(x, z, r)
		count(kind)
		tick()
		return true
	end

	local function placeTree(kind, x, z, inOld)
		local def = TREE_KINDS[kind]
		local template = treeKit:FindFirstChild(kind)
		local s = rng:NextNumber(def.scale[1], def.scale[2])
		local crown = def.crown * s
		if not open(x, z, crown * 0.6, inOld) or not spaceFree(x, z, crown * 0.6, 1.0) then
			return false
		end
		local hit = groundHit(x, z)
		if hit == nil or NO_PLANTS[hit.Material] then
			return skip("water, salt or snow")
		end
		if hit.Normal.Y < 0.86 then
			return skip("too steep")
		end
		local foot = CFrame.new(x, hit.Position.Y, z) * CFrame.Angles(0, rng:NextNumber(0, 2 * math.pi), 0)
		local tree = template:Clone()
		tree.Name = kind
		tree.Size = template.Size * s
		tree.CFrame = foot * CFrame.new(template:GetAttribute("Offset") * s)
		tree.Anchored = true
		tree.CanCollide = false
		tree.CanQuery = false
		tree.CanTouch = false
		tree.CastShadow = true
		tree.Color = Color3.new(1, 1, 1)
		tree.Material = Enum.Material.Wood
		tree:SetAttribute("Offset", nil)
		tree:SetAttribute("Kind", kind)
		CollectionService:AddTag(tree, "DesertTree")
		local trunk = Instance.new("Part")
		trunk.Name = "Trunk"
		trunk.Shape = Enum.PartType.Cylinder
		trunk.Size = Vector3.new(def.trunk.height * s, def.trunk.across * s, def.trunk.across * s)
		trunk.CFrame = foot * CFrame.new(def.trunk.centre * s) * CFrame.Angles(0, 0, math.pi / 2)
		trunk.Anchored = true
		trunk.CanCollide = true
		trunk.CanQuery = true
		trunk.CanTouch = false
		trunk.CastShadow = false
		trunk.Transparency = 1
		trunk.Parent = tree
		tree.Parent = treeFolder
		addSpace(x, z, crown * 0.6)
		count(kind)
		tick()
		return true
	end

	local function around(cx, cz, rMin, rMax)
		local a, d = rng:NextNumber(0, 2 * math.pi), rng:NextNumber(rMin, rMax)
		return cx + math.cos(a) * d, cz + math.sin(a) * d
	end
	local function howMany(expected)
		local n = math.floor(expected)
		if rng:NextNumber() < expected - n then
			n += 1
		end
		return n
	end

	-- rivers and lakes first: their banks are the best tree spots
	for _, river in RIVERS do
		F = ALL
		for i = 3, #river.pts - 2, 4 do
			local a, b = river.pts[i - 1], river.pts[i + 1]
			local tx, tz = b[1] - a[1], b[2] - a[2]
			local len = math.sqrt(tx * tx + tz * tz)
			if len > 0 then
				for _, side in { -1, 1 } do
					if rng:NextNumber() < 0.5 then
						local d = river.hw[i] + rng:NextNumber(14, 46)
						local x, z = river.pts[i][1] - tz / len * d * side, river.pts[i][2] + tx / len * d * side
						F = cullFor(x - 20, z - 20, x + 20, z + 20)
						placeTree("Cottonwood", x, z, true)
					end
				end
			end
		end
		breathe()
	end
	for _, lakeName in { "silver", "tarn" } do
		local lake = LAKES[lakeName]
		local around_ = math.floor(2 * math.pi * (lake.rx + lake.rz) / 2 / 70)
		for k = 1, around_ do
			if rng:NextNumber() < 0.6 then
				local a = k / around_ * 2 * math.pi
				local q = rng:NextNumber(1.12, 1.35)
				local x, z = lake.at[1] + math.cos(a) * lake.rx * q, lake.at[2] + math.sin(a) * lake.rz * q
				F = cullFor(x - 20, z - 20, x + 20, z + 20)
				placeTree("Cottonwood", x, z, true)
			end
		end
	end
	workspace:SetAttribute("TerritoryProgress", 0.12)

	-- then the land, one 256-stud cell at a time
	local CELL = CHUNK * VOX
	local area = CELL * CELL * PER
	for cj = 0, NCH - 1 do
		for ci = 0, NCH - 1 do
			local x0, z0 = X0 + ci * CELL, Z0 + cj * CELL
			F = cullFor(x0 - 60, z0 - 60, x0 + CELL + 60, z0 + CELL + 60)
			local _, b = biome(x0 + CELL / 2, z0 + CELL / 2)
			local mix = MIX[b]
			local thick = 0.25 + 1.5 * ss(-0.35, 0.35, noise(x0 / 1100, z0 / 1100, 4.2))
			local function spot()
				return x0 + rng:NextNumber(0, CELL), z0 + rng:NextNumber(0, CELL)
			end
			-- cottonwood groves
			for _ = 1, howMany(mix.groves * area * thick) do
				local cx, cz = spot()
				for _ = 1, rng:NextInteger(3, 7) do
					local x, z = around(cx, cz, 0, 34)
					placeTree("Cottonwood", x, z)
				end
			end
			-- rocks, each with a little garden
			for k, kind in ROCK_ORDER do
				for _ = 1, howMany(mix.rocks[k] * area * thick) do
					local x, z = spot()
					if placeRock(kind, x, z) then
						local r = rockSize[kind]
						for _ = 1, rng:NextInteger(1, 3) do
							local px, pz = around(x, z, r * 0.9, r * 1.5 + 4)
							placePlant(mix.fillKinds[rng:NextInteger(1, #mix.fillKinds)], px, pz)
						end
					end
				end
			end
			-- cactus stands: a saguaro, young ones, barrels and grass round it
			for _ = 1, howMany(mix.stands * area * thick) do
				local cx, cz = spot()
				if placePlant("Saguaro", cx, cz) then
					for _ = 1, rng:NextInteger(0, 2) do
						local x, z = around(cx, cz, 5, 14)
						placePlant("SaguaroYoung", x, z)
					end
					for _ = 1, rng:NextInteger(1, 2) do
						local x, z = around(cx, cz, 3, 10)
						placePlant("BarrelCactus", x, z)
					end
					for _ = 1, rng:NextInteger(1, 3) do
						local x, z = around(cx, cz, 2, 12)
						placePlant("GrassTuft", x, z)
					end
				end
			end
			-- brush patches (the rattlesnakes' cover)
			for _ = 1, howMany(mix.brush * area * thick) do
				local cx, cz = spot()
				for _ = 1, rng:NextInteger(2, 4) do
					local x, z = around(cx, cz, 0, 9)
					placePlant(if rng:NextNumber() < 0.6 then "DryBrush" else "SageBush", x, z)
				end
				local x, z = around(cx, cz, 3, 12)
				placePlant("GrassTuft", x, z)
			end
			-- single plants
			for _ = 1, howMany(mix.fill * area * (0.5 + 0.5 * thick)) do
				local x, z = spot()
				placePlant(mix.fillKinds[rng:NextInteger(1, #mix.fillKinds)], x, z)
			end
			-- lone Joshua trees, sometimes a pair
			for _ = 1, howMany(mix.joshua * area * thick) do
				local x, z = spot()
				if placeTree("JoshuaTree", x, z) and rng:NextNumber() < 0.35 then
					local px, pz = around(x, z, 9, 18)
					placeTree("JoshuaTree", px, pz)
				end
			end
		end
		workspace:SetAttribute("TerritoryProgress", 0.12 + 0.88 * (cj + 1) / NCH)
		breathe()
	end

	local TRIS = { Saguaro = 3648, SaguaroYoung = 648, BarrelCactus = 1692, SageBush = 1847, DryBrush = 3350, GrassTuft = 504, JoshuaTree = 3018, Cottonwood = 4436 }
	local lines, total, tris = {}, 0, 0
	for kind, n in counts do
		table.insert(lines, kind .. " " .. n)
		total += n
		tris += n * (TRIS[kind] or 0)
	end
	table.sort(lines)
	local why = {}
	for reason, n in skipped do
		table.insert(why, reason .. " " .. n)
	end
	table.sort(why)
	workspace:SetAttribute("TerritoryReport", string.format(
		"props done in %.0f s. Old props: %d set down on the terrain, %d removed from the water, %d rocks moved out of it%s. New: %d in Workspace.TerritoryProps (%s), about %.1f M triangles in all. Spots skipped: %s",
		os.clock() - t0, moved, removed, nudged,
		if #stuck > 0 then " (still wet: " .. table.concat(stuck, ", ") .. ")" else "",
		total, table.concat(lines, ", "), tris / 1e6, table.concat(why, ", ")))
	workspace:SetAttribute("TerritoryProgress", 1)
	return workspace:GetAttribute("TerritoryReport")
end

-- ---------------------------------------------------------------- preview
-- Set _G.TerritoryPreview = N before running: nothing is written, and the
-- result is an N x N sample of the map for tools/terrain/territory_preview.py
-- (heights one base64 char each, square-root scale; top materials run-length).
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local PREVIEW_MATS = { SAND, SANDSTONE, LIMESTONE, GROUND, GRASS, LEAFY, ROCK, SLATE, BASALT, SALT, MUD, SNOW, WATER, DIRT_ROAD, HARDPAN }
local LETTER = {}
for i, m in PREVIEW_MATS do
	LETTER[m] = string.char(64 + i)
end

-- The ground at (x, z) as a build would leave it (F, rivers and lakes set for the area): the
-- ground's height, the visible top material (cliff faces and water included) and the water level.
local function surfaceAt(x: number, z: number, rivers, lakes): (number, EnumItem, number?)
	local h, top, sub, cliff, fixed = ground(x, z)
	local hx = ground(x + 4, z)
	local hz = ground(x, z + 4)
	local W
	if #rivers > 0 or #lakes > 0 then
		local h2, top2
		h2, top2, W = waterFor(x, z, rivers, lakes, h, top)
		if h2 ~= h or top2 ~= top then
			fixed = fixed or W ~= nil
		end
		h, top = h2, top2
	end
	local steep = ((hx - h) / 4) ^ 2 + ((hz - h) / 4) ^ 2
	local mat = top
	if W and W > h then
		mat = WATER
	elseif steep > 1.0 and not fixed then
		mat = cliff
	elseif steep > 0.45 and (top == GRASS or top == LEAFY or top == SNOW) then
		mat = if sub == STRATA then SANDSTONE else GROUND
	end
	if mat == STRATA then
		mat = SANDSTONE
	end
	return h, mat, W
end

local function preview(n)
	local t0 = os.clock()
	local step = SIZE / n
	local hs, ms = table.create(n * n), table.create(n * n)
	local tile = 8
	for tj = 0, n / tile - 1 do
		for ti = 0, n / tile - 1 do
			local x0, z0 = X0 + ti * tile * step, Z0 + tj * tile * step
			local x1, z1 = x0 + tile * step, z0 + tile * step
			F = cullFor(x0 - 8, z0 - 8, x1 + 8, z1 + 8)
			local rivers, lakes = chunkRivers(x0, z0, x1, z1), chunkLakes(x0, z0, x1, z1)
			for j = 0, tile - 1 do
				for i = 0, tile - 1 do
					local x, z = x0 + (i + 0.5) * step, z0 + (j + 0.5) * step
					local h, mat, W = surfaceAt(x, z, rivers, lakes)
					local y = if W and W > h then W else h
					local q = math.clamp(math.floor(math.sqrt(math.max(y + 120, 0) / 1100) * 63 + 0.5), 0, 63)
					local k = (tj * tile + j) * n + ti * tile + i + 1
					hs[k] = string.sub(B64, q + 1, q + 1)
					ms[k] = LETTER[mat] or "?"
				end
			end
		end
		breathe()
	end
	local rle, run, last = {}, 0, nil
	for k = 1, n * n + 1 do
		local m = ms[k]
		if m == last then
			run += 1
		else
			if last then
				table.insert(rle, if run > 1 then last .. run else last)
			end
			last, run = m, 1
		end
	end
	local info = {}
	for _, r in RIVERS do
		table.insert(info, string.format("%s W %d..%d (%d pts)", r.name, r.W[1], r.W[#r.W], #r.pts))
	end
	for name, l in LAKES do
		table.insert(info, string.format("lake %s W %d bank %.0f", name, l.W, l.bank))
	end
	return table.concat({
		string.format("N %d STEP %.1f X0 %d Z0 %d SECONDS %.2f", n, step, X0, Z0, os.clock() - t0),
		table.concat(info, "; "),
		table.concat(hs),
		table.concat(rle),
	}, "\n")
end

-- ---------------------------------------------------------------- sample
-- Set _G.TerritorySample = { x, z, half, step, natural } before running: nothing is written, and the
-- result is the square round (x, z) sampled every step studs, as built or (natural = true) with the
-- town sites left natural, for planning towns on the land. One grid a run: a StringValue holds under
-- 200,000 chars. Heights (water's surface where it is wet) are two base64 chars each,
-- (h + SAMPLE_FLOOR) * SAMPLE_PER_STUD; materials one PREVIEW_MATS letter each.
local SAMPLE_FLOOR = 200
local SAMPLE_PER_STUD = 2
local function sample(spec)
	local t0 = os.clock()
	local n = math.floor(2 * spec.half / spec.step)
	local x0, z0 = spec.x - spec.half, spec.z - spec.half
	local x1, z1 = x0 + n * spec.step, z0 + n * spec.step
	local lines = { string.format("SITE %d %d %d %d", x0, z0, n, spec.step) }
	do
		TOWNS_NATURAL = spec.natural == true
		F = cullFor(x0 - 8, z0 - 8, x1 + 8, z1 + 8)
		local rivers, lakes = chunkRivers(x0, z0, x1, z1), chunkLakes(x0, z0, x1, z1)
		local hs, ms = table.create(n * n), table.create(n * n)
		for j = 0, n - 1 do
			for i = 0, n - 1 do
				local h, mat, W = surfaceAt(x0 + (i + 0.5) * spec.step, z0 + (j + 0.5) * spec.step, rivers, lakes)
				local y = if W and W > h then W else h -- water shows its surface
				local q = math.clamp(math.floor((y + SAMPLE_FLOOR) * SAMPLE_PER_STUD + 0.5), 0, 64 * 64 - 1)
				table.insert(hs, string.sub(B64, q // 64 + 1, q // 64 + 1) .. string.sub(B64, q % 64 + 1, q % 64 + 1))
				table.insert(ms, LETTER[mat] or "?")
			end
		end
		table.insert(lines, table.concat(hs))
		table.insert(lines, table.concat(ms))
	end
	TOWNS_NATURAL = false
	table.insert(lines, string.format("SECONDS %.1f", os.clock() - t0))
	return table.concat(lines, "\n")
end

-- Set _G.TerritoryBiomes = N before running: nothing is written, and the result is the biome owning
-- each of N x N cells over the map, one letter each (string.char(64 + biome id)), rows north to south.
local function biomeMap(n: number): string
	local step = SIZE / n
	local rows = table.create(n)
	for j = 0, n - 1 do
		local row = table.create(n)
		for i = 0, n - 1 do
			local _, b = biome(X0 + (i + 0.5) * step, Z0 + (j + 0.5) * step)
			row[i + 1] = string.char(64 + b)
		end
		rows[j + 1] = table.concat(row)
	end
	return string.format("N %d X0 %d Z0 %d STEP %.1f\n", n, X0, Z0, step) .. table.concat(rows, "\n")
end

if _G.TerritoryBiomes then
	local n = _G.TerritoryBiomes
	_G.TerritoryBiomes = nil
	return biomeMap(n)
end

if _G.TerritorySample then
	local spec = _G.TerritorySample
	_G.TerritorySample = nil
	return sample(spec)
end

if _G.TerritoryProps then
	_G.TerritoryProps = nil
	if NO_YIELD then -- a driver from outside: straight through (a yielding Edit-mode thread may never resume)
		return props()
	end
	task.spawn(props)
	return "territory props job started"
end

if _G.TerritoryStep then
	local step = _G.TerritoryStep
	_G.TerritoryStep = nil
	local t0 = os.clock()
	if step.clear then
		Terrain:Clear()
		tintMaterials()
	end
	local total = NCH * NCH
	local last = math.min(step.first + step.count, total) - 1
	for k = step.first, last do
		if chunkInRegion(k % NCH, k // NCH) then
			buildChunk(k % NCH, k // NCH)
		end
	end
	return string.format("built chunks %d..%d of %d in %.1f s", step.first, last, total, os.clock() - t0)
end

if _G.TerritoryPreview then
	local n = _G.TerritoryPreview
	_G.TerritoryPreview = nil
	return preview(n)
end

task.spawn(run)
return string.format("territory job started: %d x %d chunks of %d studs; map x %d..%d, z %d..%d",
	NCH, NCH, CHUNK * VOX, X0, X0 + SIZE, Z0, Z0 + SIZE)
