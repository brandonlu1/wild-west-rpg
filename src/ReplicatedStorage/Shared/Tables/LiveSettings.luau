--!strict
--[[
	LiveSettings: the numbers and switches the game reads from Roblox's live
	config (Creator Dashboard > Configs), so they can change without a server
	restart. Each key's default is today's behaviour; the game uses it whenever
	the config is unset, unreachable or holds a value of the wrong kind or out
	of range. Server/Services/Core/LiveConfig reads them.

	Add a key here first, then read it with services.LiveConfig.scale(key, amount)
	(numbers) or services.LiveConfig.isOn(key) (switches).

	  LiveSettings.pick(key, raw) -> (value, problem?)
	      the value to use for a raw config value; problem says why raw was refused
]]

export type Setting = {
	kind: "number" | "boolean",
	default: number | boolean,
	min: number?, -- numbers only
	max: number?,
	what: string,
}

local LiveSettings = {}

LiveSettings.settings = {
	XpScale = {
		kind = "number",
		default = 1,
		min = 0,
		max = 10,
		what = "multiplies every XP award, character and profession (a double-XP event is 2)",
	},
	KillDollarsScale = {
		kind = "number",
		default = 1,
		min = 0,
		max = 10,
		what = "multiplies the dollars a creature's kill pays",
	},
	VendorsOpen = {
		kind = "boolean",
		default = true,
		what = "false closes every vendor counter at once (a kill switch if an exploit turns up)",
	},
} :: { [string]: Setting }

function LiveSettings.pick(key: string, raw: any): (number | boolean, string?)
	local setting = LiveSettings.settings[key]
	if setting == nil then
		error(`LiveSettings: no setting '{key}'`, 2)
	end
	if raw == nil then
		return setting.default
	end
	if type(raw) ~= setting.kind then
		return setting.default, `{key} should be a {setting.kind}, got {typeof(raw)}`
	end
	if setting.kind == "number" then
		local n = raw :: number
		if n ~= n or (setting.min and n < setting.min) or (setting.max and n > setting.max) then
			return setting.default, `{key} = {n} is outside {setting.min} to {setting.max}`
		end
	end
	return raw
end

return LiveSettings
