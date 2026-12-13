--!strict
--[[
	TownGrid: where Dustwater's buildings stand on Main Street, and the hidden furniture grid inside them.
	A sizing reference, nothing snaps to it and players never see it.

	One tile is 4 studs, the same tile as the barbershop game's ShopGrid.TILE, so a piece of furniture
	sized for the barbershop takes the same number of tiles here. Ground floors are 13 studs from floor
	to ceiling, close to the barbershop's 13.4, so its wall and ceiling heights carry over too.

	Each floor is whole tiles counted from its front-left corner, in the building's own kit coordinates
	(x right along the front, y back from the front wall, z up): column 0 is the left side, row 0 is the
	front, rows count toward the back. The outer row and column of tiles lose about half a stud to the
	wall (the barbershop has the same half-stud inset).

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
	corner: Vector3, -- kit position of the floor's front-left corner (x right, y back, z up)
	blocked: { { number } }?, -- {col, row} tiles the stairs take
}

export type Fit = {
	tiles: { number }, -- {w, d}: w along the wall, d out from it
	where: "floor" | "wall" | "ceiling",
	note: string,
}

local TownGrid = {}

TownGrid.TILE = 4

--[[
	Main Street (laid out 3 December 2026 from the town plan). The street runs along X, 60 studs from
	front wall to front wall (Z 38 to 98). The spawn at (0, 0, 0) is the middle of Station Square, on the
	north side; the Saloon and Hotel face it across the street.
		North side, fronts facing +Z: Saddlery, Station Square, Brand Forge, Bank, Jail, Noon Bell Chapel.
		    The Barn stands set back at the west end, doors facing +Z.
		South side, turned to face -Z: House, Hotel, Saloon, General Store, Gunsmith, Tailor & Hatter.

	The railway (added 3 December 2026) runs east-west north of town (RAILWAY below). Dustwater Depot
	stands out of town to the north-east, its back to the town and its platform on the line, with the
	train standing at it; a relay halt sits near the east end of the line.

	PLACE[building] puts that building's kit (0, 0, 0): kit (x, y, z) lands at PLACE * Vector3.new(x, z, -y).
	The assembler (tools/buildings/assemble.luau) takes the same CFrame.
]]
local TURN = CFrame.Angles(0, math.pi, 0) -- south side: front faces -Z
TownGrid.PLACE = {
	Barn = CFrame.new(-613, 0, -12),
	Saddlery = CFrame.new(-409, 0, 38),
	Bank = CFrame.new(-17, 0, 38),
	Jail = CFrame.new(-17, 0, 38),
	House = CFrame.new(373, 0, 98) * TURN,
	Hotel = CFrame.new(367, 0, 98) * TURN,
	Saloon = CFrame.new(113, 0, 98) * TURN,
	GeneralStore = CFrame.new(344, 0, 98) * TURN,
	Gunsmith = CFrame.new(168, 0, 98) * TURN,
	Tailor = CFrame.new(480, 0, 98) * TURN,
	-- round 9: the Brand Forge on its lot beside Station Square, the chapel east of the Jail
	Forge = CFrame.new(-496, 0, 38),
	Chapel = CFrame.new(-400, 0, 38),
	-- the railway: turned so the platforms face the line, north of the buildings
	Depot = CFrame.new(1016, 0, -130.5) * TURN,
	Train = CFrame.new(1016, 0, -130.5) * TURN, -- standing at the depot platform, locomotive to the west
	Halt = CFrame.new(1938, 0, -130.5) * TURN,
	Track = CFrame.new(150.4, 0, -130.5) * TURN, -- the first segment; copy n (from 0) sits RAILWAY.segment * n further east
} :: { [string]: CFrame }

-- Dustwater's footprint, its depot and sample track with it (tools/terrain/territory.luau
-- keeps the same ground flat). Outside it is the wilds.
TownGrid.LIMITS = { minX = -230, maxX = 1060, minZ = -220, maxZ = 210 }

function TownGrid.inTown(position: Vector3): boolean
	local limits = TownGrid.LIMITS
	return position.X >= limits.minX and position.X <= limits.maxX and position.Z >= limits.minZ and position.Z <= limits.maxZ
end

TownGrid.RAILWAY = {
	trackZ = -150, -- the track's centre line
	fromX = 100, -- the west end of the line (Studio X); it runs east to the map's edge
	segment = 50.4, -- one Track copy: 18 ties at 2.8 and one telegraph pole
	segments = 18,
	gauge = 7, -- rail centre to rail centre
	railTop = 1.95, -- rail top above the ground
}

local SALOON_STAIRS = {
	{ 12, 7 }, { 13, 7 }, { 12, 8 }, { 13, 8 }, { 12, 9 }, { 13, 9 },
	{ 12, 10 }, { 13, 10 }, { 12, 11 }, { 13, 11 }, { 12, 12 }, { 13, 12 },
}
local HOTEL_STAIRS = { -- the top step reaches half a stud into the dining room, at ceiling height
	{ 5, 2 }, { 6, 2 }, { 5, 3 }, { 6, 3 }, { 5, 4 }, { 6, 4 }, { 5, 5 }, { 6, 5 }, { 5, 6 }, { 6, 6 },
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
	GeneralStore = {
		Ground = { cols = 12, rows = 12, floorY = 1, ceilingY = 14, corner = Vector3.new(214, 0, 0) },
	},
	Tailor = {
		Ground = { cols = 8, rows = 10, floorY = 1, ceilingY = 14, corner = Vector3.new(274, 0, 0) },
	},
	Saddlery = {
		Ground = { cols = 8, rows = 10, floorY = 1, ceilingY = 14, corner = Vector3.new(318, 0, 0) },
	},
	Hotel = {
		Lobby = { cols = 12, rows = 7, floorY = 1, ceilingY = 14, corner = Vector3.new(362, 0, 0), blocked = HOTEL_STAIRS },
		Dining = { cols = 12, rows = 6, floorY = 1, ceilingY = 14, corner = Vector3.new(362, 28, 0) },
		Suite1 = { cols = 5, rows = 7, floorY = 14.3, ceilingY = 28, corner = Vector3.new(362, 0, 0) },
		Suite2 = { cols = 5, rows = 7, floorY = 14.3, ceilingY = 28, corner = Vector3.new(390, 0, 0) },
		Hall = { cols = 12, rows = 2, floorY = 14.3, ceilingY = 28, corner = Vector3.new(362, 28, 0) },
		Room1 = { cols = 4, rows = 4, floorY = 14.3, ceilingY = 28, corner = Vector3.new(362, 36, 0) },
		Room2 = { cols = 4, rows = 4, floorY = 14.3, ceilingY = 28, corner = Vector3.new(378, 36, 0) },
		Room3 = { cols = 4, rows = 4, floorY = 14.3, ceilingY = 28, corner = Vector3.new(394, 36, 0) },
	},
	House = {
		Front = { cols = 8, rows = 6, floorY = 1, ceilingY = 14, corner = Vector3.new(422, 0, 0) },
		Bedroom = { cols = 5, rows = 4, floorY = 1, ceilingY = 14, corner = Vector3.new(422, 24, 0) },
		Pantry = { cols = 3, rows = 4, floorY = 1, ceilingY = 14, corner = Vector3.new(442, 24, 0) },
	},
	Barn = {
		StallL1 = { cols = 3, rows = 3, floorY = 0.3, ceilingY = 12.2, corner = Vector3.new(466, 0, 0) },
		StallR1 = { cols = 3, rows = 3, floorY = 0.3, ceilingY = 12.2, corner = Vector3.new(494, 0, 0) },
		StallL2 = { cols = 3, rows = 3, floorY = 0.3, ceilingY = 12.2, corner = Vector3.new(466, 12, 0) },
		StallR2 = { cols = 3, rows = 3, floorY = 0.3, ceilingY = 12.2, corner = Vector3.new(494, 12, 0) },
		StallL3 = { cols = 3, rows = 3, floorY = 0.3, ceilingY = 12.2, corner = Vector3.new(466, 24, 0) },
		StallR3 = { cols = 3, rows = 3, floorY = 0.3, ceilingY = 12.2, corner = Vector3.new(494, 24, 0) },
		StallL4 = { cols = 3, rows = 3, floorY = 0.3, ceilingY = 12.2, corner = Vector3.new(466, 36, 0) },
		StallR4 = { cols = 3, rows = 3, floorY = 0.3, ceilingY = 12.2, corner = Vector3.new(494, 36, 0) },
		Aisle = { cols = 4, rows = 12, floorY = 0.3, ceilingY = 31.91, corner = Vector3.new(478, 0, 0) },
		LoftL = { cols = 3, rows = 12, floorY = 12.6, ceilingY = 26.12, corner = Vector3.new(466, 0, 0) },
		LoftR = { cols = 3, rows = 12, floorY = 12.6, ceilingY = 26.12, corner = Vector3.new(494, 0, 0) },
	},
	-- round 9 (12-03); the depot and the halt have no furniture grid
	Forge = {
		Hall = { -- the hearth and the gear beside it take the back two rows on the left
			cols = 6, rows = 10, floorY = 0.3, ceilingY = 16, corner = Vector3.new(540, 0, 0),
			blocked = { { 0, 8 }, { 0, 9 }, { 1, 8 }, { 1, 9 }, { 2, 8 }, { 2, 9 }, { 3, 8 }, { 3, 9 } },
		},
		Shop = { cols = 4, rows = 7, floorY = 1, ceilingY = 12.9, corner = Vector3.new(564, 0, 0) },
	},
	Chapel = {
		Vestibule = { cols = 7, rows = 4, floorY = 2.6, ceilingY = 12.1, corner = Vector3.new(600, 0, 0) },
		Nave = { cols = 7, rows = 7, floorY = 2.6, ceilingY = 16.6, corner = Vector3.new(600, 16, 0) },
		Loft = { -- the middle three columns are the tower's foot
			cols = 7, rows = 4, floorY = 13.1, ceilingY = 16.6, corner = Vector3.new(600, 0, 0),
			blocked = {
				{ 2, 0 }, { 2, 1 }, { 2, 2 }, { 2, 3 }, { 3, 0 }, { 3, 1 },
				{ 3, 2 }, { 3, 3 }, { 4, 0 }, { 4, 1 }, { 4, 2 }, { 4, 3 },
			},
		},
		Belfry = { cols = 3, rows = 3, floorY = 35.6, ceilingY = 44.1, corner = Vector3.new(608, 1, 0) },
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
	return TownGrid.PLACE[building] * Vector3.new(x, f.floorY, -y)
end

-- The floor of `building` a Workspace position stands on, or nil when it's outside
-- the building. A character's root counts: anything from the floor to the ceiling.
function TownGrid.floorAt(building: string, position: Vector3): string?
	local floors = TownGrid.BUILDINGS[building]
	local place = TownGrid.PLACE[building]
	if floors == nil or place == nil then
		return nil
	end
	local kit = place:PointToObjectSpace(position) -- kit (x, y, z) sits at (x, z, -y)
	local x, y, up = kit.X, -kit.Z, kit.Y
	for name, f in floors do
		local inside = x >= f.corner.X and x <= f.corner.X + f.cols * TownGrid.TILE
			and y >= f.corner.Y and y <= f.corner.Y + f.rows * TownGrid.TILE
			and up >= f.floorY and up < f.ceilingY
		if inside then
			return name
		end
	end
	return nil
end

return table.freeze(TownGrid)
