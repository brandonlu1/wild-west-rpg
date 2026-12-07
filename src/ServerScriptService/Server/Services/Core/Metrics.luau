--[[
	Metrics (server)
	The one door to Roblox's analytics (AnalyticsService): economy events,
	custom events and the onboarding funnel. Nothing else calls AnalyticsService.

	  Metrics.economy(player, event, balance, level?)
	      one Shared/Economy/Flows event; balance is the purse after it; level
	      (optional) goes in CustomField01
	  Metrics.custom(player, name, value?)        a custom event (value 1 by default)
	  Metrics.onboardingStep(player, step, name)  an onboarding funnel step

	Rules:
	  - Studio never sends (Roblox drops it anyway); with the Workspace attribute
	    AnalyticsEcho = true it prints each event instead, to check the wiring.
	  - The game's testers (Shared/Util/Tester: the owner in a live server) never
	    send, so their play doesn't skew the dashboard; a player who has left
	    can't be asked, so sends nothing.
	  - A bad event warns and is dropped; it never throws into gameplay.
	  - Sends run on their own thread (Tester's first answer can yield).
	Roblox's limits: about 120 + 20 x players calls a minute per experience, 100
	custom event names, 10 funnels, 20 transaction types and 100 item skus
	before the dashboard groups the rest as "Other".

	Architecture: Underneath everything (feeds the Analytics and live ops system).

	To build:
	  [ ] Sample frame time and active NPCs
	  [ ] Bytes sent per player, counted by Net
]]

local AnalyticsService = game:GetService("AnalyticsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Flows = require(ReplicatedStorage.Shared.Economy.Flows)
local Purse = require(ReplicatedStorage.Shared.Economy.Purse)
local Tester = require(ReplicatedStorage.Shared.Util.Tester)

local Metrics = {}

Metrics.Needs = {}

local IS_STUDIO = RunService:IsStudio()
local ECHO_ATTRIBUTE = "AnalyticsEcho"
local LEVEL_FIELD = Enum.AnalyticsCustomFieldKeys.CustomField01.Name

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
	task.spawn(function()
		if player.Parent == nil or Tester.is(player) then
			return
		end
		local ok, problem = pcall(call)
		if not ok then
			warn(`[Metrics] {describe} for {player.Name} failed: {problem}`)
		end
	end)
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

function Metrics.init(_registry) end

function Metrics.start() end

return Metrics
