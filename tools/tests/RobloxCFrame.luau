--[[
	RobloxCFrame: Lune's CFrame with the look-based constructors behaving as
	in Roblox, for anything that runs game modules under Lune (run_case and
	one-off service probes: `CFrame = require(".../tools/tests/RobloxCFrame")`
	in their environment).

	Lune 0.10.5's CFrame.lookAt, CFrame.lookAlong and CFrame.new(eye, target)
	flip the look's z off the axes (toward -z they face +z), so shared code
	building frames with them would be tested mirrored. These copy Roblox's
	rules, edge cases included, as measured in Studio (2026-12-06; pinned by
	dev/Tests/Cases/CFrameLookAt_Test). Everything else is Lune's own.
]]
local roblox = require("@lune/roblox")

local Vector3 = roblox.Vector3
local LuneCFrame = roblox.CFrame

-- lookAt falls back only when look and up are this close to parallel (the
-- sine between them): in Studio 1e-6 apart is still the normal frame, 1e-7 is not.
local PARALLEL = 3e-7
-- The two-point CFrame.new is Roblox's older look-at: it takes x as up as
-- soon as the look is steeper than this (|look.Y|; 0.9899 no, 0.9901 yes).
local LEGACY_STEEP = 0.99

-- Right = look x up and up = right x look, with the back axis given outright:
-- a zero `up` leaves the sides NaN but keeps the look, as Roblox does.
local function frame(at: any, look: any, right: any): any
	right = right.Unit
	return LuneCFrame.fromMatrix(at, right, right:Cross(look), -look)
end

local function lookAt(at: any, target: any, up: any?): any
	local look = (target - at).Unit
	local right = look:Cross((up or Vector3.yAxis).Unit)
	if right.Magnitude < PARALLEL then -- looking along `up`: x becomes up, or y if the look runs along x
		right = look:Cross(Vector3.xAxis)
		if right.Magnitude < PARALLEL then
			right = look:Cross(Vector3.yAxis)
		end
	end
	return frame(at, look, right)
end

local function legacyLookAt(eye: any, target: any): any
	local look = (target - eye).Unit
	local up = if math.abs(look.Y) > LEGACY_STEEP then Vector3.xAxis else Vector3.yAxis
	return frame(eye, look, look:Cross(up))
end

return setmetatable({
	lookAt = lookAt,
	lookAlong = function(at: any, direction: any, up: any?): any
		return lookAt(at, at + direction, up)
	end,
	new = function(...)
		local eye, target = ...
		if typeof(eye) == "Vector3" and typeof(target) == "Vector3" then
			return legacyLookAt(eye, target)
		end
		return LuneCFrame.new(...)
	end,
}, { __index = LuneCFrame })
