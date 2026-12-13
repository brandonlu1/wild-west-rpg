--!strict
--[[
	WireSize: about how many bytes a remote's arguments take on the wire, for
	Net's count of what it sends each player (Metrics' bytes per player).
	Plain arithmetic with no engine calls, so its tests run outside Studio.

	Roblox doesn't publish its format. Each value is counted as a one-byte
	type tag plus its data (a number is a double, a Vector3 three floats, a
	string or buffer its length then its bytes, a table its entry count then
	its entries; an array's keys aren't sent, other keys go as strings). The
	remote's own header and packet overhead are left out, so read the totals
	as a trend, not a bill. Tables are read raw: Roblox drops metatables.

	  WireSize.of(...)   the bytes for these arguments, trailing nils included
]]

local WireSize = {}

local TAG = 1 -- every value starts with its type
local VARINT_STEP = 128 -- lengths and counts take a byte per 7 bits

-- Data bytes after the tag, by typeof; a type not listed counts as OTHER.
local DATA: { [string]: number } = {
	["nil"] = 0,
	boolean = 1,
	number = 8,
	Vector2 = 8,
	Vector3 = 12,
	Color3 = 12,
	CFrame = 24, -- position, plus its rotation packed
	UDim = 8,
	UDim2 = 16,
	EnumItem = 2,
	Instance = 8, -- a reference, not the instance itself
}
local OTHER = 8

-- Tables inside the walk right now: meeting one again is a cycle (Roblox refuses to
-- send those), counted as a tag so the walk ends.
local onPath: { [any]: true } = {}

local function varint(count: number): number
	local size = 1
	while count >= VARINT_STEP do
		count //= VARINT_STEP
		size += 1
	end
	return size
end

-- An array slot: Roblox sends these keys as the order, not as data.
local function isArrayIndex(key: any, length: number): boolean
	return type(key) == "number" and key >= 1 and key <= length and key % 1 == 0
end

local function sizeOf(value: any): number
	local kind = typeof(value)
	if kind == "string" then
		return TAG + varint(#value) + #value
	elseif kind == "buffer" then
		local length = buffer.len(value)
		return TAG + varint(length) + length
	elseif kind == "table" then
		if onPath[value] then
			return TAG
		end
		onPath[value] = true
		local length = rawlen(value)
		local count, bytes = 0, 0
		for key, entry in next, value do
			count += 1
			bytes += sizeOf(entry)
			if not isArrayIndex(key, length) then
				bytes += sizeOf(tostring(key)) -- Roblox sends every other key as a string
			end
		end
		onPath[value] = nil
		return TAG + varint(count) + bytes
	end
	return TAG + (DATA[kind] or OTHER)
end

function WireSize.of(...: any): number
	local total = 0
	for index = 1, select("#", ...) do
		total += sizeOf((select(index, ...)))
	end
	return total
end

return WireSize
