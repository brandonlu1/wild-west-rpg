--[[
	EconomyLog (server)
	Every change in a player's dollars or Eagles becomes an economy event on
	Roblox's Economy dashboard: Wallet's and Eagles' changes (amount, balance
	after, reason) go through Shared/Economy/Flows and out through Metrics,
	with the player's level in CustomField01. Wallet and Eagles are the only
	places the two currencies change, so kills, quests, goods sold, level-ups,
	milestones, packs, Eagle shop buys and refunds are all covered here.

	Kill pay is the busy one (every killer, every kill), so it is added up per
	player and sent as one event every KILL_FLUSH_SECONDS, when they leave, at
	shutdown, before any other event of theirs (so the balances stay in order)
	and before a total would pass the purse's bound: the dashboard's totals stay
	the same and the analytics rate limit (about 120 + 20 x players calls a
	minute) keeps its room. Eagles change rarely and each change goes out at
	once; their balance is their own, so dollar kill pay can wait.

	A reason Flows doesn't know still goes out as Other and warns once, so a
	new kind of payment gets noticed and named.

	Architecture: Analytics and live ops, beside Wallet.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Flows = require(ReplicatedStorage.Shared.Economy.Flows)
local Purse = require(ReplicatedStorage.Shared.Economy.Purse)

local EconomyLog = {}

EconomyLog.Needs = { "Wallet", "Eagles", "Experience", "Metrics" }

local KILL_FLUSH_SECONDS = 60

local services
local unknownReasons: { [string]: boolean } = {} -- reasons come from code, so this stays small
local killPay: { [Player]: { amount: number, balance: number } } = {}

local function send(player: Player, event: Flows.Event, balance: number)
	services.Metrics.economy(player, event, balance, services.Experience.level(player))
end

local function flushKills(player: Player)
	local pending = killPay[player]
	if pending == nil then
		return
	end
	killPay[player] = nil
	local event = Flows.describe(Flows.KILL, pending.amount, Flows.DOLLARS)
	if event then
		send(player, event, pending.balance)
	end
end

local function flushAll()
	for player in killPay do
		flushKills(player)
	end
end

-- Sends one change; a reason Flows doesn't know goes out as Other and warns once.
local function sendChange(player: Player, why: string, delta: number, balance: number, currency: string)
	local event = Flows.describe(why, delta, currency)
	if event == nil then
		return
	end
	if event.transactionType == Flows.OTHER and not unknownReasons[why] then
		unknownReasons[why] = true
		warn(`[EconomyLog] Flows has no name for the {currency} reason '{why}'; it goes out as Other`)
	end
	send(player, event, balance)
end

local function onDollarsChanged(player: Player, dollars: number, delta: number, why: string)
	if why == Flows.KILL and delta > 0 then
		local pending = killPay[player]
		if pending and not Purse.isAmount(pending.amount + delta) then
			flushKills(player) -- one event can't carry more than a purse holds
			pending = nil
		end
		if pending == nil then
			pending = { amount = 0, balance = dollars }
			killPay[player] = pending
		end
		pending.amount += delta
		pending.balance = dollars
		return
	end
	flushKills(player) -- earlier kill pay goes first, so the balances stay in order
	sendChange(player, why, delta, dollars, Flows.DOLLARS)
end

function EconomyLog.init(registry)
	services = registry
	services.Wallet.onChanged(onDollarsChanged)
	services.Eagles.onChanged(function(player, eagles, delta, why)
		sendChange(player, why, delta, eagles, Flows.EAGLES)
	end)
end

function EconomyLog.start()
	Players.PlayerRemoving:Connect(flushKills)
	game:BindToClose(flushAll)
	task.spawn(function()
		while true do
			task.wait(KILL_FLUSH_SECONDS)
			flushAll()
		end
	end)
end

return EconomyLog
