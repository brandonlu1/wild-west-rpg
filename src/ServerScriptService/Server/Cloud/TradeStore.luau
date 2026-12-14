--!strict
--[[
	TradeStore (server, Roblox cloud: shared by every server)
	DataStore: one key per trade, holding its decision and what moved. It is
	the trade log that outlives the server, and the one place a trade is
	decided (Services/Trading/TradeService/Escrow says why).

	Used by: TradeLog. A plain module, not a service: the Loader doesn't start it.

	  settle(tradeId, proposal) -> record?, error?
	      One UpdateAsync: an empty key takes the proposal, a written one is
	      kept as it is, and either way the answer is what the key now holds.
	      So whoever writes first decides, and every server agrees after.
	      Errors are retried with backoff; a call that still fails answers
	      nil, "error": the key may or may not have been written, and only
	      another settle can tell.

	  key     trade_<tradeId>
	  value   { state = "done" | "cancelled", a, b (the two user ids), at (os.time),
	            fromA, fromB (done only: the records each side gave, serials kept) }
	  The two user ids also go on the key's user ids, for data-erasure requests.

	TradeStore.new(options) takes the DataStore and the wait function, so tests
	can pass fakes; TradeStore.memoryStore() is a stand-in DataStore kept in this
	server's memory (Studio without API access, where nothing is saved anyway).
]]

local TradeStore = {}
TradeStore.__index = TradeStore

TradeStore.STORE_NAME = "Trades_v1"

export type Loose = { id: string?, key: string, count: number, got: number, from: string }
export type Record = {
	state: "done" | "cancelled",
	a: number,
	b: number,
	at: number,
	fromA: { Loose }?,
	fromB: { Loose }?,
}

export type Options = {
	store: any, -- anything with UpdateAsync(key, transform)
	wait: ((number) -> ())?,
	tries: number?,
}

function TradeStore.new(options: Options)
	return setmetatable({
		store = options.store,
		wait = options.wait or task.wait,
		tries = options.tries or 4,
	}, TradeStore)
end

function TradeStore.keyFor(tradeId: string): string
	return "trade_" .. tradeId
end

-- Studio's test players have user ids below 1, which a key's user ids can't hold.
local function realUserIds(record: Record): { number }
	local ids = {}
	for _, id in { record.a, record.b } do
		if type(id) == "number" and id > 0 then
			table.insert(ids, id)
		end
	end
	return ids
end

function TradeStore.settle(self: any, tradeId: string, proposal: Record): (Record?, string?)
	local key = TradeStore.keyFor(tradeId)
	local message
	for try = 1, self.tries do
		local held: Record? = nil
		local ok, result = pcall(function()
			return self.store:UpdateAsync(key, function(old)
				if old ~= nil then
					held = old
					return nil -- decided already: leave it as it is
				end
				held = proposal
				return proposal, realUserIds(proposal)
			end)
		end)
		if ok then
			return held, nil
		end
		message = tostring(result)
		if string.find(message, "StudioAccessToApisNotAllowed", 1, true) or string.find(message, "publish", 1, true) then
			break -- retrying can't help (Studio without API access)
		end
		if try < self.tries then
			self.wait(2 ^ (try - 1))
		end
	end
	return nil, message or "error"
end

-- A DataStore stand-in kept in memory: UpdateAsync only, answered at once.
function TradeStore.memoryStore()
	local values: { [string]: any } = {}
	local store = {}
	function store.UpdateAsync(_self: any, key: string, transform: (any) -> any): any
		local result = transform(values[key])
		if result ~= nil then
			values[key] = result
		end
		return result
	end
	return store
end

return TradeStore
