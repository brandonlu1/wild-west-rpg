--[[
	Metrics (server)
	The one door to Roblox's analytics (AnalyticsService): economy events,
	custom events and the onboarding funnel. Nothing else calls AnalyticsService.

	  Metrics.economy(player, event, balance, level?)
	      one Shared/Economy/Flows event; balance is the purse after it; level
	      (optional) goes in CustomField01
	  Metrics.custom(player, name, value?)        a custom event (value 1 by default)
	  Metrics.onboardingStep(player, step, name)  an onboarding funnel step

	Server samples, once a minute, as custom events:
	  ServerFrameMs       the average server frame (Heartbeat step) that minute, in ms
	  ServerWorstFrameMs  the longest frame that minute, in ms
	  ActiveNpcs          living NPC records (Entities.livingCount) at the sample
	  NetKBSent           per player: kilobytes Net sent them that minute (Net.takeBytesSent),
	                      only for players in the server the whole minute
	The three server-wide ones ride on one player (Roblox logs every event
	against a player): the first one known not to be a tester. A server with
	nobody, or only testers, sends none.

	Rules:
	  - Studio never sends (Roblox drops it anyway); with the Workspace attribute
	    AnalyticsEcho = true it prints each event instead, to check the wiring.
	  - The game's testers (Shared/Util/Tester: the owner in a live server) never
	    send, so their play doesn't skew the dashboard. Each player is asked
	    once, on join (a failed check counts as not a tester); events before the
	    answer wait for it. The answer is kept until the end of the frame they
	    leave in, so leave and shutdown flushes send at once without asking.
	  - A bad event warns and is dropped; it never throws into gameplay.
	Roblox's limits: about 120 + 20 x players calls a minute per experience, 100
	custom event names, 10 funnels, 20 transaction types and 100 item skus
	before the dashboard groups the rest as "Other".

	Architecture: Underneath everything (feeds the Analytics and live ops system).

	To build:
	  [x] Sample frame time and active NPCs
	  [x] Bytes sent per player, counted by Net
]]

local AnalyticsService = game:GetService("AnalyticsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Flows = require(ReplicatedStorage.Shared.Economy.Flows)
local Net = require(ReplicatedStorage.Shared.Net)
local Purse = require(ReplicatedStorage.Shared.Economy.Purse)
local Samples = require(script.Samples)
local Tester = require(ReplicatedStorage.Shared.Util.Tester)

local Metrics = {}

Metrics.Needs = { "Entities" }

local IS_STUDIO = RunService:IsStudio()
local ECHO_ATTRIBUTE = "AnalyticsEcho"
local LEVEL_FIELD = Enum.AnalyticsCustomFieldKeys.CustomField01.Name
local SAMPLE_SECONDS = 60
-- Fixed names: Roblox allows 100 custom event names per experience.
local SAMPLE_EVENT = {
	frameMs = "ServerFrameMs",
	worstFrameMs = "ServerWorstFrameMs",
	activeNpcs = "ActiveNpcs",
	kilobytesSent = "NetKBSent",
}

local services
local testers: { [Player]: boolean } = {} -- Tester.is, asked once per player
local waiting: { [Player]: { () -> () } } = {} -- sends held while that answer is on its way
local frames = Samples.frames()
local inLastSample: { [Player]: true } = {} -- their next byte count spans a whole minute

-- One Tester question per player (it can yield on a web call); then the held sends go.
local function ask(player: Player)
	local answer = Tester.is(player)
	local held = waiting[player]
	waiting[player] = nil
	if player.Parent ~= nil then
		testers[player] = answer
	end
	if not answer and held then
		for _, deliver in held do
			deliver()
		end
	end
end

local function askOnce(player: Player)
	if testers[player] == nil and waiting[player] == nil then
		waiting[player] = {}
		task.spawn(ask, player)
	end
end

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

-- Sends one event unless this is Studio or a tester; `describe` names it in warnings and the echo.
local function send(player: Player, describe: string, call: () -> ())
	if IS_STUDIO then
		if Workspace:GetAttribute(ECHO_ATTRIBUTE) == true then
			print(`[Metrics] {player.Name}: {describe}`)
		end
		return
	end
	local function deliver()
		local ok, problem = pcall(call)
		if not ok then
			warn(`[Metrics] {describe} for {player.Name} failed: {problem}`)
		end
	end
	local known = testers[player]
	if known ~= nil then
		if not known then
			deliver() -- the Log calls don't yield, so this is done before a shutdown can end
		end
		return
	end
	if player.Parent == nil then
		return -- left before anyone asked: can't tell, so don't send
	end
	askOnce(player)
	table.insert(waiting[player], deliver)
end

function Metrics.economy(player: Player, event: Flows.Event, balance: number, level: number?)
	if not Purse.isAmount(event.amount) or not isFiniteNumber(balance) or balance < 0 then
		warn(`[Metrics] dropped a bad economy event for {player.Name}: {event.transactionType} {event.sku} {event.amount}, balance {balance}`)
		return
	end
	local fields = if level then { [LEVEL_FIELD] = tostring(level) } else nil
	local flow = Enum.AnalyticsEconomyFlowType[event.flow]
	send(player, `economy {event.flow} {event.amount} {event.currency} ({event.transactionType}: {event.sku}), now {balance}`, function()
		AnalyticsService:LogEconomyEvent(player, flow, event.currency, event.amount, balance, event.transactionType, event.sku, fields)
	end)
end

function Metrics.custom(player: Player, name: string, value: number?)
	local amount = value or 1
	if name == "" or not isFiniteNumber(amount) then
		warn(`[Metrics] dropped a bad custom event for {player.Name}: '{name}' = {amount}`)
		return
	end
	send(player, `custom {name} = {amount}`, function()
		AnalyticsService:LogCustomEvent(player, name, amount)
	end)
end

function Metrics.onboardingStep(player: Player, step: number, name: string)
	if step < 1 or step % 1 ~= 0 then
		warn(`[Metrics] dropped onboarding step {step} ({name}) for {player.Name}: steps are whole numbers from 1`)
		return
	end
	send(player, `onboarding step {step} {name}`, function()
		AnalyticsService:LogOnboardingFunnelStepEvent(player, step, name)
	end)
end

-- The player the server-wide samples are logged against: the first known not to be a
-- tester (in Studio anyone, since it only echoes). Nil when there is no such player.
local function carrier(): Player?
	for _, player in Players:GetPlayers() do
		if IS_STUDIO or testers[player] == false then
			return player
		end
	end
	return nil
end

local function sampleServer()
	local averageMs, worstMs = Samples.takeFrames(frames)
	local bytesSent = Net.takeBytesSent()
	local present: { [Player]: true } = {}
	for _, player in Players:GetPlayers() do
		if inLastSample[player] then
			Metrics.custom(player, SAMPLE_EVENT.kilobytesSent, Samples.kilobytes(bytesSent[player] or 0))
		end
		present[player] = true
	end
	inLastSample = present

	local by = carrier()
	if by == nil then
		return
	end
	if averageMs and worstMs then
		Metrics.custom(by, SAMPLE_EVENT.frameMs, averageMs)
		Metrics.custom(by, SAMPLE_EVENT.worstFrameMs, worstMs)
	end
	Metrics.custom(by, SAMPLE_EVENT.activeNpcs, services.Entities.livingCount())
end

function Metrics.init(registry)
	services = registry
end

function Metrics.start()
	Players.PlayerAdded:Connect(askOnce)
	for _, player in Players:GetPlayers() do
		askOnce(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		-- After this frame, so the other leave handlers (EconomyLog's flush) still find the answer.
		task.defer(function()
			testers[player] = nil
			waiting[player] = nil
			inLastSample[player] = nil
		end)
	end)

	RunService.Heartbeat:Connect(function(seconds)
		Samples.addFrame(frames, seconds)
	end)
	task.spawn(function()
		while true do
			task.wait(SAMPLE_SECONDS)
			task.spawn(sampleServer) -- its own thread: an error still shows, and the next minute samples again
		end
	end)
end

return Metrics
