--!strict
--[[
	TradeLog (server)
	Every change of owner by serial; traces dupes.

	Architecture: Trading and auctions.
	Flow: Inventory -> TradeLog; TradeService -> TradeLog -> Cloud.TradeStore

	Working so far: TradeLog.record(entry) keeps the last KEEP entries of this
	server in memory; TradeLog.history(serial) lists one item's entries,
	oldest first. Inventory records every item that enters or leaves a
	player: from the world (drops, quests, the starter kit), to the void
	(discarded, used up), and later between players (trades, auctions).

	  entry = { serial, key, count, from, to, why, at }
	    from / to   "user:<UserId>" or a source/sink such as "world:starter",
	                "void:discard"
	    why         a short reason ("starter", "discard", "dev", "trade" ...)

	Trades outlive the server: TradeLog.settle(tradeId, proposal) -> record?, error?
	writes each trade's decision and both sides' records (serials kept) to
	its own key in Cloud.TradeStore; the first write decides (TradeService's
	Escrow). With saving off (Studio without API access) the keys are kept in
	this server's memory, like everything else then. A player's save keeps
	the ids of their last trades (TradeService, section "trades").

	To build:
	  [x] Trades written where they outlive the server (Cloud.TradeStore)
	  [ ] Every other change of owner (drops, sales) written there too: one write
	      a drop is too many, so a batched log sink if support needs it
	  [ ] Flag a serial seen in two inventories at once (a dupe)
]]

local DataStoreService = game:GetService("DataStoreService")

local TradeStore = require(script.Parent.Parent.Parent.Cloud.TradeStore)

local TradeLog = {}

TradeLog.Needs = { "Saves" }

local KEEP = 5000

export type Entry = {
	serial: string,
	key: string,
	count: number,
	from: string,
	to: string,
	why: string,
	at: number,
}

local entries: { Entry } = {}
local first = 1 -- ring start

local services -- every other service, by name (set in init)
local cloud: any = nil -- TradeStore over the DataStore; nil if it couldn't be opened
local memory: any = nil -- TradeStore kept in this server's memory, while saving is off

function TradeLog.init(registry)
	services = registry
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(TradeStore.STORE_NAME)
	end)
	if ok then
		cloud = TradeStore.new({ store = result })
	else
		warn(`[TradeLog] couldn't open {TradeStore.STORE_NAME}: {result}`)
	end
	memory = TradeStore.new({ store = TradeStore.memoryStore() })
end

function TradeLog.start() end

-- Decides a trade, once for every server (Cloud.TradeStore.settle). Yields.
function TradeLog.settle(tradeId: string, proposal: TradeStore.Record): (TradeStore.Record?, string?)
	if services.Saves.isOffline() then
		return memory:settle(tradeId, proposal) -- nothing is saved, so nothing outlives the server
	end
	if cloud == nil then
		return nil, "no store" -- never decide in memory while saves are real: another server couldn't see it
	end
	return cloud:settle(tradeId, proposal)
end

function TradeLog.record(entry: Entry)
	if #entries < KEEP then
		table.insert(entries, entry)
	else
		entries[first] = entry
		first = first % KEEP + 1
	end
end

-- Every kept entry for one serial, oldest first.
function TradeLog.history(serial: string): { Entry }
	local out = {}
	for _, entry in entries do
		if entry.serial == serial then
			table.insert(out, entry)
		end
	end
	table.sort(out, function(a, b)
		return a.at < b.at
	end)
	return out
end

return TradeLog
