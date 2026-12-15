--!strict
--[[
	Flows: the reasons a player's money changes, and how each reads on Roblox's
	Economy dashboard. Every Wallet (Dollars) and Eagles change carries a reason
	(`why`) built here, so the writers (Wallet, Vendors, Quests, Eagles,
	EagleShop) and the reader (EconomyLog) agree.

	  Flows.KILL, Flows.REFUND, Flows.LEVEL_UP           plain reasons
	  Flows.quest(id), .achievement(id), .buy(what), .sell(key), .craft(key)   reasons naming what they're for
	  Flows.pack(key), .story(fact), .earn(source)       Eagles' reasons
	  Flows.describe(why, delta, currency) -> Event?     nil for a zero change;
	                                                     currency DOLLARS or EAGLES
	  Flows.isEarned(why) -> boolean   false for a refund: money given back, not earned

	  reason          transaction type   item sku
	  kill            Gameplay           Kill
	  levelup         Gameplay           LevelUp (Eagles for a level)
	  quest:<id>      Quest              the quest id
	  achievement:<id> Gameplay          the achievement id
	  story:<fact>    Quest              the story milestone's fact (Eagles)
	  earn:<source>   Gameplay           a Tables.Eagles.earnings source (Eagles)
	  pack:<key>      IAP                the Eagle pack (or Starter Pack) bought with Robux
	  buy:<what>      Shop               what was bought
	  sell:<key>      Sell               the item sold
	  craft:<key>     Craft              the item made (a counter's fee)
	  refund          Shop               Refund (a purchase that couldn't be delivered)
	  anything else   Other (OTHER)      the reason itself, so it gets noticed and named

	The flow (Source or Sink) always follows the change's sign. Gameplay, Shop and
	IAP are Roblox's own type names; Quest and Sell are ours (the dashboard keeps 20).
]]

local Flows = {}

Flows.DOLLARS = "Dollars"
Flows.EAGLES = "Eagles"
Flows.OTHER = "Other"
Flows.KILL = "kill"
Flows.REFUND = "refund"
Flows.LEVEL_UP = "levelup"

function Flows.quest(id: string): string
	return `quest:{id}`
end

function Flows.achievement(id: string): string
	return `achievement:{id}`
end

function Flows.buy(what: string): string
	return `buy:{what}`
end

function Flows.sell(key: string): string
	return `sell:{key}`
end

function Flows.craft(key: string): string
	return `craft:{key}`
end

function Flows.pack(key: string): string
	return `pack:{key}`
end

function Flows.story(fact: string): string
	return `story:{fact}`
end

function Flows.earn(source: string): string
	return `earn:{source}`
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
	[Flows.LEVEL_UP] = { "Gameplay", "LevelUp" },
}
local PREFIXED = { -- "<prefix>:<sku>" reasons: transaction type
	quest = "Quest",
	achievement = "Gameplay",
	story = "Quest",
	earn = "Gameplay",
	pack = "IAP",
	buy = "Shop",
	sell = "Sell",
	craft = "Craft",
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

-- A refund gives back a charge that couldn't be delivered: money returned, not earned.
function Flows.isEarned(why: string): boolean
	return why ~= Flows.REFUND
end

function Flows.describe(why: string, delta: number, currency: string): Event?
	if delta == 0 then
		return nil
	end
	local transactionType, sku = nameOf(why)
	return {
		flow = if delta > 0 then "Source" else "Sink",
		amount = math.abs(delta),
		currency = currency,
		transactionType = transactionType,
		sku = sku,
	}
end

return Flows
