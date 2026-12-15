--!strict
--[[
	Railway: the stations, routes, fares and timing of the train (design p3,
	p8: tickets and fast travel on a timetable; ride along, or pay to skip the
	trip). Rules in Shared.Railway; the server's World/Railway sells the
	tickets and runs the trips.

	A station stands where the Studio map built it (Workspace.Dustwater:
	Depot and Halt); `platform` names the part arrivals step off onto, and
	`trainX` is where the train's middle stops along the line (TRACK). The
	world train (Workspace.Dustwater.Train) sits parked at Dustwater's stop;
	a ride is drawn on the rider's device by a copy of it.

	A route's id is its two stations' ids joined (`DustwaterRelay`). Its ride
	time comes from the distance (Shared.Railway.rideSeconds).
]]

export type Clerk = { npc: string, speaker: string, role: string }
export type Station = {
	id: string,
	name: string,
	trainX: number, -- the train's middle at this stop (world x along TRACK)
	platform: { string }, -- the arrival platform's path under Workspace
	clerk: Clerk, -- the townsperson who sells tickets here (Tables.TownsfolkSpots)
	lines: { string }, -- the clerk's greeting, one picked per visit
}
export type Route = { id: string, from: string, to: string, ticket: number, skip: number }

local Railway = {}

-- The line: the world train's pivot height and the track's z (Studio, 2026-12-15).
Railway.TRACK = table.freeze({ y = 11.5, z = -150 })

Railway.SPEED = 24 -- studs a second at full speed
Railway.SPEED_UP = 5 -- seconds to reach full speed, and to stop from it
Railway.EVERY = 30 -- seconds between departures on every route
Railway.BOARD_MIN = 14 -- seconds a rider has on board before leaving: the conductor's cut scene
Railway.SKIP_SECONDS = 3 -- the fade of a skipped trip, from paying to stepping off
Railway.SKIP_REST_MIN = 1 -- dollars: skipping the last moments still costs something

Railway.STATIONS = table.freeze({
	Dustwater = table.freeze({
		id = "Dustwater",
		name = "Dustwater",
		trainX = 218.19,
		platform = table.freeze({ "Dustwater", "Depot", "Depot_Platform" }),
		clerk = table.freeze({ npc = "conductor", speaker = "Ezra Pike", role = "DUSTWATER DEPOT" }),
		lines = table.freeze({
			"Where to, friend? She leaves on the half minute, every time.",
			"Ticket for the line? Ride her along, or pay express and you're there before the whistle.",
		}),
	}),
	Relay = table.freeze({
		id = "Relay",
		name = "Relay Halt",
		trainX = 904,
		platform = table.freeze({ "Dustwater", "Halt", "Halt_Platform" }),
		clerk = table.freeze({ npc = "rail_worker", speaker = "Hank Dorsey", role = "RELAY HALT" }),
		lines = table.freeze({
			"Not much out here but a water tank and a good view. Heading back?",
			"Back to Dustwater? She runs on the half minute.",
		}),
	}),
} :: { [string]: Station })

-- The conductor of the boarding cut scene (TrainRide): his walk down the aisle, then the punch.
Railway.CONDUCTOR = table.freeze({
	npc = "conductor",
	speaker = "Ezra Pike",
	call = "Tickets! Have your tickets ready, folks.",
	punch = "%s? Sit back, friend. She's a smooth run.", -- %s: where the rider gets off
})

-- West to east: the order the stops sit along the line (the route drawing's order).
Railway.LINE = table.freeze({ "Dustwater", "Relay" })

local function route(from: string, to: string, ticket: number, skip: number): Route
	return { id = from .. to, from = from, to = to, ticket = ticket, skip = skip }
end

local routes: { Route } = {
	route("Dustwater", "Relay", 5, 15),
	route("Relay", "Dustwater", 5, 15),
}
for _, r in routes do
	table.freeze(r)
end
Railway.ROUTES = table.freeze(routes)

return table.freeze(Railway)
