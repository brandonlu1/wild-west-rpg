--[[
	RobloxCFrame: Lune's CFrame with the look-based constructors behaving as
	in Roblox, for anything that runs game modules under Lune (run_case and
	one-off service probes: `CFrame = require(".../tools/tests/RobloxCFrame")`
	in their environment).

	Lune 0.10.5's CFrame.lookAt, CFrame.lookAlong and CFrame.new(eye, target)
	flip the look's z off the axes (toward -z they face +z), so shared code
	building frames with them would be tested mirrored. These build the frame
	from axes, the way Roblox does; everything else is Lune's own.
]]
local roblox = require("@lune/roblox")

local Vector3 = roblox.Vector3
local LuneCFrame = roblox.CFrame

-- Below this, the look runs along `up` and has no right of its own.
local PARALLEL = 1e-6

local function lookAt(at: any, target: any, up: any?): any
	local look = (target - at).Unit
	local right = look:Cross(up or Vector3.yAxis)
	if right.Magnitude < PARALLEL then -- any right angle will do
		right = look:Cross(Vector3.zAxis)
	end
	right = right.Unit
	return LuneCFrame.fromMatrix(at, right, right:Cross(look))
end

return setmetatable({
	lookAt = lookAt,
	lookAlong = function(at: any, direction: any, up: any?): any
		return lookAt(at, at + direction, up)
	end,
	new = function(...)
		local eye, target = ...
		if typeof(eye) == "Vector3" and typeof(target) == "Vector3" then
			return lookAt(eye, target)
		end
		return LuneCFrame.new(...)
	end,
}, { __index = LuneCFrame })
