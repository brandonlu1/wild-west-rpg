--!strict
--[[
	Trading.Rules: what may change hands in a trade between two players on
	one server (design p9, F15), as plain functions. The server's TradeRules
	and TradeService use them; a real trade window can grey out the same
	items with them.

	  Rules.itemProblem(key, from, paidAllowed) -> code?   nil = may be offered
	      key           the item's key in Tables.Items
	      from          the record's `from` (the grant's reason: how it was got)
	      paidAllowed   whether both players' Roblox policy allows trading paid items
	    codes:
	      "unknown item"  not in Tables.Items
	      "untradeable"   the item's row says tradeable = false
	      "paid"          bought with Robux or Eagles (design p6): the kind is sold
	                      for them (Tables.EagleShop, Tables.StarterPack), or this
	                      copy came from such a purchase. Never tradeable
	      "policy"        bought with dollars while either player's Roblox policy
	                      forbids trading paid items (user, 2026-12-13). A stacking
	                      kind the counters sell counts as bought whatever its
	                      `from` says: a bought copy may have joined a found stack
	  Rules.hasRoom(room, giving, getting) -> whether a player can take `getting`
	      records (room: free bag slots plus overflow's room, before `giving` leave)
	  Rules.say(code) -> the words a player sees for a code

	Items move whole, by serial: a stack is one record. Dollars are not part
	of a trade: items only (T51).
]]

local EagleShop = require(script.Parent.Parent.Tables.EagleShop)
local Items = require(script.Parent.Parent.Tables.Items)
local StarterPack = require(script.Parent.Parent.Tables.StarterPack)
local Vendors = require(script.Parent.Parent.Tables.Vendors)

local Rules = {}

Rules.MOST_PER_SIDE = 8 -- records one player may offer (bounds the trade's record and the room it needs)
Rules.LOCK_SECONDS = 3 -- both confirmed: this long before the swap, and any change resets it (p9)
Rules.MIN_LEVEL = 5 -- trading opens here, so throwaway accounts can't feed a main (user, 2026-12-13)
Rules.IDLE_SECONDS = 300 -- a trade with no change this long is cancelled
Rules.INVITE_SECONDS = 30 -- an invite unanswered this long lapses
Rules.ASK_AGAIN_SECONDS = 15 -- after a decline, the same player can't ask again for this long

-- Grant reasons (`from` prefixes) of items paid for with Robux or Eagles:
-- Economy.Flows.pack (Robux packs) and Flows.buy (the Eagle shop's items).
-- TradeRules_Test builds them with Flows, so a renamed reason fails a test.
local PAID_SOURCES = { pack = true, buy = true }
-- Grant reasons of items bought with dollars at a counter (Services/Economy/Vendors).
local DOLLAR_SOURCES = { shop = true }

-- Item keys sold for Robux or Eagles: every copy of these is paid for.
local PAID_KEYS: { [string]: boolean } = {}
for _, row in EagleShop do
	if row.item then
		PAID_KEYS[row.item] = true
	end
end
for _, key in StarterPack.outfit do
	PAID_KEYS[key] = true
end

-- Stacking kinds the counters sell for dollars. A stack keeps its first copy's
-- `from` when more are added (Inventory.Model tops up any open stack), so any
-- such stack may hold bought copies.
-- TODO: goes once Model stacks bought and found copies apart (its overflow
-- already does); Model's rules are the inventory owner's call.
local DOLLAR_STACKS: { [string]: boolean } = {}
for _, vendor in Vendors do
	for _, row in vendor.sells or {} do
		local def = Items[row.item]
		if def and (def.stack or 1) > 1 then
			DOLLAR_STACKS[row.item] = true
		end
	end
end

local WORDS = {
	["unknown item"] = "That item can't be traded.",
	untradeable = "That item can't be traded.",
	paid = "Things bought with Robux or Eagles can't be traded.",
	policy = "Bought items can't be traded where one of you plays.",
	["no room"] = "There's no room for that many items.",
	["their room"] = "They have no room for that many items.",
	level = `Trading opens at level {Rules.MIN_LEVEL}.`,
	["their level"] = `They can trade from level {Rules.MIN_LEVEL}.`,
	full = `At most {Rules.MOST_PER_SIDE} items a side.`,
	offered = "That's already in your offer.",
	["not offered"] = "That isn't in your offer.",
	["not in bag"] = "Only things in your bag (not worn, locked or in the Vault) can be traded.",
	changed = "The offers just changed. Check them and confirm again.",
	empty = "Put something in the trade first.",
	busy = "The trade is going through.",
	yourself = "You can't trade with yourself.",
	["not here"] = "That player isn't on this server.",
	trading = "You're already in a trade.",
	["they're trading"] = "They're in another trade.",
	settling = "Your last trade is still being settled. Try again in a moment.",
	["their settling"] = "Their last trade is still being settled.",
	asked = "You've already asked someone. Wait for their answer.",
	["their invite"] = "Someone else is asking them right now.",
	["asked recently"] = "They just said no. Give it a moment.",
	["no invite"] = "That trade request has lapsed.",
	["no trade"] = "You're not in a trade.",
	["not loaded"] = "Your bag hasn't loaded yet.",
}

-- The reason's prefix, read as Economy.Flows reads it.
local function sourceOf(from: any): string?
	return if type(from) == "string" then string.match(from, "^(%a+):") else nil
end

function Rules.itemProblem(key: string, from: any, paidAllowed: boolean): string?
	local def = Items[key]
	if def == nil then
		return "unknown item"
	end
	if PAID_KEYS[key] or type(from) ~= "string" then
		return "paid" -- a copy with no known source counts as bought
	end
	if def.tradeable ~= true then
		return "untradeable"
	end
	local source = sourceOf(from)
	if source and PAID_SOURCES[source] then
		return "paid"
	end
	if not paidAllowed and (DOLLAR_STACKS[key] or (source and DOLLAR_SOURCES[source])) then
		return "policy"
	end
	return nil
end

function Rules.hasRoom(room: number, giving: number, getting: number): boolean
	return room + giving >= getting
end

function Rules.say(code: string?): string
	return (code and WORDS[code]) or code or "That didn't work."
end

return Rules
