--[[
	DemoStations: the spots the demo key (B) jumps between, for trying fights
	that aren't on the map yet. User, 2026-12-03: "lets also make a space for
	demoing mobs and boss fights. maybe assign it a letter in the keyboard.
	that teleports us to an arena".

	Since the map rebuild (2026-12-04) every monster and the first two bosses
	live at their homes on the map (Shared/Tables/WorldMap Homes) and have no
	station: the user chose "Monsters move to region homes" without a warp.
	Ironsides stays a demo spot on its temporary sand (user, 2026-12-04: "for
	now just make the arena in the demo tab instead of putting it in the map,
	the map isn't finalized anyways"); tools/terrain/territory.luau levels a
	pad under every arena listed here.

	Each press of B moves you to the next spot, standing `keep` studs out from
	its middle on the side away from the spawn, facing it: a boss wakes when
	you walk in (keep is past its aggro). Positions are in the SpawnLocation's
	frame (+X right, -Z ahead), read from the fight's own ARENA.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Armadillo = require(ReplicatedStorage.Shared.Monsters.Armadillo)
local TownsfolkSpots = require(ReplicatedStorage.Shared.Tables.TownsfolkSpots)

export type Station = {
	name: string,
	sub: string,
	offset: Vector3, -- the middle, from the spawn (spawn axes)
	keep: number, -- studs out from the middle to stand
}

local DemoStations: { Station } = {
	{
		name = "Ironsides",
		sub = "armadillo boss  ·  walk in to wake it",
		offset = Armadillo.ARENA.offset,
		keep = Armadillo.ARENA.aggro + 12,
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

return DemoStations
