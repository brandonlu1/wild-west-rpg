--!strict
--[[
	Quality: this device's quality tier, the one place every system reads it
	from. The client's DeviceMemory picks it at start from what the device
	reports and moves it with memory; the server never sets it and reads
	"high".

	  low     low-end and low-memory devices: the lightest distances
	  medium  phones, tablets and consoles
	  high    computers

	Each system keeps its own numbers per tier and reads them with
	Quality.at({ low = ..., medium = ..., high = ... }): RenderLod's creature
	distances, NpcLod's townsfolk distance. They cut drawing and posing work;
	memory itself is freed by Roblox's streaming, which streams far parts out
	when a device runs low.

	Starting tier, the ceiling: computers high, touch devices and consoles
	medium; a graphics level the player set by hand in Roblox's menu caps it
	(1 to 3: low, 4 to 6: medium); Automatic leaves it.

	Memory (check, every few seconds): over this tier's limit (LIMITS, MB, by
	kind of device) for SUSTAIN checks in a row, one tier down; under RELIEF
	of the next tier's limit for SUSTAIN checks, one tier back up, never past
	the ceiling. A load that passes (joining, a town streaming in) doesn't
	cost a device its tier for good.
]]

local Quality = {}

export type Tier = "low" | "medium" | "high"
export type Kind = "touch" | "console" | "computer"
export type Device = {
	kind: Kind,
	savedLevel: number, -- the graphics level set by hand, 1 to 10; 0 for Automatic
}

-- First guesses (the design gives no numbers): where each tier's memory runs short.
Quality.LIMITS = {
	touch = { high = 900, medium = 1200 },
	console = { high = 1500, medium = 2000 },
	computer = { high = 6000, medium = 8000 },
}
Quality.SUSTAIN = 6 -- checks in a row before a step either way
Quality.RELIEF = 0.75 -- back up once memory is under this share of the higher tier's limit
local LOW_LEVELS = 3 -- a graphics level set this low or lower: low
local MEDIUM_LEVELS = 6 -- this low or lower: medium at most

local ORDER: { Tier } = { "low", "medium", "high" }
local current: Tier = "high"

local function rank(tier: Tier): number
	return table.find(ORDER, tier) :: number
end

function Quality.tier(): Tier
	return current
end

-- `byTier`'s value for this device's tier.
function Quality.at<T>(byTier: { low: T, medium: T, high: T }): T
	local value = byTier[current]
	if value == nil then
		error(`Quality.at: no value for tier {current}`) -- not assert: its message would be built every call (per creature per frame)
	end
	return value
end

-- DeviceMemory only.
function Quality.set(tier: Tier)
	assert(table.find(ORDER, tier), `Quality: no tier {tier}`)
	current = tier
end

function Quality.pick(device: Device): Tier
	local tier: Tier = if device.kind == "computer" then "high" else "medium"
	local level = device.savedLevel
	if level > 0 and level <= LOW_LEVELS then
		return "low"
	elseif level > 0 and level <= MEDIUM_LEVELS and tier == "high" then
		return "medium"
	end
	return tier
end

-- The lower of two tiers.
function Quality.lowest(a: Tier, b: Tier): Tier
	return if rank(a) <= rank(b) then a else b
end

export type Watch = {
	ceiling: Tier, -- the most this device may run at
	down: number, -- checks in a row over the limit
	up: number, -- checks in a row with room to step back up
}

function Quality.watch(ceiling: Tier): Watch
	return { ceiling = ceiling, down = 0, up = 0 }
end

-- One memory check: the tier to move to, or nil to stay.
function Quality.check(watch: Watch, tier: Tier, kind: Kind, memoryMb: number): Tier?
	local limits = Quality.LIMITS[kind] :: { [string]: number }
	local limit = limits[tier]
	if limit and memoryMb > limit then
		watch.up = 0
		watch.down += 1
		if watch.down < Quality.SUSTAIN then
			return nil
		end
		watch.down = 0
		return ORDER[rank(tier) - 1]
	end
	watch.down = 0
	if rank(tier) >= rank(watch.ceiling) then
		watch.up = 0
		return nil
	end
	local higher = ORDER[rank(tier) + 1]
	if memoryMb >= limits[higher] * Quality.RELIEF then
		watch.up = 0
		return nil
	end
	watch.up += 1
	if watch.up < Quality.SUSTAIN then
		return nil
	end
	watch.up = 0
	return higher
end

return Quality
