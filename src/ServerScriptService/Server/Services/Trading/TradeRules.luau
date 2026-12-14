--!strict
--[[
	TradeRules (server)
	Who may trade and what: Roblox's paid-item policy, the level minimum,
	Robux and Eagle buys. The rules themselves are Shared/Trading/Rules.

	Architecture: Trading and auctions.
	Flow: TradeRules -> TradeService and MarketService

	PolicyService's IsPaidItemTradingAllowed is read for each player on join
	(a few tries). Until it answers, or if it never does, the player counts
	as not allowed: things bought with dollars then stay out of their trades
	(fail closed). Things bought with Robux or Eagles never trade.

	  TradeRules.canTrade(player)              -> ok, code?   "level" below Rules.MIN_LEVEL
	  TradeRules.paidAllowed(a, b)             -> whether both may trade paid items
	  TradeRules.itemProblem(a, b, key, from)  -> code?   whether `a` may offer this record
	                                              to `b` (Rules.itemProblem)

	Level comes from the Player's "Level" attribute (Experience sets it).

	To build:
	  [ ] Price levels (MarketplaceService:GetUsersPriceLevelsAsync) if paid
	      items ever become tradeable: today none are, so there is no regional
	      arbitrage to stop
	  [ ] Engraved guns (design p6) refused once engraving exists
]]

local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Rules = require(ReplicatedStorage.Shared.Trading.Rules)

local TradeRules = {}

local POLICY_TRIES = 3
local POLICY_RETRY_SECONDS = 5

local paidTrading: { [Player]: boolean } = {} -- PolicyService said paid items may be traded

local function readPolicy(player: Player)
	for try = 1, POLICY_TRIES do
		local ok, info = pcall(PolicyService.GetPolicyInfoForPlayerAsync, PolicyService, player)
		if player.Parent == nil then
			return -- left while Roblox answered
		end
		if ok and type(info) == "table" then
			paidTrading[player] = info.IsPaidItemTradingAllowed == true or nil
			return
		end
		warn(`[TradeRules] couldn't read {player.UserId}'s policy (try {try}): {info}`)
		task.wait(POLICY_RETRY_SECONDS)
	end
end

local function levelOf(player: Player): number
	local level = player:GetAttribute("Level")
	return if type(level) == "number" then level else 1
end

function TradeRules.canTrade(player: Player): (boolean, string?)
	if levelOf(player) < Rules.MIN_LEVEL then
		return false, "level"
	end
	return true, nil
end

function TradeRules.paidAllowed(a: Player, b: Player): boolean
	return paidTrading[a] == true and paidTrading[b] == true
end

function TradeRules.itemProblem(a: Player, b: Player, key: string, from: string): string?
	return Rules.itemProblem(key, from, TradeRules.paidAllowed(a, b))
end

function TradeRules.init(_registry) end

function TradeRules.start()
	Players.PlayerAdded:Connect(readPolicy)
	for _, player in Players:GetPlayers() do
		task.spawn(readPolicy, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		paidTrading[player] = nil
	end)
end

return TradeRules
