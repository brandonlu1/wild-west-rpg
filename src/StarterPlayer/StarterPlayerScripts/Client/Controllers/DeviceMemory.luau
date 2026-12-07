--[[
	DeviceMemory (client)
	Picks this device's quality tier at start (Shared.Util.Quality: what kind
	of device it is and the graphics level set in Roblox's menu, which it
	follows if the player changes it), then checks memory every TICK seconds
	and moves the tier with it after a GRACE while joining. Systems read the
	tier from Quality; each step is logged.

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

local TICK = 5 -- seconds between memory checks (Quality.SUSTAIN of them before a step)
local GRACE = 60 -- seconds after joining before memory may move the tier (the world streaming in)

local gameSettings = UserSettings():GetService("UserGameSettings")

-- What kind of device this is. A touch screen with a mouse is a computer (a touch laptop).
local function kind(): Quality.Kind
	if GuiService:IsTenFootInterface() then
		return "console"
	end
	return if UserInputService.TouchEnabled and not UserInputService.MouseEnabled then "touch" else "computer"
end

local function thisDevice(): Quality.Device
	return { kind = kind(), savedLevel = gameSettings.SavedQualityLevel.Value } -- Automatic is 0
end

function DeviceMemory.init(_registry) end

function DeviceMemory.start()
	local device = thisDevice()
	local watch = Quality.watch(Quality.pick(device))
	Quality.set(watch.ceiling)
	print(`[DeviceMemory] quality tier {Quality.tier()} ({device.kind}, graphics level {device.savedLevel})`)

	-- The player moved Roblox's graphics slider: a new ceiling, and never above it.
	gameSettings:GetPropertyChangedSignal("SavedQualityLevel"):Connect(function()
		watch.ceiling = Quality.pick(thisDevice())
		local capped = Quality.lowest(Quality.tier(), watch.ceiling)
		if capped ~= Quality.tier() then
			print(`[DeviceMemory] graphics level changed: quality tier {capped}`)
			Quality.set(capped)
		end
	end)

	task.spawn(function()
		task.wait(GRACE)
		while true do
			task.wait(TICK)
			local memory = Stats:GetTotalMemoryUsageMb()
			local moved = Quality.check(watch, Quality.tier(), device.kind, memory)
			if moved then
				warn(`[DeviceMemory] memory {math.floor(memory)} MB: quality tier {Quality.tier()} -> {moved}`)
				Quality.set(moved)
			end
		end
	end)
end

return DeviceMemory
