--[[
	DeviceMemory (client)
	Picks this device's quality tier at start (Shared.Util.Quality: what kind
	of device it is and the graphics level set in Roblox's menu), then checks
	memory every TICK seconds and steps the tier down when it runs short, so
	low-end and low-memory phones drop cheap-to-lose detail instead of
	crashing. Systems read the tier from Quality; each step is logged.

	Architecture: Underneath everything.

	To build:
	  [ ] A pool that hands out and takes back NPC models and their animation tracks
	  [ ] A player-facing quality setting (with the Settings screen)
]]

local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Stats = game:GetService("Stats")
local UserInputService = game:GetService("UserInputService")

local Quality = require(ReplicatedStorage.Shared.Util.Quality)

local DeviceMemory = {}

DeviceMemory.Needs = {}

local TICK = 5 -- seconds between memory checks

-- What this device reports, for Quality.pick.
local function device(): Quality.Device
	local saved = UserSettings():GetService("UserGameSettings").SavedQualityLevel
	return {
		touch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled,
		console = GuiService:IsTenFootInterface(),
		savedLevel = saved.Value, -- Automatic is 0
	}
end

function DeviceMemory.init(_registry) end

function DeviceMemory.start()
	local this = device()
	Quality.set(Quality.pick(this))
	print(`[DeviceMemory] quality tier {Quality.tier()} (touch {this.touch}, console {this.console}, graphics level {this.savedLevel})`)

	local watch = Quality.watch()
	task.spawn(function()
		while true do
			task.wait(TICK)
			local memory = Stats:GetTotalMemoryUsageMb()
			local lower = Quality.check(watch, Quality.tier(), this.touch, memory)
			if lower then
				warn(`[DeviceMemory] memory {math.floor(memory)} MB is over the {Quality.tier()} limit: quality tier {lower}`)
				Quality.set(lower)
			end
		end
	end)
end

return DeviceMemory
