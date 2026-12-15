--!strict
--[[
	Railway: the train's rules, shared by the server that sells tickets and
	runs trips (World/Railway) and the devices that draw the ticket window
	and the ride (DialogueController.Tickets, TrainRide). Data in
	Tables.Railway. Times are the server's clock (workspace:GetServerTimeNow()),
	so every device agrees on when a train leaves and where it is.

	  Railway.station(id) -> Station?          Railway.route(id) -> Route?
	  Railway.routesFrom(stationId) -> { Route }   in the line's order
	  Railway.rideSeconds(route) -> number     leaving to stopping
	  Railway.leavesAt(now) -> number          the next departure a new rider
	                                           can make (BOARD_MIN on board first)
	  Railway.travelled(route, t) -> 0..1      the share of the way covered t
	                                           seconds after leaving (speeds up,
	                                           runs, slows to a stop)
	  Railway.trainX(route, t) -> number       the train's middle then
	  Railway.skipRestPrice(route, leavesAt, now) -> number   the rest of the
	                                           ride's share of the skip fare
	  Railway.stops(route) -> { string }       the station ids it passes, in order
	  Railway.view(stationId, now, dollars) -> data   the Train screen's data
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Data = require(ReplicatedStorage.Shared.Tables.Railway)

export type Station = Data.Station
export type Route = Data.Route

local Railway = {}

local routesById: { [string]: Route } = {}
for _, r in Data.ROUTES do
	assert(routesById[r.id] == nil, `Railway: route '{r.id}' twice`)
	assert(Data.STATIONS[r.from] and Data.STATIONS[r.to], `Railway: route '{r.id}' names a station that isn't in Tables.Railway`)
	routesById[r.id] = r
end

local function lineIndex(stationId: string): number
	return table.find(Data.LINE, stationId) or error(`Railway: station '{stationId}' isn't on Tables.Railway.LINE`)
end

function Railway.station(id: string): Station?
	return Data.STATIONS[id]
end

function Railway.route(id: string): Route?
	return routesById[id]
end

function Railway.routesFrom(stationId: string): { Route }
	local list = {}
	for _, r in Data.ROUTES do
		if r.from == stationId then
			table.insert(list, r)
		end
	end
	table.sort(list, function(a, b)
		return lineIndex(a.to) < lineIndex(b.to)
	end)
	return list
end

local function distance(route: Route): number
	return math.abs(Data.STATIONS[route.to].trainX - Data.STATIONS[route.from].trainX)
end

-- Full speed is reached in SPEED_UP seconds and lost in as many, so the trip
-- takes the distance at full speed plus one SPEED_UP.
function Railway.rideSeconds(route: Route): number
	return distance(route) / Data.SPEED + Data.SPEED_UP
end

function Railway.leavesAt(now: number): number
	return math.ceil((now + Data.BOARD_MIN) / Data.EVERY) * Data.EVERY
end

function Railway.travelled(route: Route, t: number): number
	local total = distance(route)
	local ride = Railway.rideSeconds(route)
	local v, up = Data.SPEED, Data.SPEED_UP
	local covered
	if t <= 0 then
		return 0
	elseif t >= ride then
		return 1
	elseif t < up then
		covered = 0.5 * v / up * t * t
	elseif t <= ride - up then
		covered = 0.5 * v * up + v * (t - up)
	else
		local left = ride - t
		covered = total - 0.5 * v / up * left * left
	end
	return math.clamp(covered / total, 0, 1)
end

function Railway.trainX(route: Route, t: number): number
	local from = Data.STATIONS[route.from].trainX
	local to = Data.STATIONS[route.to].trainX
	return from + (to - from) * Railway.travelled(route, t)
end

-- Skipping before the train leaves costs the whole skip fare; once it runs,
-- only the share of the ride still ahead, never less than SKIP_REST_MIN.
function Railway.skipRestPrice(route: Route, leavesAt: number, now: number): number
	local ride = Railway.rideSeconds(route)
	local ahead = math.clamp((leavesAt + ride - now) / ride, 0, 1)
	return math.max(Data.SKIP_REST_MIN, math.ceil(route.skip * ahead))
end

function Railway.stops(route: Route): { string }
	local a, b = lineIndex(route.from), lineIndex(route.to)
	local step = if b >= a then 1 else -1
	local list = {}
	for i = a, b, step do
		table.insert(list, Data.LINE[i])
	end
	return list
end

function Railway.view(stationId: string, now: number, dollars: number): { [string]: any }
	local station = Data.STATIONS[stationId]
	assert(station, `Railway.view: no station '{stationId}'`)
	local leaves = Railway.leavesAt(now)
	local departures = {}
	for _, r in Railway.routesFrom(stationId) do
		table.insert(departures, {
			route = r.id,
			to = r.to,
			toName = Data.STATIONS[r.to].name,
			leavesAt = leaves,
			rideSeconds = math.ceil(Railway.rideSeconds(r)),
			ticket = r.ticket,
			skip = r.skip,
		})
	end
	return { station = stationId, dollars = dollars, departures = departures }
end

return Railway
