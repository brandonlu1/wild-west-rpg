--!strict
--[[
	StoreUpdate: one DataStore UpdateAsync, retried. Shared by the stores here
	(PlayerStore, TradeStore) so they back off and give up the same way.
	A plain module, not a service.

	  StoreUpdate.run(store, key, transform, tries, wait) -> (true, result) | (false, message)
	      Errors are retried with backoff (1, 2, 4 s...); an error retrying can't
	      help (Studio without API access) ends it at once. `transform` goes to
	      UpdateAsync as it is, so its second return (the key's user ids) still
	      reaches Roblox.
]]

local StoreUpdate = {}

local function isHopeless(message: string): boolean
	return string.find(message, "StudioAccessToApisNotAllowed", 1, true) ~= nil
		or string.find(message, "publish", 1, true) ~= nil
end

function StoreUpdate.run(store: any, key: string, transform: (any) -> ...any, tries: number, wait: (number) -> ()): (boolean, any)
	local message
	for try = 1, tries do
		local ok, result = pcall(function()
			return store:UpdateAsync(key, transform)
		end)
		if ok then
			return true, result
		end
		message = tostring(result)
		if isHopeless(message) then
			break
		end
		if try < tries then
			wait(2 ^ (try - 1))
		end
	end
	return false, message
end

return StoreUpdate
