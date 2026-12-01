--!strict
--[[
	TradeLog (server)
	Every change of owner by serial; traces dupes.

	Architecture: Trading and auctions.
	Flow: Inventory -> TradeLog

	Working so far: TradeLog.record(entry) keeps the last KEEP entries of this
	server in memory; TradeLog.history(serial) lists one item's entries,
	oldest first. Inventory records every item that enters or leaves a
	player: from the world (drops, quests, the starter kit), to the void
	(discarded, used up), and later between players (trades, auctions).

	  entry = { serial, key, count, from, to, why, at }
	    from / to   "user:<UserId>" or a source/sink such as "world:starter",
	                "void:discard"
	    why         a short reason ("starter", "discard", "dev", "trade" ...)

	To build:
	  [ ] Write entries to a DataStore or MemoryStore so they outlive the server
	      (an OrderedDataStore per day keyed by serial, or a log sink)
	  [ ] Flag a serial seen in two inventories at once (a dupe)
]]

local TradeLog = {}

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

function TradeLog.init(_registry) end

function TradeLog.start() end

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
