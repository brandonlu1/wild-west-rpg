--!strict
--[[
	Flows: how a change in a player's dollars reads on Roblox's Economy
	dashboard. Every Wallet change has a reason (`why`); this turns it into one
	economy event. Pure, so the server's EconomyLog and the tests share it.

	  Flows.CURRENCY                  "Dollars"
	  Flows.describe(why, delta) -> Event?   nil for a zero change

	  why             transaction type   item sku
	  kill            Gameplay           Kill
	  quest:<id>      Quest              the quest id
	  buy:<what>      Shop               what was bought
	  sell:<key>      Sell               the item sold
	  refund          Shop               Refund (a purchase that couldn't be delivered)
	  anything else   Other              the reason itself, with `unknown` set so it gets noticed

	The flow (Source or Sink) always follows the change's sign. Gameplay and Shop
	are Roblox's own type names; Quest and Sell are ours (the dashboard keeps 20).
]]

local Flows = {}

Flows.CURRENCY = "Dollars"

export type Event = {
	flow: "Source" | "Sink",
	amount: number, -- positive, even for a sink
	transactionType: string,
	sku: string,
	unknown: boolean,
}

local PREFIXED = { -- reasons of the form "<prefix>:<sku>"
	quest = "Quest",
	buy = "Shop",
	sell = "Sell",
}
local PLAIN = { -- whole reasons
	kill = { transactionType = "Gameplay", sku = "Kill" },
	refund = { transactionType = "Shop", sku = "Refund" },
}

function Flows.describe(why: string, delta: number): Event?
	if delta == 0 then
		return nil
	end
	local flow: "Source" | "Sink" = if delta > 0 then "Source" else "Sink"
	local plain = PLAIN[why]
	if plain then
		return { flow = flow, amount = math.abs(delta), transactionType = plain.transactionType, sku = plain.sku, unknown = false }
	end
	local prefix, sku = string.match(why, "^(%a+):(.+)$")
	local transactionType = prefix and PREFIXED[prefix]
	if transactionType and sku then
		return { flow = flow, amount = math.abs(delta), transactionType = transactionType, sku = sku, unknown = false }
	end
	return { flow = flow, amount = math.abs(delta), transactionType = "Other", sku = why, unknown = true }
end

return Flows
