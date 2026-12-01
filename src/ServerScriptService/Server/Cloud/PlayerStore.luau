--!strict
--[[
	PlayerStore (server, Roblox cloud: shared by every server)
	DataStore: one key per player, locked to one server at a time.

	Used by: Saves. A plain module, not a service: the Loader doesn't start it.

	Each key holds { data, lock = { job, at }?, saved }. Every read and write
	is one UpdateAsync, so checking the lock and writing happen together:

	  load   takes the lock unless another server holds a fresh one
	         ("locked"); a lock not refreshed for LOCK_SECONDS belongs to a
	         server that crashed, and is taken over
	  save   writes only while this server still holds the lock; if another
	         server has taken it (or it was released), nothing is written and
	         the answer is "lost", so two servers never overwrite each other
	         and a rejoin can't duplicate items
	  save with release = true writes and lets go of the lock (on leave)

	Saves refreshes the lock with an autosave every minute, well inside
	LOCK_SECONDS. Errors are retried with backoff; a call that still fails
	answers "error" and changes nothing.

	PlayerStore.new(options) takes the DataStore, this server's id, the
	clock and the wait function, so tests can pass fakes.
]]

local PlayerStore = {}
PlayerStore.__index = PlayerStore

PlayerStore.LOCK_SECONDS = 150 -- a lock older than this is a crashed server's
PlayerStore.STORE_NAME = "PlayerSaves_v1"

export type Status = "ok" | "locked" | "lost" | "error"

export type Options = {
	store: any, -- anything with UpdateAsync(key, transform)
	jobId: string,
	clock: (() -> number)?, -- seconds, the same on every server (os.time)
	wait: ((number) -> ())?,
	tries: number?,
}

function PlayerStore.new(options: Options)
	return setmetatable({
		store = options.store,
		jobId = options.jobId,
		clock = options.clock or os.time,
		wait = options.wait or task.wait,
		tries = options.tries or 4,
	}, PlayerStore)
end

function PlayerStore.keyFor(userId: number): string
	return "player_" .. tostring(userId)
end

-- Runs one UpdateAsync, retrying errors with backoff (1, 2, 4 s...).
-- Returns (true, result) or (false, message).
function PlayerStore._update(self: any, key: string, transform: (any) -> any): (boolean, any)
	local message
	for try = 1, self.tries do
		local ok, result = pcall(function()
			return self.store:UpdateAsync(key, transform)
		end)
		if ok then
			return true, result
		end
		message = tostring(result)
		if string.find(message, "StudioAccessToApisNotAllowed", 1, true) or string.find(message, "publish", 1, true) then
			break -- retrying can't help (Studio without API access)
		end
		if try < self.tries then
			self.wait(2 ^ (try - 1))
		end
	end
	return false, message
end

-- Takes the lock and returns the saved data (nil for a new player).
-- Returns (data, "ok"), (nil, "locked") or (nil, "error", message).
function PlayerStore.load(self: any, key: string): (any, Status, string?)
	local status: Status = "error"
	local loaded = nil
	local ok, message = self:_update(key, function(old)
		old = if type(old) == "table" then old else {}
		local lock = old.lock
		local now = self.clock()
		if type(lock) == "table" and lock.job ~= self.jobId and now - (tonumber(lock.at) or 0) < PlayerStore.LOCK_SECONDS then
			status = "locked"
			return nil -- leave it as it is
		end
		old.lock = { job = self.jobId, at = now }
		status = "ok"
		loaded = old.data
		return old
	end)
	if not ok then
		return nil, "error", message
	end
	if status == "locked" then
		return nil, "locked", nil
	end
	return loaded, "ok", nil
end

-- Writes `data` while this server holds the lock. Returns "ok", "lost"
-- (another server has the key: nothing written) or "error".
function PlayerStore.save(self: any, key: string, data: any, release: boolean?): (Status, string?)
	local status: Status = "error"
	local ok, message = self:_update(key, function(old)
		old = if type(old) == "table" then old else {}
		local lock = old.lock
		if type(lock) ~= "table" or lock.job ~= self.jobId then
			status = "lost"
			return nil
		end
		local now = self.clock()
		old.data = data
		old.saved = now
		old.lock = if release then nil else { job = self.jobId, at = now }
		status = "ok"
		return old
	end)
	if not ok then
		return "error", message
	end
	return status, nil
end

return PlayerStore
