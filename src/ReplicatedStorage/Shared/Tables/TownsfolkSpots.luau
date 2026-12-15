--!strict
--[[
	TownsfolkSpots: where the town NPCs (Tables.Townsfolk) stand. Read by the
	Townsfolk service (Server Npc/Townsfolk).

	Dustwater is the only town built so far (Tables.TownGrid): its shopkeepers
	stand in their shops and a few locals on Main Street. The outlaws and the
	people of the other towns (Fort Ransom, San Lazaro, Elkhorn, Bonanza,
	Perdition, Meridian City) only stand in the GALLERY until those towns are
	built.

	  INSIDE   on a TownGrid tile: building, floor, col, row. They face the
	           shop's front (row 0 is the street side), as if behind a counter.
	           vendor: the Tables.Vendors counter they keep (their Shop prompt).
	  OUTSIDE  at = a point in town (world x, z; the ground's height is
	           found), facing `face` (a point to look at, its y ignored).
	           tickets: the Tables.Railway station whose tickets they sell
	           (their Tickets prompt).
	           The buildings stand between x -150 and 230: north side fronts
	           at z 38, south side fronts at z 98 (TownGrid.PLACE).
	  GALLERY  every townsperson in the roster's order, in rows facing the
	           "Townsfolk" demo station's standing spot (Tables.DemoStations),
	           roster order from the front row:
	           `offset` is its middle from the spawn (spawn axes), `keep` how
	           far out you stand to look at it.
]]

export type Inside = { npc: string, building: string, floor: string, col: number, row: number, vendor: string? }
export type Outside = { npc: string, at: Vector3, face: Vector3, tickets: string? }

local MAIN_STREET_Z = 68 -- the middle of Main Street, which runs along x between z 38 and 98 (TownGrid)

local function street(npc: string, x: number, z: number, faceX: number, faceZ: number): Outside
	return { npc = npc, at = Vector3.new(x, 0, z), face = Vector3.new(faceX, 0, faceZ) }
end

local function ticketClerk(npc: string, station: string, x: number, z: number, faceX: number, faceZ: number): Outside
	local spot = street(npc, x, z, faceX, faceZ)
	spot.tickets = station
	return spot
end

local TownsfolkSpots = {
	INSIDE = {
		{ npc = "clerk", building = "GeneralStore", floor = "Ground", col = 6, row = 8, vendor = "GeneralStore" },
		{ npc = "gunsmith", building = "Gunsmith", floor = "Ground", col = 4, row = 5 },
		{ npc = "tailor", building = "Tailor", floor = "Ground", col = 4, row = 6 },
		{ npc = "bartender", building = "Saloon", floor = "Ground", col = 7, row = 10 },
		{ npc = "waitress", building = "Saloon", floor = "Ground", col = 4, row = 6 },
		{ npc = "piano_player", building = "Saloon", floor = "Ground", col = 11, row = 11 },
		{ npc = "card_sharp", building = "Saloon", floor = "Ground", col = 9, row = 5 },
		{ npc = "hotel_clerk", building = "Hotel", floor = "Lobby", col = 9, row = 5 }, -- cols 5-6 are the stairs
		{ npc = "banker", building = "Bank", floor = "Ground", col = 5, row = 7 },
		{ npc = "sheriff", building = "Jail", floor = "Office", col = 3, row = 5 },
		{ npc = "saddler", building = "Saddlery", floor = "Ground", col = 4, row = 6, vendor = "Saddler" },
		{ npc = "forge_smith", building = "Forge", floor = "Hall", col = 4, row = 6 },
		{ npc = "preacher", building = "Chapel", floor = "Nave", col = 3, row = 5 },
		{ npc = "stable_master", building = "Barn", floor = "Aisle", col = 1, row = 3 },
		{ npc = "horse_breaker", building = "Barn", floor = "Aisle", col = 2, row = 8 },
		{ npc = "teacher", building = "House", floor = "Front", col = 4, row = 3 },
	} :: { Inside },
	OUTSIDE = {
		-- Station Square: the first faces a new player sees
		street("newsboy", -6, 30, 0, 0),
		-- the railway's ticket clerks (Tables.Railway): behind the depot's ticket
		-- window (the wall at x 267.9, the hall to its east), and on the halt's platform
		ticketClerk("conductor", "Dustwater", 265.4, -122.5, 272, -122.5),
		ticketClerk("rail_worker", "Relay", 912, -133, 912, -120),
		-- outside their own doors
		street("deputy", 157, 44, 157, MAIN_STREET_Z),
		street("cowgirl", -75, 46, -75, MAIN_STREET_Z),
		-- trail hands talking in front of the Saloon, the photographer taking them
		street("drover", 40, 76, 40, 80),
		street("trailhand", 36.5, 82, 40, 80),
		street("wrangler", 43.5, 82, 40, 80),
		street("photographer", 58, 58, 40, 80),
		-- a family stocking up at the General Store
		street("farmer", 100, 86, 104, 84),
		street("pioneer", 106, 88, 102, 86),
		street("pioneer_b", 108, 83, 102, 86),
		-- the doctor and the cook passing the time at the Hotel
		street("doctor", -20, 88, -34, 90),
		street("cook", -34, 90, -20, 88),
		-- the undertaker and his digger by the Chapel
		street("undertaker", 210, 46, 214, MAIN_STREET_Z),
		street("gravedigger", 220, 44, 210, 46),
		-- the coach and the wagons start from the Barn at the west end
		street("stage_driver", -112, 6, -104, 14),
		street("wagon_master", -104, 14, -112, 6),
	} :: { Outside },
	GALLERY = {
		offset = Vector3.new(720, 0, MAIN_STREET_Z), -- open ground east of town (spawn axes)
		keep = 46, -- the front row ends up ~20 studs off, a whole row in view
		perRow = 12,
		across = 6, -- studs between neighbours in a row (R6 arms span 4)
		between = 10, -- studs between rows; every other row is shifted half a place so heads show
	},
}

return TownsfolkSpots
