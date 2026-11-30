--[[
	PlayerStore (server, Roblox cloud: shared by every server)
	DataStore: one key per player, locked to one server at a time.

	Used by: Saves. A plain module, not a service: the Loader doesn't start it.

	Status: shell.

	To build:
	  [ ] UpdateAsync session lock holding this server's JobId and a time
	  [ ] Release the lock on leave; take over a stale lock after a timeout
	  [ ] Retry with backoff inside DataStore limits
]]

local PlayerStore = {}

return PlayerStore
