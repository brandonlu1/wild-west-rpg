--!strict
--[[
	TrainRide (client): a train trip, from the ticket to stepping off. The
	server (Services/World/Railway) keeps the rider's character parked on the
	platform, hidden and untouchable, and sends the trip as the hud bit
	"TrainTrip" {route, leavesAt, arrivesAt, skipped} in server time; it warps
	the character to the far platform at arrivesAt and closes the bit. All the
	rest is drawn here, on this device only:

	  cut     the boarding cut scene in the train (Cutscene): the conductor
	          comes down the aisle and punches the ticket. Hold Space (pad A)
	          or tap SKIP to skip it
	  wait    the train at the platform from outside, the strip counting
	          down to leaving
	  ride    a copy of the train (TrainCopy) runs the line with the camera
	          alongside; the strip shows the time left and the line, with
	          SKIP THE REST $N (pad Y) beside it
	  skip    SKIP TRIP or SKIP THE REST: black, the SKIPPING THE TRIP card
	          fills until arrivesAt
	  arrive  the bit closes: black until the character is at the far
	          platform, then the game is the player's again

	Every device hides riding characters (RiderHiding).

	Meanwhile the HUD and prompts step away, game keys are swallowed and the
	camera is Scriptable (set every frame: a talk that ends as the trip
	starts hands the camera back once, after which this takes it again).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Data = require(ReplicatedStorage.Shared.Tables.Railway)
local Railway = require(ReplicatedStorage.Shared.Railway)
local ClockWords = require(ReplicatedStorage.Shared.Util.ClockWords)
local UiFolder = script:FindFirstAncestor("Client").Ui
local PromptGate = require(UiFolder.PromptGate)
local Cutscene = require(script.Cutscene)
local Input = require(script.Input)
local RiderHiding = require(script.RiderHiding)
local TrainCopy = require(script.TrainCopy)
local View = require(script.View)

local TrainRide = {}
TrainRide.Needs = { "ScreenController", "Hud" }

type Trip = { route: string, leavesAt: number, arrivesAt: number, skipped: boolean }
type Ride = {
	trip: Trip,
	route: Railway.Route,
	copy: TrainCopy.TrainCopy?,
	cut: Cutscene.Cutscene?,
	cutStarted: number, -- os.clock()
	cutDone: boolean,
	held: number, -- seconds the skip key has been held
	skipFrom: number?, -- server time the skip's card started filling
	from: Vector3?, -- the parked character's position, to tell when the warp lands
}

local HOLDER = "TrainRide"
local HUD_ID = "TrainTrip"
local SKIP_REST = "Train.SkipRest"
local RENDER_STEP = "TrainRide"
local HOLD_SECONDS = 0.8 -- holding skip this long ends the cut scene
local FADE_SECONDS = 0.45
local CUT_SPARE = 0.8 -- the cut ends at least this long before the train leaves
local LATE = 0.5 -- as the server: SKIP THE REST stops selling this close to arriving
local LANDED = 30 -- studs the character must move for the warp to have landed
local LAND_WAIT = 3 -- seconds to wait for it, at most
local STREAM_EVERY = 2 -- seconds between streaming requests round the moving train
-- The ride's camera, from the platform side, a little behind the train's middle.
local FOLLOW_BACK = 70
local FOLLOW_UP = 14.5
local FOLLOW_OUT = 58
local FOLLOW_LEAD = 12

local controllers: any
local view: View.View
local input: Input.Input
local ride: Ride? = nil
local fading: { from: number, to: number, started: number }? = nil
local blackNow = 0
local holding = false
local lastStream = 0

local function nameOf(stationId: string): string
	local station = Railway.station(stationId)
	return if station then station.name else stationId
end

local function serverNow(): number
	return Workspace:GetServerTimeNow()
end

local function fadeTo(alpha: number)
	fading = { from = blackNow, to = alpha, started = os.clock() }
end

local function stepFade()
	if fading then
		local t = math.clamp((os.clock() - fading.started) / FADE_SECONDS, 0, 1)
		blackNow = fading.from + (fading.to - fading.from) * t
		if t >= 1 then
			fading = nil
		end
	end
	view.black(blackNow)
end

local function streamAround(at: Vector3)
	if os.clock() - lastStream < STREAM_EVERY then
		return
	end
	lastStream = os.clock()
	task.spawn(function()
		local ok, err = pcall(function()
			(Players.LocalPlayer :: Player):RequestStreamAroundAsync(at)
		end)
		if not ok then
			warn(`[TrainRide] streaming round the train failed: {err}`)
		end
	end)
end

local function rootPosition(): Vector3?
	local character = (Players.LocalPlayer :: Player).Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root.Position else nil
end

local function endCut(r: Ride)
	if r.cut then
		r.cut.destroy()
		r.cut = nil
	end
	if not r.cutDone then
		r.cutDone = true
		view.cut(nil, nil)
		view.setHold(0)
		blackNow = 1
		fadeTo(0)
	end
end

local function skipRest()
	local r = ride
	if r == nil or r.trip.skipped or serverNow() > r.trip.arrivesAt - LATE then
		return
	end
	controllers.ScreenController.request(SKIP_REST, {}, function(ok: boolean, err: string?)
		if not ok and err then
			controllers.ScreenController.toast(controllers.ScreenController.describe(SKIP_REST, err), "bad")
		end
	end)
end

local function followCamera(r: Ride, x: number): CFrame
	local toX = (Railway.station(r.route.to) :: Railway.Station).trainX
	local fromX = (Railway.station(r.route.from) :: Railway.Station).trainX
	local dir = if toX >= fromX then 1 else -1
	local eye = Vector3.new(x - dir * FOLLOW_BACK, Data.TRACK.y + FOLLOW_UP, Data.TRACK.z + FOLLOW_OUT)
	local look = Vector3.new(x + dir * FOLLOW_LEAD, Data.TRACK.y - 2, Data.TRACK.z)
	return CFrame.lookAt(eye, look)
end

local function stripInfo(r: Ride, now: number): View.StripInfo
	local before = now < r.trip.leavesAt
	local canSkip = not r.trip.skipped and now < r.trip.arrivesAt - LATE
	return {
		title = `To {nameOf(r.route.to)}`,
		time = ClockWords.countdown(if before then r.trip.leavesAt - now else r.trip.arrivesAt - now),
		note = if before then "till she leaves" else "to go",
		share = Railway.travelled(r.route, now - r.trip.leavesAt),
		stops = Railway.stops(r.route),
		skip = if canSkip then `SKIP THE REST  ${Railway.skipRestPrice(r.route, r.trip.leavesAt, now)}` else nil,
	}
end

local function step(dt: number)
	local r = ride
	if r == nil then
		stepFade()
		return
	end
	local camera = Workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable
	local now = serverNow()

	if r.trip.skipped then
		endCut(r)
		if r.skipFrom == nil then
			r.skipFrom = now
			fadeTo(1)
		end
		view.strip(nil)
		local from = r.skipFrom :: number
		local share = math.clamp((now - from) / math.max(r.trip.arrivesAt - from, 0.1), 0, 1)
		view.card({
			name = nameOf(r.route.to),
			share = share,
			stops = Railway.stops(r.route),
			sub = `You step off at {nameOf(r.route.to)}.`,
		})
		if r.copy then
			camera.CFrame = followCamera(r, r.copy.frame().Position.X)
		end
		stepFade()
		return
	end

	if not r.cutDone then
		if r.cut == nil or now > r.trip.leavesAt - CUT_SPARE then
			endCut(r)
		else
			local seconds = os.clock() - r.cutStarted
			r.held = if holding then r.held + dt else 0
			view.setHold(r.held / HOLD_SECONDS)
			if seconds >= r.cut.LENGTH or r.held >= HOLD_SECONDS then
				endCut(r)
			else
				local shot, who, said = r.cut.at(seconds)
				camera.CFrame = shot
				view.cut(who, said)
				view.strip(nil)
				stepFade()
				return
			end
		end
	end

	local x = Railway.trainX(r.route, now - r.trip.leavesAt)
	if r.copy then
		r.copy.place(x)
	end
	camera.CFrame = followCamera(r, x)
	streamAround(Vector3.new(x, Data.TRACK.y, Data.TRACK.z))
	view.strip(stripInfo(r, now))
	stepFade()
end

local function begin(trip: Trip)
	local route = Railway.route(trip.route)
	if route == nil then
		warn(`[TrainRide] the server sent an unknown route '{trip.route}'`)
		return
	end
	local copy = TrainCopy.new(route)
	local r: Ride = {
		trip = trip,
		route = route,
		copy = copy,
		cut = nil,
		cutStarted = os.clock(),
		cutDone = trip.skipped,
		held = 0,
		skipFrom = nil,
		from = rootPosition(),
	}
	-- No cut scene when there's no train to tell it in, or no time left to tell it.
	if copy and not trip.skipped and serverNow() < trip.leavesAt - CUT_SPARE then
		r.cut = Cutscene.new(copy, nameOf(route.to))
	else
		r.cutDone = true
	end
	ride = r
	controllers.Hud.hide(HOLDER, true)
	PromptGate.hold(HOLDER)
	input.setEnabled(true)
	view.setOpen(true)
	blackNow = 1
	fadeTo(0)
	RunService:BindToRenderStep(RENDER_STEP, Enum.RenderPriority.Camera.Value + 1, step)
end

-- The trip is over (arrived, or the character went): black until the warp lands, then hand everything back.
local function finish()
	local r = ride
	if r == nil then
		return
	end
	ride = nil
	view.strip(nil)
	view.cut(nil, nil)
	input.setEnabled(false)
	fadeTo(1)
	task.spawn(function()
		local waited = 0
		while waited < LAND_WAIT do
			local at = rootPosition()
			if at and r.from and (at - r.from).Magnitude > LANDED then
				break
			end
			waited += task.wait(0.1)
		end
		local landed = rootPosition()
		if landed then
			local ok, err = pcall(function()
				(Players.LocalPlayer :: Player):RequestStreamAroundAsync(landed)
			end)
			if not ok then
				warn(`[TrainRide] streaming round the platform failed: {err}`)
			end
		end
		if ride ~= nil then
			return -- a new trip began meanwhile and owns the screen now
		end
		if r.cut then
			r.cut.destroy()
		end
		if r.copy then
			r.copy.destroy()
		end
		view.card(nil)
		RunService:UnbindFromRenderStep(RENDER_STEP)
		local camera = Workspace.CurrentCamera
		camera.CameraType = Enum.CameraType.Custom
		local character = (Players.LocalPlayer :: Player).Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			camera.CameraSubject = humanoid
		end
		controllers.Hud.hide(HOLDER, false)
		PromptGate.release(HOLDER)
		fadeTo(0)
		RunService:BindToRenderStep(RENDER_STEP, Enum.RenderPriority.Camera.Value + 1, function()
			stepFade()
			if fading == nil then
				RunService:UnbindFromRenderStep(RENDER_STEP)
				view.setOpen(false)
			end
		end)
	end)
end

local function paint(data: any, isSample: boolean)
	if isSample then
		return -- Studio's sample data isn't a trip
	end
	if data == nil then
		finish()
		return
	end
	local trip: Trip = {
		route = data.route,
		leavesAt = data.leavesAt,
		arrivesAt = data.arrivesAt,
		skipped = data.skipped == true,
	}
	if ride and ride.trip.route == trip.route then
		ride.trip = trip -- new times: SKIP THE REST was bought
	elseif ride == nil then
		RunService:UnbindFromRenderStep(RENDER_STEP) -- a last fade from the trip before
		begin(trip)
	else
		warn(`[TrainRide] a second trip '{trip.route}' came during '{ride.trip.route}'`)
	end
end

function TrainRide.init(registry)
	controllers = registry
end

function TrainRide.start()
	RiderHiding.start()
	view = View.new(nameOf, function()
		local r = ride
		if r and not r.cutDone then
			endCut(r)
		end
	end, skipRest)
	input = Input.new({
		hold = function(down: boolean)
			holding = down
		end,
		skipRest = skipRest,
	})
	controllers.ScreenController.claimHud(HUD_ID, paint)
end

return TrainRide
