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

	  north (-z)   Timberline (forest, Silver Lake) | Boot Hill (dry bluffs) | Lost Mountains (peaks, snow)
	  middle       Tallgrass (prairie)              | Dustwater + Salt Flats | Iron Line (rolling hills)
	  south (+z)   Badlands (terraced hoodoos)      | San Lazaro (green river valley) | Saguaro Basin (desert, red buttes)

	The map sits so the Dustwater already built is where the doc puts it, on
	the Sweetwater River at the west edge of the Salt Flats. Everything the
	game already uses near the spawn (the town, the rail, the test dens and
	boss arenas, the look-test street, the monster preview floor) stays on
	flat ground at y = 0 (FLAT).

	HOW: like Roblox's own terrain generator: a noise height field per biome,
	blended at the borders, landforms stamped on top (mesas, the crater, the
	canyon, salt flats, dunes, the nest pit, town pads, roads), rivers and
	lakes carved last, written 256 studs at a time with WriteVoxels. The
	terrain is a shell: each chunk is solid from a little below its lowest
	point up to the surface, nothing deeper (less memory; nothing sees under).

	RUN: paste the whole file into execute_luau (Edit). It starts a background
	job and returns at once; workspace attribute TerritoryProgress goes 0 to 1
	and TerritoryReport holds the summary. Running again clears the terrain
	first. At the end the old grey Baseplate is hidden (kept, so nothing that
	names it breaks).

	Two other modes, set before running the file:
	  _G.TerritoryProps = true   rocks, plants and trees over the built
	                             terrain (see "props" below; same attributes)
	  _G.TerritoryPreview = 128  writes nothing, returns a top-down sample for
	                             territory_preview.py (picture beside the doc)

	Timberline's trees are cottonwood groves for now: the cottonwood is about
	4,400 triangles, too heavy for a real forest; a light pine is the next
	asset for it.
]]

local Terrain = workspace.Terrain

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
	[BASALT] = { 66, 62, 74 },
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

-- ---------------------------------------------------------------- regions (biomes)
local TIMBER, BOOT, PEAKS, PRAIRIE, LAUNCH, IRON, BADLANDS, LAZARO, SAGUARO = 1, 2, 3, 4, 5, 6, 7, 8, 9
local GRID = { { TIMBER, BOOT, PEAKS }, { PRAIRIE, LAUNCH, IRON }, { BADLANDS, LAZARO, SAGUARO } }
local BLEND = 0.045 -- share of the map each side of a region border (about 550 studs)

local HEIGHT = {
	[TIMBER] = function(x, z)
		return 70 + 80 * fbm(x, z, 1100, 3, 11) + 30 * fbm(x, z, 380, 2, 12)
	end,
	[BOOT] = function(x, z)
		return 34 + 70 * ridged(x, z, 900, 3, 21) + 14 * fbm(x, z, 300, 2, 22)
	end,
	[PEAKS] = function(x, z)
		return 150 + 560 * ridged(x, z, 1500, 5, 31) + 30 * fbm(x, z, 260, 2, 32)
	end,
	[PRAIRIE] = function(x, z)
		return 14 + 24 * fbm(x, z, 1500, 3, 41) + 8 * fbm(x, z, 420, 2, 42)
	end,
	[LAUNCH] = function(x, z)
		return 5 + 10 * fbm(x, z, 800, 3, 51) + 3 * fbm(x, z, 220, 2, 52)
	end,
	[IRON] = function(x, z)
		return 22 + 32 * fbm(x, z, 1300, 3, 61) + 10 * fbm(x, z, 400, 2, 62)
	end,
	[BADLANDS] = function(x, z)
		local h = 36 + 70 * fbm(x, z, 900, 3, 71)
		local hp = noise(x / 38, z / 38, 7.7) -- hoodoo pillars
		if hp > 0.36 then
			h += (hp - 0.36) * 230
		end
		return terrace(h, 14, 0.3)
	end,
	[LAZARO] = function(x, z)
		return 7 + 10 * fbm(x, z, 1200, 3, 81) + 4 * fbm(x, z, 350, 2, 82)
	end,
	[SAGUARO] = function(x, z)
		return 9 + 12 * fbm(x, z, 1300, 3, 91) + 5 * fbm(x, z, 400, 2, 92)
	end,
}
-- top, sub (under the top two voxels), cliff (steep faces)
local MATS = {
	[TIMBER] = { LEAFY, GROUND, ROCK },
	[BOOT] = { SAND, STRATA, STRATA },
	[PEAKS] = { ROCK, ROCK, SLATE },
	[PRAIRIE] = { GRASS, GROUND, GROUND },
	[LAUNCH] = { SAND, STRATA, STRATA },
	[IRON] = { SAND, GROUND, ROCK },
	[BADLANDS] = { SAND, STRATA, STRATA },
	[LAZARO] = { SAND, GROUND, SANDSTONE },
	[SAGUARO] = { SAND, STRATA, STRATA },
}

local function axisWeights(t)
	local a = ss(1 / 3 - BLEND, 1 / 3 + BLEND, t)
	local b = ss(2 / 3 - BLEND, 2 / 3 + BLEND, t)
	return 1 - a, a - b, b
end

-- the blended biome height, the strongest biome, and the edge ridge
local function biome(x, z)
	local u = (x - X0) / SIZE + 0.035 * noise(x / 1800, z / 1800, 101.3) + 0.012 * noise(x / 500, z / 500, 102.9)
	local v = (z - Z0) / SIZE + 0.035 * noise(x / 1800, z / 1800, 103.7) + 0.012 * noise(x / 500, z / 500, 104.1)
	local c1, c2, c3 = axisWeights(u)
	local r1, r2, r3 = axisWeights(v)
	local cw, rw = { c1, c2, c3 }, { r1, r2, r3 }
	local h, best, bestW = 0, LAUNCH, -1
	for r = 1, 3 do
		local wr = rw[r]
		if wr > 0.001 then
			for c = 1, 3 do
				local w = wr * cw[c]
				if w > 0.001 then
					local b = GRID[r][c]
					h += w * HEIGHT[b](x, z)
					-- dither the border so materials interleave instead of meeting on a line
					local jitter = w + 0.12 * noise(x / 70, z / 70, b * 9.1)
					if jitter > bestW then
						bestW, best = jitter, b
					end
				end
			end
		end
	end
	-- the world's edge: a ring of high ground (the rivers cut gorges through it)
	local d = math.min(x - X0, X0 + SIZE - x, z - Z0, Z0 + SIZE - z)
	if d < 560 then
		local e = ss(560, 0, d)
		h += 360 * e ^ 1.4 * (0.75 + 0.5 * noise(x / 300, z / 300, 5.5))
	end
	return h, best
end

-- ---------------------------------------------------------------- landforms
-- Existing game ground, kept flat at y = 0: the town, the rail and depot, the
-- test dens and boss arenas (Judge water hole (220,-380), snake boss (0,-380),
-- tarantula (150,-120), dens near the spawn), the look-test street and the
-- monster preview floor (495..705).
local FLAT = { x0 = -230, x1 = 1100, z0 = -470, z1 = 770, fall = 240 }

local function rectDist(x, z, r)
	local dx = math.max(r.x0 - x, 0, x - r.x1)
	local dz = math.max(r.z0 - z, 0, z - r.z1)
	return math.sqrt(dx * dx + dz * dz)
end

-- Salt Flats: the white pan east of town (launch render x 560..1250, y 640..1200)
local function rectSigned(x, z, r) -- negative inside
	if x >= r.x0 and x <= r.x1 and z >= r.z0 and z <= r.z1 then
		return -math.min(x - r.x0, r.x1 - x, z - r.z0, r.z1 - z)
	end
	return rectDist(x, z, r)
end
local SALTPAN = { x0 = 970, x1 = 2990, z0 = -868, z1 = 772 }
-- Dunes at the pan's south-east corner (launch render 1090..1260, 980..1170)
local DUNES = { cx = 2770, cz = 410, rx = 330, rz = 320 }
-- Open range: the grass south of town, between the river and the southern mesas
local RANGE = { x0 = -300, x1 = 520, z0 = 840, z1 = 1750 }

-- Mesas and buttes: x, z, half-x, half-z, height (launch render, page 3)
local MESAS = {
	{ -536, -2051, 103, 278, 120 }, -- north-west, west of the river (10..80, 140..330)
	{ -83, -2022, 175, 307, 140 }, -- north-west, east of the river (140..260, 150..350)
	{ -69, -1256, 190, 161, 100 }, -- (140..270, 450..560)
	{ 809, -2270, 278, 234, 110 }, -- north (410..600, 80..240)
	{ 868, -1510, 161, 146, 80 }, -- the small butte (470..580, 370..470)
	{ 3062, -2343, 248, 220, 130 }, -- by the crater (1190..1360, 60..210)
	{ 955, 1190, 400, 260, 120 }, -- southern mesas (Sundown hideout), kept clear of the flat test ground
	{ 1687, 1110, 278, 248, 110 }, -- southern mesas, east
	-- Saguaro Basin's red buttes (territory render)
	{ T(1100, 1085)[1], T(1100, 1085)[2], 260, 220, 80 },
	{ T(1310, 1125)[1], T(1310, 1125)[2], 520, 340, 95 },
	{ T(995, 1260)[1], T(995, 1260)[2], 430, 400, 75 },
	{ T(1165, 1230)[1], T(1165, 1230)[2], 300, 180, 60 },
	{ T(1195, 1285)[1], T(1195, 1285)[2], 220, 170, 70 },
	-- Iron Line's east escarpment buttes
	{ T(1300, 600)[1], T(1300, 600)[2], 300, 520, 110 },
}
-- Starfall Crater (launch render centre 1055,375, radius 180 px)
local CRATER = { x = 2419, z = -1641, r = 530 }
-- Rattlesnake Canyon: from inside the crater's south wall, south past the trestle and Old Rattler's lair
local CANYON = { { 2155, -1248 }, { 2141, -692 }, { 2111, -107 }, { 2185, 478 }, { 2228, 1063 }, { 2258, 1532 } }
-- The Scorpion Queen's nest: a pit in the pan (launch render 780,1105)
local PIT = { x = 1614, z = 495, r = 48, depth = 34 }

-- Town sites for the regions to come, flattened (territory render labels)
local PADS = {
	{ "Longhorn", T(238, 672), 240 },
	{ "Elkhorn", T(210, 322), 220 },
	{ "Boot Hill", T(686, 196), 230 },
	{ "Bonanza", T(1078, 266), 220 },
	{ "Meridian City", T(952, 672), 300 },
	{ "San Lazaro", T(616, 1260), 250 },
	{ "Perdition", T(215, 1190), 200 },
	{ "Fort Ransom", T(1022, 1162), 240 },
	{ "Waystation", { -95, 800 }, 110 },
	{ "Relay station", L(1134, 742), 120 },
}
-- Dirt roads between them (caravan routes)
local function P(name)
	for _, p in PADS do
		if p[1] == name then
			return p[2]
		end
	end
	error(name)
end
local ROADS = {
	{ { 335, 60 }, { 1500, -300 }, P("Relay station"), P("Meridian City") },
	{ { -175, 60 }, { -1200, -500 }, P("Longhorn"), { -2850, -2600 }, P("Elkhorn") },
	{ { 100, -470 }, { 330, -2100 }, { 700, -3500 }, P("Boot Hill") },
	{ { 100, 770 }, P("Waystation"), { 200, 2400 }, P("San Lazaro") },
	{ P("San Lazaro"), { -1200, 3900 }, P("Perdition") },
	{ P("San Lazaro"), { 2400, 3600 }, P("Fort Ransom") },
	{ P("Meridian City"), { 4300, -2600 }, P("Bonanza") },
	{ P("Meridian City"), { 4100, 1200 }, P("Fort Ransom") },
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
local LAKES = {
	silver = { at = T(245, 230), rx = 632, rz = 404, depth = 26 },
	tarn = { at = T(1300, 45), rx = 200, rz = 170, depth = 18 },
	gap = { at = T(1196, 400), rx = 170, rz = 320, depth = 16, river = 1 }, -- a lake on the Rio Lazaro
}

-- ---------------------------------------------------------------- the ground (no water)
local function mesaLift(x, z, m)
	local dx, dz = math.abs(x - m[1]) / m[3], math.abs(z - m[2]) / m[4]
	local rn = (dx ^ 3 + dz ^ 3) ^ (1 / 3) * (1 + 0.1 * noise(x / 60, z / 60, m[1] * 0.01))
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
local ALL = { mesas = MESAS, pads = PADS, roads = {}, crater = true, canyon = true, pit = true, dunes = true, salt = true, range = true }
for _, r in ROADS do
	for i = 1, #r - 1 do
		table.insert(ALL.roads, { r[i], r[i + 1] })
	end
end
local F = ALL

local function boxHit(x0, z0, x1, z1, bx0, bz0, bx1, bz1)
	return x1 >= bx0 and x0 <= bx1 and z1 >= bz0 and z0 <= bz1
end
local function cullFor(x0, z0, x1, z1)
	local f = { mesas = {}, pads = {}, roads = {} }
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
		if boxHit(x0, z0, x1, z1, math.min(a[1], b[1]) - 130, math.min(a[2], b[2]) - 130, math.max(a[1], b[1]) + 130, math.max(a[2], b[2]) + 130) then
			f.canyon = true
		end
	end
	f.pit = boxHit(x0, z0, x1, z1, PIT.x - 80, PIT.z - 80, PIT.x + 80, PIT.z + 80)
	f.dunes = boxHit(x0, z0, x1, z1, DUNES.cx - DUNES.rx * 1.35, DUNES.cz - DUNES.rz * 1.35, DUNES.cx + DUNES.rx * 1.35, DUNES.cz + DUNES.rz * 1.35)
	f.salt = boxHit(x0, z0, x1, z1, SALTPAN.x0 - 270, SALTPAN.z0 - 270, SALTPAN.x1 + 270, SALTPAN.z1 + 270)
	f.range = boxHit(x0, z0, x1, z1, RANGE.x0 - 100, RANGE.z0 - 100, RANGE.x1 + 100, RANGE.z1 + 100)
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
	elseif b == IRON then
		local n = noise(x / 160, z / 160, 8.8)
		if n > 0.3 then
			top = GRASS
		elseif n < -0.15 then
			top = GROUND
		end
	elseif b == TIMBER then
		local n = noise(x / 140, z / 140, 9.9)
		if n > 0.3 then
			top = GRASS
		elseif n < -0.32 then
			top = GROUND
		end
	elseif b == BOOT then
		if noise(x / 150, z / 150, 6.6) > 0.2 then
			top = GROUND
		end
	elseif b == BADLANDS then
		if noise(x / 120, z / 120, 6.1) > 0.15 then
			top = SANDSTONE
		end
	elseif b == PEAKS then
		if h < 240 then
			top = if noise(x / 120, z / 120, 4.4) > 0 then GROUND else LEAFY
		elseif h > 520 + 60 * noise(x / 220, z / 220, 2.2) then
			top = SNOW
		end
	elseif b == SAGUARO or b == LAUNCH then
		if noise(x / 130, z / 130, 7.1) > 0.33 then
			top = GROUND
		end
	end

	-- Salt Flats: the pan, level at 0
	if F.salt then
		local sd = rectSigned(x, z, SALTPAN) - 90 * noise(x / 260, z / 260, 12.5)
		if sd < 160 then
			local w = ss(160, 0, sd)
			h = lerp(h, 0, w)
			if sd < 0 then
				top, fixedTop = SALT, true
			end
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
	-- Open range grass
	if F.range and rectSigned(x, z, RANGE) - 80 * noise(x / 200, z / 200, 13.1) < 0 then
		top = if noise(x / 90, z / 90, 13.7) > 0.25 then LEAFY else GRASS
	end
	-- Mesas and buttes
	for _, m in F.mesas do
		if math.abs(x - m[1]) < m[3] * 1.6 and math.abs(z - m[2]) < m[4] * 1.6 then
			local lift, onTop = mesaLift(x, z, m)
			if lift then
				local base = 0.5 * h
				if base + lift > h then
					h = base + lift
					sub, cliff = STRATA, STRATA
					if onTop then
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
		if d < 120 then
			local along = (i - 1 + t) / (#CANYON - 1)
			local floor = lerp(-60, -95, ss(0, 0.6, along))
			floor = lerp(floor, h - 6, ss(0.82, 1.0, along))
			local s = ss(26, 84 + 30 * noise(x / 120, z / 120, 17.7), d)
			s = terrace(s * 5, 1, 0.4) / 5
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
	-- Town pads
	for _, p in F.pads do
		local d = math.sqrt((x - p[2][1]) ^ 2 + (z - p[2][2]) ^ 2)
		if d < p[3] + 220 and p.h then
			h = lerp(h, p.h, ss(p[3] + 220, p[3], d))
			if d < p[3] then
				top, fixedTop = if noise(x / 40, z / 40, 18.8) > 0.1 then GROUND else SAND, true
			end
		end
	end
	-- The flat test ground round the spawn (wins over everything above)
	local fd = rectDist(x, z, FLAT)
	if fd < FLAT.fall then
		h = lerp(h, 0, ss(FLAT.fall, 0, fd))
		if fd <= 0 then
			top, fixedTop = SAND, true
		end
	end
	-- Roads (paint only)
	for _, r in F.roads do
		local d = polyDist(x, z, r)
		if d < ROAD_HALF + 4 * noise(x / 30, z / 30, 19.9) then
			top, fixedTop = GROUND, true
			break
		end
	end
	return h, top, sub, cliff, fixedTop, b
end

-- pad heights: the ground at each pad's middle
for _, p in PADS do
	p.h = (biome(p[2][1], p[2][2]))
	if p[1] == "Waystation" or p[1] == "Relay station" then
		p.h = 0 -- on the flat ground and the salt pan
	end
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
				top = if best > hw * 0.7 then MUD else SAND
			else
				local bw = math.clamp(30 + (h - Lv) * 0.9, 30, 380)
				if best < hw + bw then
					local s = ss(hw, hw + bw, best)
					local target = math.max(Wv + 2, math.min(h, Lv + 4))
					h = lerp(target, h, s)
					if best < hw + 40 and top ~= SNOW then
						top = LEAFY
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
			top = if q > 0.8 then SAND else MUD
		elseif q < 1.3 then
			local s = ss(1, 1.3, q)
			local target = math.max(lake.W + 2, math.min(h, lake.bank + 4))
			h = lerp(target, h, s)
			if q < 1.12 then
				top = SAND
			elseif top ~= SNOW then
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
local function run()
	local t0 = os.clock()
	workspace:SetAttribute("TerritoryProgress", 0)
	workspace:SetAttribute("TerritoryReport", "running")
	Terrain:Clear()
	for mat, c in COLOURS do
		Terrain:SetMaterialColor(mat, Color3.fromRGB(c[1], c[2], c[3]))
	end
	Terrain.WaterColor = WATER_COLOUR
	local voxels, done = 0, 0
	for cj = 0, NCH - 1 do
		for ci = 0, NCH - 1 do
			local ok, err = pcall(function()
				voxels += buildChunk(ci, cj) * CHUNK * CHUNK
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
local MIX = {
	[TIMBER] = { rocks = { 5, 2.5, 1, 0, 0 }, stands = 0, brush = 2, fill = 30, fillKinds = { "GrassTuft", "SageBush", "GrassTuft" }, joshua = 0, groves = 9 },
	[BOOT] = { rocks = { 8, 4, 4, 0.3, 0.5 }, stands = 2, brush = 10, fill = 30, fillKinds = { "SageBush", "GrassTuft", "DryBrush" }, joshua = 6, groves = 0 },
	[PEAKS] = { rocks = { 8, 5, 3, 0, 0 }, stands = 0, brush = 0, fill = 10, fillKinds = { "GrassTuft", "SageBush" }, joshua = 0, groves = 1.5 },
	[PRAIRIE] = { rocks = { 2.5, 1.2, 0, 0, 0 }, stands = 0, brush = 2, fill = 35, fillKinds = { "GrassTuft", "GrassTuft", "SageBush" }, joshua = 0, groves = 1.5 },
	[LAUNCH] = { rocks = { 6, 3, 1.5, 0.2, 0.3 }, stands = 8, brush = 10, fill = 30, fillKinds = { "GrassTuft", "SageBush", "BarrelCactus" }, joshua = 10, groves = 0 },
	[IRON] = { rocks = { 4.5, 2, 1, 0, 0.15 }, stands = 1.5, brush = 7, fill = 35, fillKinds = { "GrassTuft", "SageBush", "GrassTuft" }, joshua = 2.5, groves = 1 },
	[BADLANDS] = { rocks = { 6, 4, 10, 0.6, 0.6 }, stands = 2.5, brush = 9, fill = 18, fillKinds = { "DryBrush", "SageBush", "BarrelCactus" }, joshua = 3, groves = 0 },
	[LAZARO] = { rocks = { 3, 1.5, 0.6, 0, 0 }, stands = 3, brush = 5, fill = 35, fillKinds = { "GrassTuft", "SageBush", "GrassTuft" }, joshua = 1.5, groves = 1.5 },
	[SAGUARO] = { rocks = { 6, 3, 2.5, 0.3, 0.5 }, stands = 12, brush = 8, fill = 25, fillKinds = { "BarrelCactus", "GrassTuft", "SageBush" }, joshua = 7, groves = 0 },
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
									if h2 and h2.Normal.Y > 0.85 and rectDist(px, pz, FLAT) > r + 20 and not wetNear(px, pz, r * 0.8) then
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
					task.wait()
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

	-- may this spot take a prop of radius r? (cheap tests first)
	local function open(x, z, r, inOld)
		local d = math.min(x - X0, X0 + SIZE - x, z - Z0, Z0 + SIZE - z)
		if d < 420 then
			return skip("the edge ridge")
		end
		if not inOld and math.abs(x) < OLD and math.abs(z) < OLD then
			return skip("old baseplate area")
		end
		if rectDist(x, z, FLAT) < r + 40 then
			return skip("flat test ground")
		end
		if rectSigned(x, z, SALTPAN) < 0 then
			return skip("salt pan")
		end
		for _, p in F.pads do
			if math.sqrt((x - p[2][1]) ^ 2 + (z - p[2][2]) ^ 2) < p[3] + r + 30 then
				return skip("town site")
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
		return true
	end

	local placed = 0
	local function tick()
		placed += 1
		if placed % 50 == 0 then
			task.wait()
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
		task.wait()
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
		task.wait()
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
end

-- ---------------------------------------------------------------- preview
-- Set _G.TerritoryPreview = N before running: nothing is written, and the
-- result is an N x N sample of the map for tools/terrain/territory_preview.py
-- (heights one base64 char each, square-root scale; top materials run-length).
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local PREVIEW_MATS = { SAND, SANDSTONE, LIMESTONE, GROUND, GRASS, LEAFY, ROCK, SLATE, BASALT, SALT, MUD, SNOW, WATER }
local function preview(n)
	local t0 = os.clock()
	local step = SIZE / n
	local letter = {}
	for i, m in PREVIEW_MATS do
		letter[m] = string.char(64 + i)
	end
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
					local y = if W and W > h then W else h
					local q = math.clamp(math.floor(math.sqrt(math.max(y + 120, 0) / 1100) * 63 + 0.5), 0, 63)
					local k = (tj * tile + j) * n + ti * tile + i + 1
					hs[k] = string.sub(B64, q + 1, q + 1)
					ms[k] = letter[mat] or "?"
				end
			end
		end
		task.wait()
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

if _G.TerritoryProps then
	_G.TerritoryProps = nil
	task.spawn(props)
	return "territory props job started"
end

if _G.TerritoryPreview then
	local n = _G.TerritoryPreview
	_G.TerritoryPreview = nil
	return preview(n)
end

task.spawn(run)
return string.format("territory job started: %d x %d chunks of %d studs; map x %d..%d, z %d..%d",
	NCH, NCH, CHUNK * VOX, X0, X0 + SIZE, Z0, Z0 + SIZE)
