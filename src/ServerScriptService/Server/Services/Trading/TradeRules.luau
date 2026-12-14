--!strict
--[[
	TradeRules (server)
	Who may trade and what: Roblox's paid-item policy, the level minimum,
	Robux and Eagle buys. The rules themselves are Shared/Trading/Rules.

	Architecture: Trading and auctions.
	Flow: TradeRules -> TradeService and MarketService

	Where Roblox forbids paid item trading for either player (Core/Policy, which
	fails closed), things bought with dollars stay out of the trade. Things
	bought with Robux or Eagles never trade.

	  TradeRules.canTrade(player)              -> false below Rules.MIN_LEVEL
	  TradeRules.itemProblem(a, b, key, from)  -> code?   whether `a` may offer this record
	                                              to `b` (Rules.itemProblem; paid items
	                                              only if both players' policy allows)

	Level comes from the Player's "Level" attribute (Experience sets it).

	To build:
	  [ ] Price levels (MarketplaceService:GetUsersPriceLevelsAsync) if paid
	      items ever become tradeable: today none are, so there is no regional
	      arbitrage to stop
	  [ ] Engraved guns (design p6) refused once engraving exists
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Rules = require(ReplicatedStorage.Shared.Trading.Rules)

local TradeRules = {}

TradeRules.Needs = { "Policy" }

local services -- every other service, by name (set in init)

local function levelOf(player: Player): number
	local level = player:GetAttribute("Level")
	return if type(level) == "number" then level else 1
end

function TradeRules.canTrade(player: Player): boolean
	return levelOf(player) >= Rules.MIN_LEVEL
end

function TradeRules.itemProblem(a: Player, b: Player, key: string, from: string): string?
	local paidAllowed = services.Policy.paidItemTradingAllowed(a) and services.Policy.paidItemTradingAllowed(b)
	return Rules.itemProblem(key, from, paidAllowed)
end

function TradeRules.init(registry)
	services = registry
end

return TradeRules
