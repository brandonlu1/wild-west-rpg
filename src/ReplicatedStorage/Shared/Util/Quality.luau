--!strict
--[[
	Quality: this device's quality tier, the one place every system reads it
	from. The client's DeviceMemory picks it at start from what the device
	reports and steps it down when memory runs short; nothing steps it back up
	(memory seldom comes back, and a step up would only fill it again). The
	server never sets it and reads "high".

	  low     low-end and low-memory devices: the lightest distances
	  medium  phones, tablets and consoles
	  high    computers

	Each system keeps its own numbers per tier and reads them with
	Quality.at({ low = ..., medium = ..., high = ... }): RenderLod's creature
	distances, NpcLod's townsfolk distance.

	Starting tier: computers high, touch devices and consoles medium; a
	graphics level the player set by hand in Roblox's menu caps it (1 to 3:
	low, 4 to 6: medium); Automatic leaves it. Memory: over this tier's limit
	(LIMITS, MB, by kind of device) for PRESSED_TICKS checks in a row, it
	steps down one tier.
]]

local Quality = {}

export type Tier = "low" | "medium" | "high"
export type Device = {
	touch: boolean, -- a phone or tablet
	console: boolean,
	savedLevel: number, -- the graphics level set by hand, 1 to 10; 0 for Automatic
}

-- First guesses (the design gives no numbers): where each tier's memory runs short.
Quality.LIMITS = {
	touch = { high = 900, medium = 1200 },
	other = { high = 3000, medium = 4000 },
}
Quality.PRESSED_TICKS = 2 -- checks over the limit in a row before stepping down (not one loading spike)
local LOW_LEVELS = 3 -- a graphics level set this low or lower: low
local MEDIUM_LEVELS = 6 -- this low or lower: medium at most

local ORDER: { Tier } = { "low", "medium", "high" }
local current: Tier = "high"

function Quality.tier(): Tier
	return current
end

-- `byTier`'s value for this device's tier.
function Quality.at<T>(byTier: { low: T, medium: T, high: T }): T
	return byTier[current]
end

-- DeviceMemory only.
function Quality.set(tier: Tier)
	assert(table.find(ORDER, tier), `Quality: no tier {tier}`)
	current = tier
end

function Quality.pick(device: Device): Tier
	local tier: Tier = if device.touch or device.console then "medium" else "high"
	local level = device.savedLevel
	if level > 0 and level <= LOW_LEVELS then
		return "low"
	elseif level > 0 and level <= MEDIUM_LEVELS and tier == "high" then
		return "medium"
	end
	return tier
end

-- The next tier down (low stays low).
function Quality.lower(tier: Tier): Tier
	local index = table.find(ORDER, tier) :: number
	return ORDER[math.max(1, index - 1)]
end

-- Whether `memoryMb` is over `tier`'s limit on this kind of device (low has none: nothing lower).
function Quality.pressed(tier: Tier, touch: boolean, memoryMb: number): boolean
	local limits = if touch then Quality.LIMITS.touch else Quality.LIMITS.other
	local limit = (limits :: any)[tier]
	return limit ~= nil and memoryMb > limit
end

export type Watch = { over: number } -- checks in a row over the limit

function Quality.watch(): Watch
	return { over = 0 }
end

-- One memory check: the tier to step down to, or nil to stay.
function Quality.check(watch: Watch, tier: Tier, touch: boolean, memoryMb: number): Tier?
	if not Quality.pressed(tier, touch, memoryMb) then
		watch.over = 0
		return nil
	end
	watch.over += 1
	if watch.over < Quality.PRESSED_TICKS then
		return nil
	end
	watch.over = 0
	return Quality.lower(tier)
end

return Quality
