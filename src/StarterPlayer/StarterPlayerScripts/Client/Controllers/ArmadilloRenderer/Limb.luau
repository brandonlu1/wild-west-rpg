--!strict
--[[
	ArmadilloRenderer.Limb: reaching a two-bone limb (upper and lower arm,
	thigh and shin) to a point, for the arm loading the cannon (Cannon) and
	the legs standing on the ground (Feet).
]]

local Limb = {}

local SLACK = 0.05 -- studs short of fully straight or fully folded, so the bend never flips

-- The turn that takes direction `from` onto `to` (both unit).
function Limb.between(from: Vector3, to: Vector3): CFrame
	local axis = from:Cross(to)
	local s = axis.Magnitude
	if s < 1e-6 then
		return CFrame.identity
	end
	return CFrame.fromAxisAngle(axis / s, math.atan2(s, from:Dot(to)))
end

-- A limb from `root` reaching for `target` with bones `upper` and `lower`
-- long, bending toward `pole`: where its middle joint goes, and where its end
-- gets to (the target, or as near as the limb reaches).
function Limb.bend(root: Vector3, target: Vector3, upper: number, lower: number, pole: Vector3): (Vector3, Vector3)
	local span = target - root
	local along = if span.Magnitude > 1e-4 then span.Unit else -Vector3.yAxis
	local d = math.clamp(span.Magnitude, math.abs(upper - lower) + SLACK, upper + lower - SLACK)
	local side = pole - along * pole:Dot(along)
	side = if side.Magnitude > 1e-4 then side.Unit else Vector3.yAxis
	local cosA = (upper * upper + d * d - lower * lower) / (2 * upper * d)
	local middle = root + along * (upper * cosA) + side * (upper * math.sqrt(math.max(0, 1 - cosA * cosA)))
	return middle, root + along * d
end

return Limb
