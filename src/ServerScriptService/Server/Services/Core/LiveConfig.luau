--[[
	LiveConfig (server)
	The live numbers and switches in Shared/Tables/LiveSettings, read from
	Roblox's live config (ConfigService) so they change without a restart.

	  LiveConfig.scale(key, amount) -> number   amount times a number setting, rounded
	  LiveConfig.isOn(key) -> boolean          a switch setting

	Each uses the setting's default while the config hasn't loaded, is unset,
	can't be read or holds a bad value (those warn once). The config loads in
	the background at start and retries until it does; later changes on the
	dashboard arrive by themselves (UpdateAvailable).

	Architecture: Roblox cloud (live ops), underneath everything.
]]

local ConfigService = game:GetService("ConfigService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LiveSettings = require(ReplicatedStorage.Shared.Tables.LiveSettings)

local LiveConfig = {}

LiveConfig.Needs = {}

local RETRY_SECONDS = 60 -- between tries while the config has never loaded

local snapshot: ConfigSnapshot? = nil
local warned: { [string]: boolean } = {}

local function warnOnce(id: string, message: string)
	if not warned[id] then
		warned[id] = true
		warn(`[LiveConfig] {message}`)
	end
end

local function read(key: string, kind: string): any
	local setting = LiveSettings.settings[key]
	if setting == nil or setting.kind ~= kind then
		error(`LiveConfig: '{key}' isn't a {kind} setting in Tables.LiveSettings`, 3)
	end
	local raw = nil
	if snapshot then
		local ok, value = pcall(snapshot.GetValue, snapshot, key)
		if ok then
			raw = value
		else
			warnOnce(`{key}=read`, `couldn't read {key} ({value}); using the default`)
		end
	end
	local value, problem = LiveSettings.pick(key, raw)
	if problem then
		warnOnce(`{key}={problem}`, `using the default: {problem}`)
	end
	return value
end

function LiveConfig.scale(key: string, amount: number): number
	return math.round(amount * read(key, "number"))
end

function LiveConfig.isOn(key: string): boolean
	return read(key, "boolean")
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
