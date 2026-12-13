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

	Each press of B stands you `keep` studs out from the middle, facing it: on
	a home's approach side (the way its boss faces), else on the side away
	from the spawn. For a boss keep is past its aggro, so it wakes when you
	walk in.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Armadillo = require(ReplicatedStorage.Shared.Monsters.Armadillo)
local Judge = require(ReplicatedStorage.Shared.Monsters.Judge)
local SnakeBoss = require(ReplicatedStorage.Shared.Monsters.SnakeBoss)
local TownsfolkSpots = require(ReplicatedStorage.Shared.Tables.TownsfolkSpots)
local WorldMap = require(ReplicatedStorage.Shared.Tables.WorldMap)

export type Station = {
	name: string,
	sub: string,
	offset: Vector3?, -- off the map: the middle from the spawn (spawn axes)
	home: string?, -- on the map: a WorldMap.Homes name, its middle
	keep: number, -- studs out from the middle to stand
}

-- Studs past a boss's aggro to stand, so it stays asleep until you walk in.
local WAKE_MARGIN = 12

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
