--[[
	DemoStations: the spots the demo key (B) jumps between, for trying fights
	quickly. User, 2026-12-03: "lets also make a space for demoing mobs and
	boss fights. maybe assign it a letter in the keyboard. that teleports us
	to an arena".

	A station is either a spot off the map (`offset`, its middle in the
	SpawnLocation's frame: +X right, -Z ahead) or a fight at its home on the
	map (`home`, a WorldMap.Homes name; user, 2026-12-13: "add the judge and
	snake boss demos to B"). Ironsides stays off the map on its temporary sand
	(user, 2026-12-04: "for now just make the arena in the demo tab instead of
	putting it in the map, the map isn't finalized anyways");
	tools/terrain/territory.luau levels a pad under every offset station.
	After the bosses come the wild dens, by level (user, 2026-12-14: "can you
	add teleports to all of these places in the B demo button?"), named as
	the Map tab names them (Tables.Places).

	Each press of B stands you `keep` studs out from the middle, facing it: on
	a home's approach side (the way its boss faces), else on the side away
	from the spawn. For a boss keep is past its aggro, so it wakes when you
	walk in; for a den it is past the circle beyond which its creatures leave
	a player alone, so the fight starts when you walk in.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Armadillo = require(ReplicatedStorage.Shared.Monsters.Armadillo)
local Canine = require(ReplicatedStorage.Shared.Monsters.Canine)
local Judge = require(ReplicatedStorage.Shared.Monsters.Judge)
local NpcTypes = require(ReplicatedStorage.Shared.Tables.NpcTypes)
local Places = require(ReplicatedStorage.Shared.Tables.Places)
local Scorpion = require(ReplicatedStorage.Shared.Monsters.Scorpion)
local Snake = require(ReplicatedStorage.Shared.Monsters.Snake)
local SnakeBoss = require(ReplicatedStorage.Shared.Monsters.SnakeBoss)
local Tarantula = require(ReplicatedStorage.Shared.Monsters.Tarantula)
local TownsfolkSpots = require(ReplicatedStorage.Shared.Tables.TownsfolkSpots)
local WorldMap = require(ReplicatedStorage.Shared.Tables.WorldMap)

export type Station = {
	name: string,
	sub: string,
	offset: Vector3?, -- off the map: the middle from the spawn (spawn axes)
	home: string?, -- on the map: a WorldMap.Homes name, its middle
	keep: number, -- studs out from the middle to stand
}

-- Studs past a boss's aggro (or a den's reach) to stand, so nothing starts until you walk in.
local WAKE_MARGIN = 12

-- A place's creatures' levels (NpcTypes): "level 6", or "level 6 to 18".
local function levels(place: Places.Place): string
	local low, high = math.huge, -math.huge
	for _, creature in place.creatures do
		local row = NpcTypes[creature]
		assert(row, `DemoStations: {place.id}'s creature {creature} is not in NpcTypes`)
		low, high = math.min(low, row.level), math.max(high, row.level)
	end
	return if low == high then `level {low}` else `level {low} to {high}`
end

-- A den's station: the place's name and creatures' levels; `reach` is the
-- circle (from its middle) beyond which its creatures leave a player alone.
local function den(placeId: string, what: string, home: string, reach: number): Station
	local place = Places.byId[placeId]
	assert(place, `DemoStations: no place {placeId} in Places`)
	return {
		name = place.name,
		sub = `{what}, {levels(place)}  ·  walk in to fight`,
		home = home,
		keep = reach + WAKE_MARGIN,
	}
end

local DemoStations: { Station } = {
	{
		name = "Ironsides",
		sub = "armadillo boss  ·  walk in to wake it",
		offset = Armadillo.ARENA.offset,
		keep = Armadillo.ARENA.aggro + WAKE_MARGIN,
	},
	{
		name = "Old Rattlebarrel",
		sub = "snake boss  ·  walk in to wake it",
		home = "SnakeBoss",
		keep = SnakeBoss.ARENA.aggro + WAKE_MARGIN,
	},
	{
		name = "The Judge",
		sub = "boss  ·  walk in to wake him",
		home = "Judge",
		keep = Judge.ARENA.aggro + WAKE_MARGIN,
	},
	den("CoyoteRange", "coyotes", Canine.DENS.coyote.home, Canine.DENS.coyote.leash),
	-- TODO: Sundown Camp once its camp is moved out of the Sundown mesa model, whose rock covers it.
	den("ScorpionFlats", "scorpions", Scorpion.DEN.home, Scorpion.DEN.leash),
	den("RattlesnakeRim", "rattlesnakes", Snake.PIT.home, Snake.PIT.leash),
	den("TimberlinePines", "wolves", Canine.DENS.wolf.home, Canine.DENS.wolf.leash),
	den("SaguaroBurrows", "tarantulas", Tarantula.NEST.home, Tarantula.NEST.leash),
	den("Hoodoos", "the Dire Wolf", Canine.DENS.direWolf.home, Canine.DENS.direWolf.leash),
	{
		-- every town NPC in rows (Server Npc/Townsfolk builds them facing you)
		name = "Townsfolk",
		sub = "every town NPC",
		offset = TownsfolkSpots.GALLERY.offset,
		keep = TownsfolkSpots.GALLERY.keep,
	},
	{ name = "Spawn", sub = "back to the start", offset = Vector3.zero, keep = 0 },
}

for _, station in DemoStations do
	assert((station.offset == nil) ~= (station.home == nil), `DemoStations: {station.name} needs an offset or a home, not both`)
	assert(
		station.home == nil or WorldMap.Homes[station.home] ~= nil,
		`DemoStations: {station.name}'s home {station.home} is not in WorldMap.Homes`
	)
end

return DemoStations
