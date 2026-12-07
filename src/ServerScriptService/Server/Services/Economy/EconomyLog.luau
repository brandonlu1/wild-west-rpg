--[[
	EconomyLog (server)
	Every change in a player's dollars becomes one economy event on Roblox's
	Economy dashboard: Wallet's change (amount, balance after, reason) goes
	through Shared/Economy/Flows and out through Metrics, with the player's
	level in CustomField01. Wallet is the only place dollars change, so kills,
	quests, ore and goods sold, purchases and refunds are all covered here.

	A reason Flows doesn't know still goes out as "Other" and warns once, so a
	new kind of payment gets noticed and named.

	Architecture: Analytics and live ops, beside Wallet.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Flows = require(ReplicatedStorage.Shared.Economy.Flows)

local EconomyLog = {}

EconomyLog.Needs = { "Wallet", "Experience", "Metrics" }

local services
local unknownReasons: { [string]: boolean } = {} -- reasons come from code, so this stays small

local function onChanged(player: Player, dollars: number, delta: number, why: string)
	local event = Flows.describe(why, delta)
	if event == nil then
		return
	end
	if event.unknown and not unknownReasons[why] then
		unknownReasons[why] = true
		warn(`[EconomyLog] Flows has no name for the dollar reason '{why}'; it goes out as Other`)
	end
	services.Metrics.economy(player, event, dollars, services.Experience.level(player))
end

function EconomyLog.init(registry)
	services = registry
	services.Wallet.onChanged(onChanged)
end

function EconomyLog.start() end

return EconomyLog
