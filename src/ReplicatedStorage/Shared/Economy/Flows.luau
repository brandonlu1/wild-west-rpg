--!strict
--[[
	Flows: the reasons a player's dollars change, and how each reads on Roblox's
	Economy dashboard. Every Wallet change carries a reason (`why`) built here,
	so the writers (Wallet, Vendors, Quests) and the reader (EconomyLog) agree.

	  Flows.KILL, Flows.REFUND                 plain reasons
	  Flows.quest(id), .buy(what), .sell(key)  reasons naming what they're for
	  Flows.describe(why, delta) -> Event?     nil for a zero change

	  reason          transaction type   item sku
	  kill            Gameplay           Kill
	  quest:<id>      Quest              the quest id
	  buy:<what>      Shop               what was bought
	  sell:<key>      Sell               the item sold
	  refund          Shop               Refund (a purchase that couldn't be delivered)
	  anything else   Other (OTHER)      the reason itself, so it gets noticed and named

	The flow (Source or Sink) always follows the change's sign. Gameplay and Shop
	are Roblox's own type names; Quest and Sell are ours (the dashboard keeps 20).
]]

local Flows = {}

Flows.CURRENCY = "Dollars"
Flows.OTHER = "Other"
Flows.KILL = "kill"
Flows.REFUND = "refund"

function Flows.quest(id: string): string
	return `quest:{id}`
end

function Flows.buy(what: string): string
	return `buy:{what}`
end

function Flows.sell(key: string): string
	return `sell:{key}`
end

export type Event = {
	flow: "Source" | "Sink",
	amount: number, -- positive, even for a sink
	currency: string,
	transactionType: string,
	sku: string,
}

local PLAIN = { -- whole reasons: transaction type, sku
	[Flows.KILL] = { "Gameplay", "Kill" },
	[Flows.REFUND] = { "Shop", "Refund" },
}
local PREFIXED = { -- "<prefix>:<sku>" reasons: transaction type
	quest = "Quest",
	buy = "Shop",
	sell = "Sell",
}

local function nameOf(why: string): (string, string)
	local plain = PLAIN[why]
	if plain then
		return plain[1], plain[2]
	end
	local prefix, sku = string.match(why, "^(%a+):(.+)$")
	local transactionType = prefix and PREFIXED[prefix]
	if transactionType and sku then
		return transactionType, sku
	end
	return Flows.OTHER, why
end

function Flows.describe(why: string, delta: number): Event?
	if delta == 0 then
		return nil
	end
	local transactionType, sku = nameOf(why)
	return {
		flow = if delta > 0 then "Source" else "Sink",
		amount = math.abs(delta),
		currency = Flows.CURRENCY,
		transactionType = transactionType,
		sku = sku,
	}
end

return Flows
