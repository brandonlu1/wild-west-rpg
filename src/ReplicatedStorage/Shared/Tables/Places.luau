--!strict
--[[
	Places: the spots a player can discover (design p3: places to explore;
	p4: places revealed as you find them, 5 kills' worth of XP the first time).
	Each row reads where it is from WorldMap, so a place is written down once;
	this table only says which spots count, what they are called and how close
	counts as a visit.

	The list's order is the Map tab's order. `id` is the save key: never rename
	a shipped id (a new id is a new place; the old one stays found but unlisted).

	  Places.list                 every place, in map order; x and z are its
	                              middle, where a map or compass pins it
	  Places.byId[id]             one place
	  Places.at(x, z)             the places that hold (x, z)

	A place's `creatures` are the NpcTypes rows that live there.

	Only spots WorldMap holds today. The terrain branch adds WorldMap.Towns,
	Canyons and Lakes; read them here once it merges.
]]

local WorldMap = require(script.Parent.WorldMap)

export type Kind = "town" | "landmark" | "den" | "outlaw camp" | "boss lair" | "lawless land"
export type Place = {
	id: string,
	name: string,
	kind: Kind,
	x: number,
	z: number,
	contains: (x: number, z: number) -> boolean,
	creatures: { string },
}

local Places = {}

-- How close counts as a visit, past each spot's own edge.
Places.HOME_REACH = 100 -- past a den's or lair's flat pad: in sight of its camp
Places.MESA_REACH = 100 -- past the cliff line: at the mesa's foot

local function place(
	id: string,
	name: string,
	kind: Kind,
	x: number,
	z: number,
	contains: (number, number) -> boolean,
	creatures: { string }?
): Place
	return { id = id, name = name, kind = kind, x = x, z = z, contains = contains, creatures = table.freeze(creatures or {}) }
end

local function home(id: string, name: string, kind: Kind, homeKey: string, creatures: { string }): Place
	local spot: WorldMap.Home? = (WorldMap.Homes :: any)[homeKey]
	assert(spot, `Places: no home '{homeKey}' in WorldMap.Homes`)
	local x, z, reach = spot.x, spot.z, spot.radius + Places.HOME_REACH
	return place(id, name, kind, x, z, function(px: number, pz: number): boolean
		local dx, dz = px - x, pz - z
		return dx * dx + dz * dz <= reach * reach
	end, creatures)
end

local function mesa(id: string, caveKey: string): Place
	local cave: WorldMap.Cave? = (WorldMap.Caves :: any)[caveKey]
	assert(cave, `Places: no cave '{caveKey}' in WorldMap.Caves`)
	local m = cave.mesa
	local x, z = m.x, m.z
	local halfX, halfZ = m.halfX + Places.MESA_REACH, m.halfZ + Places.MESA_REACH
	return place(id, cave.name, "landmark", x, z, function(px: number, pz: number): boolean
		return math.abs(px - x) <= halfX and math.abs(pz - z) <= halfZ
	end)
end

local town = WorldMap.Dustwater
local zone = WorldMap.DeadMansZone

-- Names are placeholders until the map's names are final.
Places.list = table.freeze({
	place("Dustwater", "Dustwater", "town", (town.x0 + town.x1) / 2, (town.z0 + town.z1) / 2, WorldMap.inDustwater),
	home("CoyoteRange", "Coyote Range", "den", "Coyotes", { "Coyote" }),
	home("SundownCamp", "Sundown Camp", "outlaw camp", "Gunslingers", { "Gunslinger" }),
	home("ScorpionFlats", "Scorpion Flats", "den", "Scorpions", { "Scorpion", "MotherScorpion" }),
	home("RattlesnakeRim", "Rattlesnake Rim", "den", "Snakes", { "Rattlesnake", "GiantRattlesnake" }),
	home("RattlebarrelsLair", "Old Rattlebarrel's Lair", "boss lair", "SnakeBoss", { "SnakeBoss" }),
	mesa("HollowMesa", "HollowMesa"),
	place("DeadMansZone", "The Dead Man's Zone", "lawless land", zone.x, zone.z, WorldMap.inDeadMansZone),
	home("SaguaroBurrows", "Saguaro Burrows", "den", "Tarantulas", { "DesertTarantula" }),
	home("TimberlinePines", "Timberline Pines", "den", "Wolves", { "Wolf" }),
	home("JudgesWaterHole", "The Judge's Water Hole", "boss lair", "Judge", { "Judge" }),
	home("Hoodoos", "The Hoodoos", "den", "DireWolf", { "DireWolf" }),
})

local byId: { [string]: Place } = {}
for _, entry in Places.list do
	assert(byId[entry.id] == nil, `Places: id '{entry.id}' listed twice`)
	byId[entry.id] = entry
end
Places.byId = table.freeze(byId)

-- A scan: a dozen cheap shape tests, and callers skip places already found.
function Places.at(x: number, z: number): { Place }
	local here = {}
	for _, entry in Places.list do
		if entry.contains(x, z) then
			table.insert(here, entry)
		end
	end
	return here
end

return table.freeze(Places)
