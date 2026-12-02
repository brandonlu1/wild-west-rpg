--!strict
--[[
	TownGrid: the hidden furniture grid inside Dustwater's buildings. A sizing reference, nothing
	snaps to it and players never see it.

	One tile is 4 studs, the same tile as the barbershop game's ShopGrid.TILE, so a piece of furniture
	sized for the barbershop takes the same number of tiles here. Ground floors are 13 studs from floor
	to ceiling, close to the barbershop's 13.4, so its wall and ceiling heights carry over too.

	Each floor is whole tiles counted from the building's front-left outer corner: column 0 is the left
	wall, row 0 is the street front, rows count toward the back. The outer row and column of tiles lose
	about half a stud to the wall (the barbershop has the same half-stud inset).

	In Studio every floor has an invisible part tagged "FurnitureGrid" (Workspace > Dustwater >
	<Building> > FurnitureGrid) with Tile, Cols, Rows and Floor attributes. To show or hide the lines,
	run this in the command bar:
		for _, p in game:GetService("CollectionService"):GetTagged("FurnitureGrid") do p.Transparency = if p.Transparency == 1 then 0.3 else 1 end
]]

export type Floor = {
	cols: number,
	rows: number,
	floorY: number, -- top of the floorboards, studs above the street
	ceilingY: number,
	corner: Vector3, -- kit position of the front-left outer corner (x right, y back, z up)
	blocked: { { number } }?, -- {col, row} tiles the stairs take
}

export type Fit = {
	tiles: { number }, -- {w, d}: w along the wall, d out from it
	where: "floor" | "wall" | "ceiling",
	note: string,
}

local TownGrid = {}

TownGrid.TILE = 4

-- Workspace placement of the kit's (0, 0, 0). Kit (x, y, z) sits at ORIGIN + (x, z, -y): fronts face +Z.
TownGrid.ORIGIN = Vector3.new(-260, 0, 120)

local SALOON_STAIRS = {
	{ 12, 7 }, { 13, 7 }, { 12, 8 }, { 13, 8 }, { 12, 9 }, { 13, 9 },
	{ 12, 10 }, { 13, 10 }, { 12, 11 }, { 13, 11 }, { 12, 12 }, { 13, 12 },
}

TownGrid.BUILDINGS = {
	Gunsmith = {
		Ground = { cols = 8, rows = 8, floorY = 1, ceilingY = 14, corner = Vector3.new(0, 0, 0) },
	},
	Saloon = {
		Ground = { cols = 14, rows = 14, floorY = 1, ceilingY = 14, corner = Vector3.new(46, 0, 0), blocked = SALOON_STAIRS },
		Upper = { cols = 14, rows = 14, floorY = 14.3, ceilingY = 28, corner = Vector3.new(46, 0, 0), blocked = SALOON_STAIRS },
	},
	Bank = {
		Ground = { cols = 10, rows = 10, floorY = 1, ceilingY = 14, corner = Vector3.new(112, 0, 0) },
	},
	Jail = {
		Office = { cols = 6, rows = 8, floorY = 1, ceilingY = 14, corner = Vector3.new(162, 0, 0) },
		Cells = { cols = 4, rows = 6, floorY = 1, ceilingY = 15, corner = Vector3.new(186, 8, 0) },
	},
} :: { [string]: { [string]: Floor } }

-- How many tiles a piece takes, from the barbershop catalog's footprints (FurnitureCatalog) and its
-- measured pieces. A piece keeps its real size; the footprint is the tile area just bigger than it.
TownGrid.FITS = {
	chair = { tiles = { 1, 1 }, where = "floor", note = "one seat, stool or small side table (barbershop waiting chair 1x1)" },
	bigChair = { tiles = { 2, 2 }, where = "floor", note = "armchair or rocking chair with room round it (barber chair 2x2: 2.7 wide, 4.5 tall, seat top 1.9)" },
	barrel = { tiles = { 1, 1 }, where = "floor", note = "barrel, crate, small safe, stove" },
	shelf = { tiles = { 2, 1 }, where = "floor", note = "shelf, cabinet, bench, desk, gun case against a wall (barbershop shelves 2x1)" },
	cot = { tiles = { 1, 2 }, where = "floor", note = "cell bunk or cot, head to the wall (barbershop wash station 1x2)" },
	table = { tiles = { 2, 2 }, where = "floor", note = "round or card table with its chairs (barbershop game tables 2x2)" },
	poolTable = { tiles = { 3, 2 }, where = "floor", note = "pool table (barbershop pool table 3x2)" },
	counter = { tiles = { 4, 1 }, where = "floor", note = "one counter or teller run; chain several (barbershop reception desk 4x1)" },
	wallPiece = { tiles = { 1, 1 }, where = "wall", note = "poster, picture, rack: hangs in 2-stud bands from 4.6 to 8.6 above the floor" },
	ceilingLamp = { tiles = { 2, 2 }, where = "ceiling", note = "lamp or wheel chandelier, hangs to 7 studs under a 14 ceiling" },
	ceilingBar = { tiles = { 4, 1 }, where = "ceiling", note = "long hanging light (barbershop bar lights 2x1 to 4x1)" },
} :: { [string]: Fit }

-- A player is about 5.2 studs tall. Keep a 1-tile path from every door to the counters and stairs.
TownGrid.PERSON_HEIGHT = 5.2

-- Workspace position of a tile's centre on the floor surface.
function TownGrid.tileCentre(building: string, floor: string, col: number, row: number): Vector3
	local f = TownGrid.BUILDINGS[building][floor]
	assert(col >= 0 and col < f.cols and row >= 0 and row < f.rows, "TownGrid.tileCentre: tile off the floor")
	local x = f.corner.X + (col + 0.5) * TownGrid.TILE
	local y = f.corner.Y + (row + 0.5) * TownGrid.TILE
	return TownGrid.ORIGIN + Vector3.new(x, f.floorY, -y)
end

return table.freeze(TownGrid)
