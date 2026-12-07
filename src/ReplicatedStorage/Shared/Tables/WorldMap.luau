--[[
	WorldMap: where things are on the Meridian Territory, in world studs. The
	game reads it (zone rules, mining) and so do the terrain tools
	(tools/terrain/territory.luau and caves.luau require a clone of it in
	Studio), so a place is written down once.

	Plan coordinates are the map plan's 1400 x 1400 picture (the design doc's
	territory render, 8.78 studs a pixel, x east, y south); fromPlan turns them
	into world x, z. The plan page: claude.ai/artifact/3RNZizXW5B4ATNo86qUd4G
	(user, 2026-12-04: "lets build this").
]]

local WorldMap = {}

WorldMap.SIZE = 12288 -- studs a side
WorldMap.CENTRE_X = 1380 -- the map's middle in world studs
WorldMap.CENTRE_Z = -692
WorldMap.PLAN_PIXELS = 1400
WorldMap.STUDS_PER_PIXEL = WorldMap.SIZE / WorldMap.PLAN_PIXELS

function WorldMap.fromPlan(px: number, py: number): (number, number)
	local half = WorldMap.PLAN_PIXELS / 2
	return WorldMap.CENTRE_X + (px - half) * WorldMap.STUDS_PER_PIXEL, WorldMap.CENTRE_Z + (py - half) * WorldMap.STUDS_PER_PIXEL
end

-- ---------------------------------------------------------------- the Dead Man's Zone
-- Lawless ground (design doc p3: anyone can be attacked) round Starfall
-- Crater. User, 2026-12-04: "a deadmans zone where PVP is allowed, and its
-- full of mosnters". Its edge is an ellipse whose radius wobbles with three
-- lobes, so the border reads as a coastline, not a circle.
local ZONE_LOBES = { { 3, 0.10, 1.1 }, { 7, 0.06, 2.3 }, { 13, 0.035, 0.4 } } -- count, depth, phase
local zoneX, zoneZ = WorldMap.fromPlan(805, 490)
WorldMap.DeadMansZone = {
	x = zoneX,
	z = zoneZ,
	radiusX = 190 * WorldMap.STUDS_PER_PIXEL,
	radiusZ = 175 * WorldMap.STUDS_PER_PIXEL,
}

-- 0 at the middle, 1 on the border, above 1 outside
function WorldMap.deadMansDepth(x: number, z: number): number
	local zone = WorldMap.DeadMansZone
	local dx, dz = (x - zone.x) / zone.radiusX, (z - zone.z) / zone.radiusZ
	local angle = math.atan2(z - zone.z, x - zone.x)
	local wobble = 1
	for _, lobe in ZONE_LOBES do
		wobble += lobe[2] * math.sin(lobe[1] * angle + lobe[3])
	end
	return math.sqrt(dx * dx + dz * dz) / wobble
end

function WorldMap.inDeadMansZone(x: number, z: number): boolean
	return WorldMap.deadMansDepth(x, z) < 1
end

-- ---------------------------------------------------------------- towns
-- Every town's ground is a "town flat" (user, 2026-12-06: towns should lie on the land, not on their
-- own platforms; "as long as its flat and looks natural, then go ahead"; plan page
-- claude.ai/artifact/9tqgWo9c9EgRg4VhfSHUpb). Shared/Util/TownGround gives a town's shape;
-- tools/terrain/territory.luau levels it and eases it back into the land.
-- x, z: the middle. radius: studs to its wandering edge, or rect: the ground of a town with a
-- street plan. level: the ground's height at the middle. slope: rise per stud along x and z (at most
-- 2 %, so it reads flat; each building's lot is levelled on its own). ground: painted streets, yards and rail beds.
export type TownPaint = "street" | "yard" | "rail"
export type TownPatch = { kind: TownPaint, x0: number, x1: number, z0: number, z1: number }
export type Town = {
	name: string,
	x: number,
	z: number,
	radius: number?,
	rect: { x0: number, x1: number, z0: number, z1: number }?,
	level: number,
	slope: { x: number, z: number },
	ground: { TownPatch }?,
}

local function town(name: string, x: number, z: number, radius: number, level: number, slopeX: number, slopeZ: number): Town
	return { name = name, x = x, z = z, radius = radius, level = level, slope = { x = slopeX, z = slopeZ } }
end

WorldMap.Towns = {
	-- Built: level at 0 where its buildings, spawn and track stand. Its streets and yards were
	-- SmoothPlastic slabs (Workspace.Dustwater.Ground) until 2026-12-06; now they are painted ground.
	Dustwater = {
		name = "Dustwater",
		x = 415,
		z = -5,
		rect = { x0 = -230, x1 = 1060, z0 = -220, z1 = 210 },
		level = 0,
		slope = { x = 0, z = 0 },
		ground = {
			{ kind = "street", x0 = -156, x1 = 218, z0 = 38, z1 = 98 }, -- Main Street
			{ kind = "yard", x0 = -170, x1 = 232, z0 = -50, z1 = 170 }, -- round the two rows
			{ kind = "yard", x0 = -170, x1 = -80, z0 = -75, z1 = -50 }, -- the barn's yard
			{ kind = "yard", x0 = 186, x1 = 330, z0 = -106, z1 = -50 }, -- the depot's yard
			{ kind = "rail", x0 = 90, x1 = 1024, z0 = -185, z1 = -106 }, -- the rail bed
		},
	} :: Town,
	-- tools/terrain/town_sites.py writes the towns below (each design site moved at most 300 studs to
	-- the flattest dry ground near it, its level fitted to the natural ground): run it again after
	-- changing the land.
	-- town_sites.py: begin
	Longhorn = town("Longhorn", -2675, -938, 240, 11.4, -0.0074, -0.0125),
	Elkhorn = town("Elkhorn", -3171, -4110, 220, 83.5, -0.0169, 0.0106),
	BootHill = town("Boot Hill", 1107, -4866, 230, 43.8, -0.0080, -0.0183),
	Bonanza = town("Bonanza", 4698, -4201, 220, 83.5, -0.0025, -0.0198),
	MeridianCity = town("Meridian City", 3592, -938, 300, 14.6, 0.0184, -0.0012),
	SanLazaro = town("San Lazaro", 643, 3923, 250, 15.8, 0.0018, -0.0031),
	Perdition = town("Perdition", -2777, 3609, 200, 37.9, -0.0107, -0.0169),
	FortRansom = town("Fort Ransom", 3956, 3313, 240, 22.7, 0.0057, -0.0006),
	Waystation = town("Waystation", -95, 800, 110, 11.5, -0.0016, 0.0096),
	RelayStation = town("Relay station", 2650, -569, 120, 2.4, 0.0026, -0.0032),
	-- town_sites.py: end
}

-- ---------------------------------------------------------------- regions
-- The territory cut into region places (plan page claude.ai/artifact/2XMfAKeZnE8gBoje2kFx5G: the five
-- regions as proposed on 2026-12-06; the owner decides the final cut, so edit the outlines here).
-- Every place keeps these same world coordinates: a region place is a cut-out of the whole map, so its
-- border crossings line up with its neighbours' (user, 2026-12-06: build each region in this place and
-- port it once the places exist). A place says which region it is with the Workspace attribute
-- MapRegion (a key below); unset, it is the whole map. The map tools (tools/terrain) build only that
-- region and REGION_MARGIN studs of land past its border, so its horizon isn't a cliff edge.
-- outline: the border in world x, z, as drawn on the plan (each pair of numbers is a plan pixel).
export type Region = { name: string, outline: { { number } } }

local function region(name: string, planPoints: { number }): Region
	local outline = {}
	for i = 1, #planPoints, 2 do
		local x, z = WorldMap.fromPlan(planPoints[i], planPoints[i + 1])
		table.insert(outline, { x, z })
	end
	return { name = name, outline = outline }
end

WorldMap.Regions = {
	West = region("The West", { 0, 0, 470, 0, 470, 700, 501, 774, 470, 850, 470, 980, 0, 980 }),
	-- (900, 860) is the corner the Iron Line and the Border meet at: skipping it left a sliver in both
	Heartland = region("The Heartland", { 470, 0, 990, 0, 1045, 450, 1030, 610, 905, 655, 900, 860, 900, 1030, 470, 1030, 470, 850, 501, 774, 470, 700 }),
	IronLine = region("The Iron Line", { 990, 0, 1400, 0, 1400, 860, 900, 860, 905, 655, 1030, 610, 1045, 450 }),
	Border = region("The Border", { 450, 1030, 900, 1030, 900, 860, 1400, 860, 1400, 1400, 450, 1400 }),
	Badlands = region("The Badlands", { 0, 980, 470, 980, 470, 1030, 450, 1030, 450, 1400, 0, 1400 }),
}
WorldMap.REGION_MARGIN = 512

local function insideOutline(outline: { { number } }, x: number, z: number): boolean
	local inside = false
	local j = #outline
	for i = 1, #outline do
		local a, b = outline[i], outline[j]
		if (a[2] > z) ~= (b[2] > z) and x < (b[1] - a[1]) * (z - a[2]) / (b[2] - a[2]) + a[1] then
			inside = not inside
		end
		j = i
	end
	return inside
end

-- the key of the region (x, z) lies in, or nil off the map
function WorldMap.regionOf(x: number, z: number): string?
	for key, r in WorldMap.Regions do
		if insideOutline(r.outline, x, z) then
			return key
		end
	end
	return nil
end

-- studs from (x, z) out to the region's border: 0 inside it
function WorldMap.outsideRegion(key: string, x: number, z: number): number
	local r = WorldMap.Regions[key]
	assert(r, "WorldMap: no region " .. tostring(key))
	if insideOutline(r.outline, x, z) then
		return 0
	end
	local best = math.huge
	local outline = r.outline
	for i = 1, #outline do
		local a, b = outline[i], outline[i % #outline + 1]
		local abx, abz = b[1] - a[1], b[2] - a[2]
		local t = math.clamp(((x - a[1]) * abx + (z - a[2]) * abz) / (abx * abx + abz * abz), 0, 1)
		best = math.min(best, math.sqrt((x - a[1] - abx * t) ^ 2 + (z - a[2] - abz * t) ^ 2))
	end
	return best
end

-- ---------------------------------------------------------------- monster homes
-- Where each monster group and boss lives, replacing the demo spots round the
-- spawn (user, 2026-12-04: "Monsters move to region homes"; levels rise the
-- further you ride from Dustwater). radius: the flat pad territory.luau levels
-- there (plus its 220-stud blend). approach: the side players come from;
-- bosses idle facing it and the Judge sends the posse back there.
export type Home = { x: number, z: number, radius: number, approachX: number, approachZ: number }

local function home(px: number, py: number, radius: number, approachPx: number?, approachPy: number?): Home
	local x, z = WorldMap.fromPlan(px, py)
	local ax, az = WorldMap.fromPlan(approachPx or px, approachPy or (py + 40))
	return { x = x, z = z, radius = radius, approachX = ax, approachZ = az }
end

WorldMap.Homes = {
	Coyotes = home(555, 935, 60), -- level 4: the open range south of Dustwater
	Gunslingers = home(652, 881, 50), -- 5: the Sundown Gang's camp under the southern mesas
	Scorpions = home(759, 770, 60), -- 6, the Mother 18: the salt flats, west of the queen's pit
	Snakes = home(822, 795, 50), -- 8, the Giant 20: Rattlesnake Canyon's east rim, below the trestles
	Wolves = home(330, 330, 60), -- 10: Timberline's pines
	Tarantulas = home(1150, 900, 50), -- 14: a burrow field in the saguaro desert
	DireWolf = home(300, 1040, 60), -- 22: the badland hoodoos
	SnakeBoss = home(802, 975, 70, 800, 900), -- Old Rattlebarrel, 25: where the canyon opens at its south end
	Judge = home(565, 300, 80, 600, 380), -- The Judge, 40: a water hole in the bluffs below Boot Hill
}

-- ---------------------------------------------------------------- caves
-- User, 2026-12-04: "build a cave entrance, players will be able to go into
-- the cave to mine for ores and stuff". Hollow Mesa stands north-west of
-- Dustwater; its cave runs north from a mouth in the south cliff through
-- three chambers, richer the deeper you go.
--
-- path: the tunnel's centre line from the mouth inward, { x, z, radius, rise }
-- (rise = floor height over the mouth's floor). chambers: wide rooms carved
-- round a point, each with its ore and how many veins line its walls.
export type CavePoint = { x: number, z: number, radius: number, rise: number }
export type Chamber = {
	name: string,
	x: number,
	z: number,
	radius: number, -- studs from the middle to the wall
	height: number, -- floor to ceiling
	rise: number,
	ore: string, -- Items id of what its veins give
	veins: number,
}
export type Cave = {
	name: string,
	carved: boolean, -- false: its mesa stands solid, no tunnels, no mouth, no veins
	mesa: { x: number, z: number, halfX: number, halfZ: number, height: number },
	mouth: { x: number, z: number }, -- outside the cliff, where the floor height is read
	path: { CavePoint },
	chambers: { Chamber },
	branches: { { CavePoint } }, -- side tunnels, each starting from a path point
}

local mesaX, mesaZ = WorldMap.fromPlan(440, 580)
local function at(dx: number, dz: number): (number, number)
	return mesaX + dx, mesaZ + dz
end
local function point(dx: number, dz: number, radius: number, rise: number): CavePoint
	local x, z = at(dx, dz)
	return { x = x, z = z, radius = radius, rise = rise }
end
local function chamber(name: string, dx: number, dz: number, radius: number, height: number, rise: number, ore: string, veins: number): Chamber
	local x, z = at(dx, dz)
	return { name = name, x = x, z = z, radius = radius, height = height, rise = rise, ore = ore, veins = veins }
end

-- the mouth sits out on the slope below the cliff: the mesa's rough outline
-- reaches past its nominal half-size (territory.luau mesaLift)
local mouthX, mouthZ = at(0, 300)
WorldMap.Caves = {
	HollowMesa = {
		name = "Hollow Mesa",
		-- user, 2026-12-06: keep the mesa, not as the cave mouth; caves get a style of their own later
		carved = false,
		mesa = { x = mesaX, z = mesaZ, halfX = 230, halfZ = 200, height = 110 },
		mouth = { x = mouthX, z = mouthZ },
		path = {
			point(0, 300, 11, 0),
			point(0, 228, 11, 0),
			point(0, 175, 10, 0),
			point(18, 120, 10, 1),
			point(30, 70, 11, 2), -- the Copper Gallery
			point(-20, 20, 10, 2),
			point(-75, -20, 11, 3), -- the Silver Hall
			point(-50, -80, 10, 1),
			point(5, -120, 9, -4),
			point(25, -140, 10, -6), -- the Gold Pocket
		},
		chambers = {
			chamber("Copper Gallery", 32, 68, 34, 18, 2, "CopperOre", 7),
			chamber("Silver Hall", -88, -24, 46, 22, 3, "SilverOre", 9),
			chamber("Gold Pocket", 30, -146, 26, 15, -6, "GoldOre", 4),
		},
		branches = {
			{ point(-75, -20, 10, 3), point(-140, 15, 9, 4), point(-170, 45, 8, 5) },
		},
	} :: Cave,
}

-- ---------------------------------------------------------------- mesas and buttes
-- Every mesa on the map, read by the terrain tools (territory.luau: where to keep the ground
-- natural and steer rivers round) and by tools/terrain/place_landforms.luau (which model stands
-- there). User, 2026-12-05: replace the voxel mesas with the painted rock-kit mesas ("okay lets
-- do it"). halfX, halfZ, height: the cliff line's half footprint and height, studs. model: the
-- mesa version (art/rocks/Mesas_<version>.glb, tools/terrain/mountains.py) and yaw in quarter turns; nil keeps a
-- voxel mesa, which place_landforms.luau rings with kit cliffs (Hollow Mesa: the user likes it as it is).
export type Mesa = { x: number, z: number, halfX: number, halfZ: number, height: number, model: string?, yaw: number }

local function mesa(x: number, z: number, halfX: number, halfZ: number, height: number, model: string?, yaw: number?): Mesa
	return { x = x, z = z, halfX = halfX, halfZ = halfZ, height = height, model = model, yaw = yaw or 0 }
end

local function planMesa(px: number, py: number, halfX: number, halfZ: number, height: number, model: string): Mesa
	local x, z = WorldMap.fromPlan(px, py)
	return mesa(x, z, halfX, halfZ, height, model)
end

local hollow = WorldMap.Caves.HollowMesa.mesa
WorldMap.Mesas = {
	NorthWestWest = mesa(-536, -2051, 103, 278, 120, "MesaLong", 90), -- west of the river
	NorthWestEast = mesa(-83, -2022, 175, 307, 140, "MesaWide", 90), -- east of the river
	NorthWestSouth = mesa(-69, -1256, 190, 161, 100, "MesaWide"),
	North = mesa(809, -2270, 278, 234, 110, "MesaWide"),
	SmallButte = mesa(868, -1510, 161, 146, 80, "Butte"),
	CraterMesa = mesa(3062, -2343, 248, 220, 130, "MesaWide"), -- by Starfall Crater
	SundownMesa = mesa(955, 1190, 400, 260, 120, "MesaHuge"), -- the Sundown hideout's mesas
	SundownEast = mesa(1687, 1110, 278, 248, 110, "MesaWide"),
	-- Saguaro Basin's low red buttes
	SaguaroA = planMesa(1100, 1085, 260, 220, 80, "LowButte"),
	SaguaroB = planMesa(1310, 1125, 520, 340, 95, "MesaHuge"),
	SaguaroC = planMesa(995, 1260, 430, 400, 75, "MesaHuge"),
	SaguaroD = planMesa(1165, 1230, 300, 180, 60, "LowButte"),
	SaguaroE = planMesa(1195, 1285, 220, 170, 70, "LowButte"),
	HollowMesa = mesa(hollow.x, hollow.z, hollow.halfX, hollow.halfZ, hollow.height),
}

-- Each mesa version's cliff line as built (mountains.py MESA_VERSIONS): halfX, halfZ, height.
-- place_landforms.luau stretches a version by the mesa's size over these.
WorldMap.MesaVersions = {
	MesaHuge = { halfX = 420, halfZ = 340, height = 90 },
	MesaWide = { halfX = 230, halfZ = 200, height = 120 },
	MesaLong = { halfX = 290, halfZ = 120, height = 130 },
	Butte = { halfX = 150, halfZ = 120, height = 75 },
	LowButte = { halfX = 260, halfZ = 200, height = 65 },
}

-- ---------------------------------------------------------------- canyons
-- A canyon's centre line (world studs, north to south), the half width of its sand track, and how
-- far out each wall's cliff line stands. territory.luau carves a flat floor out to the cliff lines
-- and a steep voxel wall just behind them; tools/terrain/place_landforms.luau stands the cliff kit
-- on those lines, each piece sized to the wall behind it. Between them lie the kit's slopes of
-- fallen rock (about 62 studs for a tall cliff), so cliffAt must leave the track clear of both.
export type Canyon = { path: { { number } }, floorHalf: number, cliffAt: number }
WorldMap.Canyons = {
	-- from inside Starfall Crater's south wall, south past the trestle and Old Rattler's lair
	Rattlesnake = {
		path = { { 2155, -1248 }, { 2141, -692 }, { 2111, -107 }, { 2185, 478 }, { 2228, 1063 }, { 2258, 1532 } },
		floorHalf = 26,
		cliffAt = 96,
	} :: Canyon,
}

-- ---------------------------------------------------------------- lakes
-- Each lake's centre, radii and depth, studs. territory.luau carves it (its water level from the
-- lowest bank round it, or from the river for a lake on one) and eases a sand beach round it;
-- tools/terrain/place_landforms.luau scatters beach stones along the waterline.
export type Lake = { x: number, z: number, rx: number, rz: number, depth: number, river: number? }

local function planLake(px: number, py: number, rx: number, rz: number, depth: number, river: number?): Lake
	local x, z = WorldMap.fromPlan(px, py)
	return { x = x, z = z, rx = rx, rz = rz, depth = depth, river = river }
end

WorldMap.Lakes = {
	silver = planLake(245, 230, 632, 404, 26), -- Silver Lake, the Sweetwater's source
	tarn = planLake(1300, 45, 200, 170, 18), -- up in the Sawtooth Sierra
	gap = planLake(1196, 400, 170, 320, 16, 1), -- on the Rio Lazaro (river 1)
}

-- ---------------------------------------------------------------- peaks
-- The edge ranges' peaks (art/rocks/Kit_<model>.glb), a row along each range's inner foot (0.7
-- of its depth in from the edge, territory.luau EDGES), clear of the corners, the rivers, the
-- lakes, the town sites and each other: granite on the Sawtooth Sierra (north) and Ponderosa
-- Ridges (west), red sandstone on the Red Rock Range (east). territory.luau keeps the range's
-- lift off each footprint, so a peak stands on the plains with its back in the range (set into
-- the range's slope, the range swallowed its uphill side: 2026-12-06), and plants no props on it;
-- tools/terrain/place_landforms.luau stands the model there. scale: of the built peak; yaw: degrees.
export type Peak = { x: number, z: number, scale: number, yaw: number, model: string }

local function peak(x: number, z: number, scale: number, yaw: number, model: string?): Peak
	return { x = x, z = z, scale = scale, yaw = yaw, model = model or "GranitePeak" }
end

-- The built peaks (mountains.py peak_blocks; GranitePeak and RedPeak share the size): half
-- footprint with the slope round the foot, and height.
WorldMap.PeakVersion = { half = 250, height = 296 }

WorldMap.Peaks = {
	peak(-4046, -6075, 1.27, 138),
	peak(-3394, -6103, 1.36, 178),
	peak(-2805, -6191, 1.34, 232),
	peak(-2118, -6272, 1.36, 238),
	peak(-1504, -6147, 1.36, 323),
	peak(-837, -6107, 1.50, 259),
	peak(-160, -6056, 1.49, 203),
	peak(359, -6230, 1.59, 84),
	peak(975, -6200, 1.34, 198),
	peak(1729, -6253, 1.37, 0),
	peak(2332, -6040, 1.26, 327),
	peak(2924, -6114, 1.31, 301),
	peak(3571, -6104, 1.43, 262),
	peak(4304, -6259, 1.32, 150),
	peak(4937, -5993, 1.60, 268),
	peak(5568, -5836, 1.28, 244),
	peak(6893, -5575, 1.49, 60),
	-- Red Rock Range (east)
	peak(6641, -4764, 1.48, 159, "RedPeak"),
	peak(6684, -4095, 1.26, 310, "RedPeak"),
	peak(6773, -3398, 1.36, 328, "RedPeak"),
	peak(6904, -2682, 1.44, 325, "RedPeak"),
	peak(6985, -2188, 1.48, 207, "RedPeak"),
	peak(6931, -1508, 1.32, 122, "RedPeak"),
	peak(6887, -880, 1.46, 313, "RedPeak"),
	peak(6755, -158, 1.48, 249, "RedPeak"),
	peak(6881, 379, 1.29, 326, "RedPeak"),
	peak(6914, 1121, 1.59, 318, "RedPeak"),
	peak(7027, 1664, 1.34, 27, "RedPeak"),
	peak(6817, 2374, 1.47, 317, "RedPeak"),
	peak(6834, 3071, 1.45, 51, "RedPeak"),
	peak(6758, 3533, 1.38, 340, "RedPeak"),
	-- Ponderosa Ridges (west)
	peak(-4125, -5334, 1.49, 274, "GranitePeak"),
	peak(-4093, -4631, 1.38, 60, "GranitePeak"),
	peak(-4062, -4034, 1.33, 265, "GranitePeak"),
	peak(-4110, -1521, 1.27, 105, "GranitePeak"),
	peak(-4195, -149, 1.27, 162, "GranitePeak"),
	peak(-4202, 442, 1.48, 28, "GranitePeak"),
	peak(-4273, 1001, 1.31, 110, "GranitePeak"),
	peak(-4043, 1748, 1.54, 44, "GranitePeak"),
	peak(-4106, 2412, 1.26, 130, "GranitePeak"),
	peak(-4068, 2935, 1.58, 332, "GranitePeak"),
	peak(-4279, 3590, 1.39, 152, "GranitePeak"),
}

-- ---------------------------------------------------------------- cliff lines
-- Cliffs along a line on open ground, stood by tools/terrain/place_landforms.luau as a chain of
-- the kit's modules (classed and stretched to the wall behind each), facing `faces` (a world
-- direction). The Sundown Cliffs' foot (territory.luau EDGES[4], sampled every 256 studs), stopped
-- 150 studs short of the Rio Lazaro so a cliff never walls in the river; territory.luau makes the
-- wall behind it as tall as the kit and steep.
export type CliffLine = { path: { { number } }, faces: { number } }
WorldMap.CliffLines = {
	Sundown = {
		path = { { -2016, 4988 }, { -1760, 5083 }, { -1504, 5053 }, { -1248, 4929 }, { -992, 4825 }, { -736, 4807 }, { -480, 4820 }, { -224, 4772 }, { 32, 4665 }, { 288, 4602 }, { 544, 4664 }, { 800, 4805 }, { 1056, 4900 }, { 1312, 4888 }, { 1568, 4833 }, { 1824, 4831 }, { 2080, 4879 }, { 2336, 4881 }, { 2592, 4772 }, { 2848, 4611 }, { 3104, 4523 }, { 3360, 4558 }, { 3616, 4637 }, { 3872, 4661 }, { 4128, 4627 }, { 4384, 4629 }, { 4640, 4722 }, { 4896, 4840 }, { 5152, 4865 }, { 5408, 4765 }, { 5664, 4632 }, { 5920, 4572 }, { 6176, 4585 }, { 6432, 4576 }, { 6688, 4494 } },
		faces = { 0, -1 }, -- north, into the map
	} :: CliffLine,
}

return WorldMap
