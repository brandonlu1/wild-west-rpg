--!strict
--[[
	Railway (server)
	The train between the stations of Tables.Railway (design p3, p8): the
	ticket windows and the trips.

	Architecture: World (travel).
	Flow: clerk's Tickets prompt (Npc/Dialogue) -> Railway.open -> Train
	screen; RIDE or SKIP TRIP -> UiBridge -> Railway -> Wallet; the trip ->
	TrainTrip hud bit -> the device's TrainRide; arrival -> Movement.Warp

	The ride is a fast travel the server times and the rider's device draws:
	the world train stays parked, and only the rider's device runs a copy of
	it down the line (TrainRide). Meanwhile the rider's character stays on
	the platform it boarded from, held still (Movement.Talk riding), drawn by
	no device (TrainRide hides every "Riding" character) and untouchable
	(an invisible ForceField, which every hit and status effect respects).
	At the arrival time the server warps it onto the far platform.

	  Railway.open(player, stationId, keeper?) -> ok, error?   the ticket
	                    window's screen; keeper { at, model }: the clerk, for
	                    the talk camera. Errors: "riding", "not loaded",
	                    "no character"
	  Railway.leave(player, tellClient)   the window is closed (Npc/Dialogue)
	  Railway.isRiding(player) -> boolean
	Intents handled (Shared/Screens: Train, TrainTrip):
	  Train.Ticket { route }   pays the ticket and boards the next departure
	  Train.Skip { route }     pays the skip fare: a fade, then the far platform
	  Train.SkipRest {}        on board: pays the share of the skip fare still
	                           ahead (Shared.Railway.skipRestPrice) and fades out
	Each answers ok, or a short code: "not at the window", "too fast",
	"not from here", "riding", "not riding", "no character", "seated",
	"arriving", or the Wallet's refusal.

	A trip ends early, with no refund, if the character goes (reset, left).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Data = require(ReplicatedStorage.Shared.Tables.Railway)
local Flows = require(ReplicatedStorage.Shared.Economy.Flows)
local Movement = require(ReplicatedStorage.Shared.Movement)
local Rules = require(ReplicatedStorage.Shared.Railway)
local Warp = require(ReplicatedStorage.Shared.Movement.Warp)

local Railway = {}

Railway.Needs = { "UiBridge", "Wallet" }

local SCREEN = "Train"
local TRIP = "TrainTrip"
local REACH = 24 -- studs a player may wander from where they opened the window
local TRADE_GAP = 0.25 -- seconds between one player's purchases
local LATE = 0.5 -- seconds before arriving when SKIP THE REST no longer sells
local SPREAD = 6 -- studs along the platform arrivals are spread over, so riders don't stack
local FACE_TOWN = Vector3.new(0, 0, 1) -- arrivals face away from the track (the line runs along x, south of town)

type Visit = { station: string, at: Vector3 }
type Trip = {
	route: Rules.Route,
	leavesAt: number,
	arrivesAt: number,
	skipped: boolean,
	character: Model,
	shield: ForceField,
	serial: number, -- bumped on each new arrival time, so a stale timer does nothing
}
export type Keeper = { at: CFrame, model: Model }

local services
local visits: { [Player]: Visit } = {}
local trips: { [Player]: Trip } = {}
local lastBuy: { [Player]: number } = {}

local function now(): number
	return Workspace:GetServerTimeNow()
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function platformOf(stationId: string): BasePart
	local at: Instance = Workspace
	for _, name in (Data.STATIONS[stationId] :: Data.Station).platform do
		local child = at:FindFirstChild(name)
		if child == nil then
			error(`Railway: no {name} under {at:GetFullName()} (Tables.Railway '{stationId}' platform)`)
		end
		at = child
	end
	assert(at:IsA("BasePart"), `Railway: '{stationId}' platform {at:GetFullName()} isn't a part`)
	return at
end

-- Where a rider stands on arriving: on the platform's top, a little apart from the last.
local function standingSpot(stationId: string, character: Model): CFrame
	local platform = platformOf(stationId)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local rootHeight = (if humanoid then humanoid.HipHeight else 2) + (if root then root.Size.Y / 2 else 1)
	local top = platform.Position.Y + platform.Size.Y / 2
	local along = (math.random() * 2 - 1) * SPREAD
	local at = Vector3.new(platform.Position.X + along, top + rootHeight, platform.Position.Z)
	return CFrame.lookAt(at, at + FACE_TOWN)
end

local function pushTrip(player: Player, trip: Trip)
	services.UiBridge.set(player, TRIP, {
		route = trip.route.id,
		leavesAt = trip.leavesAt,
		arrivesAt = trip.arrivesAt,
		skipped = trip.skipped,
	})
end

-- Ends a trip; `arrived`: on time at the far platform, so the character is warped there.
local function endTrip(player: Player, arrived: boolean)
	local trip = trips[player]
	if trip == nil then
		return
	end
	trips[player] = nil
	trip.shield:Destroy()
	if trip.character.Parent ~= nil then
		if arrived then
			Warp.give(trip.character, standingSpot(trip.route.to, trip.character))
		end
		Movement.Talk.setRiding(trip.character, false)
	end
	services.UiBridge.close(player, TRIP)
end

local function scheduleArrival(player: Player, trip: Trip)
	trip.serial += 1
	local serial = trip.serial
	task.delay(math.max(0, trip.arrivesAt - now()), function()
		if trips[player] == trip and trip.serial == serial then
			endTrip(player, true)
		end
	end)
end

-- The window this player has open, if they're still at it and not buying too fast.
local function windowFor(player: Player): (string?, string?)
	local visit = visits[player]
	local root = rootOf(player)
	if visit and (root == nil or (root.Position - visit.at).Magnitude > REACH) then
		visits[player] = nil -- walked off: the prompt must open it again
		visit = nil
	end
	if visit == nil then
		return nil, "not at the window"
	end
	local clock = os.clock()
	if clock - (lastBuy[player] or -math.huge) < TRADE_GAP then
		return nil, "too fast"
	end
	lastBuy[player] = clock
	return visit.station, nil
end

-- Checks the rider can board `routeId` from the window they have open: the route and the character.
local function boardable(player: Player, routeId: string): (Rules.Route?, Model?, string?)
	local station, err = windowFor(player)
	if station == nil then
		return nil, nil, err
	end
	local route = Rules.route(routeId)
	if route == nil or route.from ~= station then
		return nil, nil, "not from here"
	end
	if trips[player] then
		return nil, nil, "riding"
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if character == nil or humanoid == nil or humanoid.Health <= 0 then
		return nil, nil, "no character"
	end
	if humanoid.SeatPart then
		return nil, nil, "seated"
	end
	return route, character, nil
end

-- Charges `price`, then puts the rider on board; nothing in between yields.
local function board(player: Player, route: Rules.Route, character: Model, price: number, why: string, skipped: boolean): (boolean, string?)
	local charged, chargeErr = services.Wallet.charge(player, price, why)
	if not charged then
		return false, chargeErr
	end
	local at = now()
	local leavesAt = if skipped then at else Rules.leavesAt(at)
	local shield = Instance.new("ForceField")
	shield.Name = "RailwayShield"
	shield.Visible = false
	shield.Parent = character
	local trip: Trip = {
		route = route,
		leavesAt = leavesAt,
		arrivesAt = if skipped then at + Data.SKIP_SECONDS else leavesAt + Rules.rideSeconds(route),
		skipped = skipped,
		character = character,
		shield = shield,
		serial = 0,
	}
	trips[player] = trip
	visits[player] = nil -- the window is done with: the device ends the talk
	Movement.Talk.setRiding(character, true)
	pushTrip(player, trip)
	scheduleArrival(player, trip)
	return true, nil
end

local function skipRest(player: Player): (boolean, string?)
	local trip = trips[player]
	if trip == nil then
		return false, "not riding"
	end
	local at = now()
	if trip.skipped or at > trip.arrivesAt - LATE then
		return false, "arriving"
	end
	local price = Rules.skipRestPrice(trip.route, trip.leavesAt, at)
	local charged, err = services.Wallet.charge(player, price, Flows.buy(`SkipRest{trip.route.id}`))
	if not charged then
		return false, err
	end
	trip.skipped = true
	trip.arrivesAt = at + Data.SKIP_SECONDS
	pushTrip(player, trip)
	scheduleArrival(player, trip)
	return true, nil
end

function Railway.isRiding(player: Player): boolean
	return trips[player] ~= nil
end

function Railway.open(player: Player, stationId: string, keeper: Keeper?): (boolean, string?)
	assert(Rules.station(stationId) ~= nil, `Railway.open: no station '{stationId}' in Tables.Railway`)
	if trips[player] then
		return false, "riding"
	end
	local root = rootOf(player)
	if root == nil then
		return false, "no character"
	end
	local dollars = services.Wallet.balance(player)
	if dollars == nil then
		return false, "not loaded"
	end
	local data = Rules.view(stationId, now(), dollars)
	if keeper then
		data.at = keeper.at
		data.model = keeper.model
	end
	visits[player] = { station = stationId, at = root.Position }
	services.UiBridge.open(player, SCREEN, data)
	return true, nil
end

function Railway.leave(player: Player, tellClient: boolean)
	local visit = visits[player]
	visits[player] = nil
	if visit and tellClient then
		services.UiBridge.close(player, SCREEN)
	end
end

function Railway.init(registry)
	services = registry
end

function Railway.start()
	local UiBridge = services.UiBridge
	UiBridge.on("Train.Ticket", function(player, payload)
		local route, character, err = boardable(player, payload.route)
		if route == nil or character == nil then
			return false, err
		end
		return board(player, route, character, route.ticket, Flows.buy(`Ticket{route.id}`), false)
	end)
	UiBridge.on("Train.Skip", function(player, payload)
		local route, character, err = boardable(player, payload.route)
		if route == nil or character == nil then
			return false, err
		end
		return board(player, route, character, route.skip, Flows.buy(`SkipTrip{route.id}`), true)
	end)
	UiBridge.on("Train.SkipRest", function(player)
		return skipRest(player)
	end)

	local function watch(player: Player)
		player.CharacterRemoving:Connect(function()
			visits[player] = nil
			endTrip(player, false) -- reset or gone: the trip is over where it was
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		visits[player] = nil
		lastBuy[player] = nil
		endTrip(player, false)
	end)
end

return Railway
