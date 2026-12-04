--[[
	DemoStations: the spots the demo key (B) jumps between, for trying the
	monsters and bosses. User, 2026-12-03: "lets also make a space for
	demoing mobs and boss fights. maybe assign it a letter in the keyboard.
	that teleports us to an arena".

	Every test monster already has its own spot round the spawn (the "demo
	grounds"; the new terrain keeps that ground flat). Each press of B moves
	you to the next one, standing `keep` studs out from its middle on the side
	away from the spawn, facing it: bosses wake when you walk in (keep is past
	their aggro), the smaller monsters' dens are right in front of you.

	Positions are in the SpawnLocation's frame, like the services that place
	the monsters (+X right, -Z ahead). Copied from them; if one moves, change
	it here too:
	  SnakeBoss    Shared.Monsters.SnakeBoss.ARENA (read from there)
	  Judge        Shared.Monsters.Judge.ARENA (read from there)
	  Ironsides    Shared.Monsters.Armadillo.ARENA (read from there)
	  Tarantulas   Services/Npc/Tarantulas NEST_OFFSET, NEST_RADIUS 26
	  Scorpions    Services/Npc/Scorpions DEN_OFFSET
	  Snakes       Services/Npc/Snakes PIT_OFFSET, PIT_RADIUS 32
	  Canines      Services/Npc/Canines DENS (coyote, wolf)
	  Gunslingers  Services/Npc/Gunslingers YARD_AHEAD 80, YARD_RADIUS 25

	The quests' and bosses' own places (memory: multi-place) will replace
	these test spots later; this list is the one thing to change then.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Armadillo = require(ReplicatedStorage.Shared.Monsters.Armadillo)
local Judge = require(ReplicatedStorage.Shared.Monsters.Judge)
local SnakeBoss = require(ReplicatedStorage.Shared.Monsters.SnakeBoss)

export type Station = {
	name: string,
	sub: string,
	offset: Vector3, -- the middle, from the spawn (spawn axes)
	keep: number, -- studs out from the middle to stand
}

local DemoStations: { Station } = {
	{
		name = "Old Rattlebarrel",
		sub = "snake boss  ·  walk in to wake it",
		offset = SnakeBoss.ARENA.offset,
		keep = SnakeBoss.ARENA.aggro + 12,
	},
	{
		name = "The Judge",
		sub = "boss  ·  walk in to wake him",
		offset = Judge.ARENA.offset,
		keep = Judge.ARENA.aggro + 12,
	},
	{
		name = "Ironsides",
		sub = "armadillo boss  ·  walk in to wake it",
		offset = Armadillo.ARENA.offset,
		keep = Armadillo.ARENA.aggro + 12,
	},
	{ name = "Tarantula Nest", sub = "tarantulas", offset = Vector3.new(150, 0, -120), keep = 40 },
	{ name = "Scorpion Den", sub = "scorpions", offset = Vector3.new(-70, 0, -30), keep = 36 },
	{ name = "Snake Pit", sub = "rattlesnakes", offset = Vector3.new(70, 0, -30), keep = 40 },
	{ name = "Coyote Den", sub = "coyotes", offset = Vector3.new(-60, 0, 55), keep = 38 },
	{ name = "Wolf Den", sub = "wolves", offset = Vector3.new(60, 0, 55), keep = 40 },
	{ name = "Gunslinger Yard", sub = "outlaws", offset = Vector3.new(0, 0, -80), keep = 34 },
	{ name = "Spawn", sub = "back to the start", offset = Vector3.zero, keep = 0 },
}

return DemoStations
