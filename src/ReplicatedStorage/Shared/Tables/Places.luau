--!strict
--[[
	Places: the spots a player can discover (design p3: places to explore;
	p4: places revealed as you find them, 5 kills' worth of XP the first time).
	Each row reads where it is from WorldMap, so a place is written down once;
	this table only says which spots count, what they are called and how close
	counts as a visit.

	The list's order is the Map tab's order. `id` is the save key: never rename
	a shipped id (a new id is a new place; the old one stays found but unlisted).

	  Places.list                 every place, in map order
	  Places.byId[id]             one place
	  Places.near(x, z)           the places whose bounds touch (x, z)'s grid cell:
	                              a short list to test with place.contains (no copy)
	  Places.at(x, z)             the places that hold (x, z)

	Only spots WorldMap holds today. The terrain branch adds WorldMap.Towns,
	Canyons and Lakes; read them here once it merges.
]]

local WorldMap = require(script.Parent.WorldMap)

export type Kind = "town" | "landmark" | "den" | "outlaw camp" | "boss lair" | "lawless land"
export type Bounds = { x0: number, x1: number, z0: number, z1: number }
export type Place = {
	id: string,
	name: string,
	kind: Kind,
	bounds: Bounds, -- a box holding the whole place, for the lookup grid
	contains: (x: number, z: number) -> boolean,
}

local Places = {}

-- How close counts as a visit, past each spot's own edge.
Places.HOME_REACH = 100 -- past a den's or lair's flat pad: in sight of its camp
Places.MESA_REACH = 100 -- past the cliff line: at the mesa's foot
-- The Dead Man's Zone's border wobbles out past its radii; this many radii hold
-- all of it (Places_Test samples the border).
Places.ZONE_BOUNDS_RADII = 1.5
Places.CELL = 512 -- studs a side of a lookup grid cell

local function circle(id: string, name: string, kind: Kind, x: number, z: number, radius: number): Place
	local radiusSquared = radius * radius
	return {
		id = id,
		name = name,
		kind = kind,
		bounds = { x0 = x - radius, x1 = x + radius, z0 = z - radius, z1 = z + radius },
		contains = function(px: number, pz: number): boolean
			local dx, dz = px - x, pz - z
			return dx * dx + dz * dz <= radiusSquared
		end,
	}
end

local function box(id: string, name: string, kind: Kind, area: Bounds): Place
	return {
		id = id,
		name = name,
		kind = kind,
		bounds = area,
		contains = function(px: number, pz: number): boolean
			return px >= area.x0 and px <= area.x1 and pz >= area.z0 and pz <= area.z1
		end,
	}
end

local function home(id: string, name: string, kind: Kind, homeKey: string): Place
	local spot: WorldMap.Home? = (WorldMap.Homes :: any)[homeKey]
	assert(spot, `Places: no home '{homeKey}' in WorldMap.Homes`)
	return circle(id, name, kind, spot.x, spot.z, spot.radius + Places.HOME_REACH)
end

local function mesa(id: string, name: string, caveKey: string): Place
	local cave: WorldMap.Cave? = (WorldMap.Caves :: any)[caveKey]
	assert(cave, `Places: no cave '{caveKey}' in WorldMap.Caves`)
	local m = cave.mesa
	local halfX, halfZ = m.halfX + Places.MESA_REACH, m.halfZ + Places.MESA_REACH
	return box(id, name, "landmark", { x0 = m.x - halfX, x1 = m.x + halfX, z0 = m.z - halfZ, z1 = m.z + halfZ })
end

local function deadMansZone(): Place
	local zone = WorldMap.DeadMansZone
	local reachX, reachZ = zone.radiusX * Places.ZONE_BOUNDS_RADII, zone.radiusZ * Places.ZONE_BOUNDS_RADII
	return {
		id = "DeadMansZone",
		name = "The Dead Man's Zone",
		kind = "lawless land",
		bounds = { x0 = zone.x - reachX, x1 = zone.x + reachX, z0 = zone.z - reachZ, z1 = zone.z + reachZ },
		contains = WorldMap.inDeadMansZone,
	}
end

-- Names are placeholders until the map's names are final.
Places.list = table.freeze({
	box("Dustwater", "Dustwater", "town", table.clone(WorldMap.Dustwater)),
	home("CoyoteRange", "Coyote Range", "den", "Coyotes"),
	home("SundownCamp", "Sundown Camp", "outlaw camp", "Gunslingers"),
	home("ScorpionFlats", "Scorpion Flats", "den", "Scorpions"),
	home("RattlesnakeRim", "Rattlesnake Rim", "den", "Snakes"),
	home("RattlebarrelsLair", "Old Rattlebarrel's Lair", "boss lair", "SnakeBoss"),
	mesa("HollowMesa", "Hollow Mesa", "HollowMesa"),
	deadMansZone(),
	home("SaguaroBurrows", "Saguaro Burrows", "den", "Tarantulas"),
	home("TimberlinePines", "Timberline Pines", "den", "Wolves"),
	home("JudgesWaterHole", "The Judge's Water Hole", "boss lair", "Judge"),
	home("Hoodoos", "The Hoodoos", "den", "DireWolf"),
})

local byId: { [string]: Place } = {}
for _, place in Places.list do
	assert(byId[place.id] == nil, `Places: id '{place.id}' listed twice`)
	byId[place.id] = place
end
Places.byId = table.freeze(byId)

-- The lookup grid: cell column -> cell row -> places whose bounds touch that cell.
local grid: { [number]: { [number]: { Place } } } = {}
local NOTHING: { Place } = table.freeze({} :: { Place })

local function cellOf(value: number): number
	return math.floor(value / Places.CELL)
end

for _, place in Places.list do
	local b = place.bounds
	for cx = cellOf(b.x0), cellOf(b.x1) do
		local column = grid[cx] or {}
		grid[cx] = column
		for cz = cellOf(b.z0), cellOf(b.z1) do
			local cell = column[cz] or {}
			column[cz] = cell
			table.insert(cell, place)
		end
	end
end
for _, column in grid do
	for _, cell in column do
		table.freeze(cell)
	end
end

function Places.near(x: number, z: number): { Place }
	local column = grid[cellOf(x)]
	return column and column[cellOf(z)] or NOTHING
end

function Places.at(x: number, z: number): { Place }
	local here = {}
	for _, place in Places.near(x, z) do
		if place.contains(x, z) then
			table.insert(here, place)
		end
	end
	return here
end

return table.freeze(Places)
