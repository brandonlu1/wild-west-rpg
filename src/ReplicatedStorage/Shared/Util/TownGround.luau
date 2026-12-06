--[[
	TownGround: the shape of every town's ground (Shared/Tables/WorldMap Towns), the one definition the
	terrain tool, the landform and prop placers and the building assembler share. User, 2026-12-06:
	towns lie on the land as "town flats" (fitted, nearly level, eased back into nature), not on
	platforms; "as long as its flat and looks natural, then go ahead".

	  TownGround.outside(town, x, z)  studs outside the town's ground, negative inside; the edge wanders
	  TownGround.levelAt(town, x, z)  the town's ground height there (its fitted, at most 2 % tilted level)
	  TownGround.paintAt(town, x, z)  "street", "yard" or "rail" where the town paints its ground, else nil
	  TownGround.near(x, z, margin)   the town whose ground reaches within margin studs of (x, z), and how far out

	Pure arithmetic (math.noise included), so it gives the same answer in a tool, on the server and in
	the terrain build.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WorldMap = require(ReplicatedStorage.Shared.Tables.WorldMap)

type Town = WorldMap.Town

local TownGround = {}

-- a round town's edge: radius * (1 + EDGE_WANDER * noise round the circle); math.noise rarely leaves +-0.5
local EDGE_WANDER = 0.28
local EDGE_WAVES = 1.6 -- how many bulges round the edge, roughly
-- a rectangular town's edge wanders in and out by up to about this many studs
local RECT_WANDER = 30
local RECT_WANDER_SCALE = 90 -- studs: the size of a rectangle edge's bulges
local NOISE_SALT = 0.37 -- keeps noise off its integer lattice, where math.noise is always 0
local YARD_RAGGED = 10 -- studs a painted yard's edge wanders
local YARD_RAGGED_SCALE = 24 -- studs: the size of its bites

local function seedOf(town: Town): number
	local seed = 0
	for i = 1, #town.name do
		seed += string.byte(town.name, i) * i
	end
	return seed % 997 + NOISE_SALT
end

local function rectOutside(r, x: number, z: number): number
	local dx = math.max(r.x0 - x, 0, x - r.x1)
	local dz = math.max(r.z0 - z, 0, z - r.z1)
	if dx > 0 or dz > 0 then
		return math.sqrt(dx * dx + dz * dz)
	end
	return -math.min(x - r.x0, r.x1 - x, z - r.z0, r.z1 - z)
end

function TownGround.outside(town: Town, x: number, z: number): number
	local seed = seedOf(town)
	if town.rect then
		return rectOutside(town.rect, x, z) + RECT_WANDER * math.noise(x / RECT_WANDER_SCALE, z / RECT_WANDER_SCALE, seed)
	end
	local dx, dz = x - town.x, z - town.z
	local d = math.sqrt(dx * dx + dz * dz)
	local a = math.atan2(dz, dx)
	local edge = town.radius * (1 + EDGE_WANDER * math.noise(math.cos(a) * EDGE_WAVES, math.sin(a) * EDGE_WAVES, seed))
	return d - edge
end

function TownGround.levelAt(town: Town, x: number, z: number): number
	return town.level + town.slope.x * (x - town.x) + town.slope.z * (z - town.z)
end

function TownGround.paintAt(town: Town, x: number, z: number): WorldMap.TownPaint?
	if not town.ground then
		return nil
	end
	for _, g in town.ground do
		-- a street and a rail bed keep their straight edges; a yard's are trodden ragged
		local ragged = if g.kind == "yard" then YARD_RAGGED * math.noise(x / YARD_RAGGED_SCALE, z / YARD_RAGGED_SCALE, NOISE_SALT) else 0
		if rectOutside(g, x, z) + ragged < 0 then
			return g.kind
		end
	end
	return nil
end

-- studs a town's wandering edge can reach past its middle (a quick bound before outside())
function TownGround.reach(town: Town): number
	if town.rect then
		local r = town.rect
		return math.sqrt(math.max(town.x - r.x0, r.x1 - town.x) ^ 2 + math.max(town.z - r.z0, r.z1 - town.z) ^ 2) + RECT_WANDER
	end
	return town.radius * (1 + EDGE_WANDER)
end

-- towns: pass a freshly loaded WorldMap.Towns from an Edit-mode tool (Studio caches require)
function TownGround.near(x: number, z: number, margin: number, towns: { [string]: Town }?): (Town?, number)
	local list = towns or WorldMap.Towns
	for _, town in list do
		if math.abs(x - town.x) < TownGround.reach(town) + margin and math.abs(z - town.z) < TownGround.reach(town) + margin then
			local out = TownGround.outside(town, x, z)
			if out < margin then
				return town, out
			end
		end
	end
	return nil, math.huge
end

return TownGround
