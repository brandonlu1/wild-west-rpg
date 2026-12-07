--[[
	LiveConfig (server)
	The live numbers and switches in Shared/Tables/LiveSettings, read from
	Roblox's live config (ConfigService) so they change without a restart.

	  LiveConfig.get(key)  the live value, or the setting's default while the
	                       config hasn't loaded, is unset, or holds a bad value
	                       (a bad value warns once)

	The config loads in the background at start and retries until it does;
	later changes on the dashboard arrive by themselves (UpdateAvailable).

	Architecture: Roblox cloud (live ops), underneath everything.
]]

local ConfigService = game:GetService("ConfigService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LiveSettings = require(ReplicatedStorage.Shared.Tables.LiveSettings)

local LiveConfig = {}

LiveConfig.Needs = {}

local RETRY_SECONDS = 60 -- between tries while the config has never loaded

local snapshot: ConfigSnapshot? = nil
local warned: { [string]: boolean } = {} -- "key=problem" already warned about

function LiveConfig.get(key: string): any
	local raw = nil
	if snapshot then
		local ok, value = pcall(snapshot.GetValue, snapshot, key)
		if ok then
			raw = value
		elseif not warned[`{key}=read`] then
			warned[`{key}=read`] = true
			warn(`[LiveConfig] couldn't read {key} ({value}); using the default`)
		end
	end
	local value, problem = LiveSettings.pick(key, raw)
	if problem and not warned[`{key}={problem}`] then
		warned[`{key}={problem}`] = true
		warn(`[LiveConfig] using the default: {problem}`)
	end
	return value
end

local function load()
	while snapshot == nil do
		-- GetConfigAsync throws only while the config has never loaded; after that it keeps the last one.
		local ok, result = pcall(ConfigService.GetConfigAsync, ConfigService)
		if ok then
			snapshot = result
			result.UpdateAvailable:Connect(function()
				result:Refresh()
			end)
		else
			warn(`[LiveConfig] live config didn't load ({result}); defaults until it does, next try in {RETRY_SECONDS} s`)
			task.wait(RETRY_SECONDS)
		end
	end
end

function LiveConfig.init(_registry) end

function LiveConfig.start()
	task.spawn(load)
end

return LiveConfig
