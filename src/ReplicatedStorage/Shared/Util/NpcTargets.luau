--!strict
--[[
	NpcTargets: which players a creature or boss can see, reach or chase. The
	server's creature services share it so they all judge "alive" and "near"
	the same way.

	  NpcTargets.livingRoot(player)  the root and Humanoid of a living character,
	                                 or nil, nil
	  NpcTargets.near(point, radius, band?)
	                                 living players within radius of point (flat)
	                                 whose root sits inside band (studs above
	                                 point; default GROUND_BAND)
	  NpcTargets.within(centre, radius)
	                                 living players within radius of centre (flat)
	  NpcTargets.nearest(from, current, leashCentre, leashRadius, aggro, stickiness)
	                                 the closest living player inside the leash
	                                 circle and closer than aggro; the current
	                                 target counts as stickiness times as far, so
	                                 a near tie doesn't flip the chase
]]

local Players = game:GetService("Players")

local NpcTargets = {}

export type Band = { low: number, high: number }

-- A player standing on the ground beside the creature, not one on a roof above it.
NpcTargets.GROUND_BAND = table.freeze({ low = -3, high = 6 }) :: Band
-- How much closer the current target counts, so the chase doesn't flip on a near tie.
NpcTargets.STICKINESS = 0.8

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

function NpcTargets.livingRoot(player: Player): (BasePart?, Humanoid?)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or humanoid.Health <= 0 or root == nil or not root:IsA("BasePart") then
		return nil, nil
	end
	return root, humanoid
end

function NpcTargets.near(point: Vector3, radius: number, band: Band?): { Player }
	local heights = band or NpcTargets.GROUND_BAND
	local list = {}
	for _, player in Players:GetPlayers() do
		local root = NpcTargets.livingRoot(player)
		if root then
			local offset = root.Position - point
			if flat(offset).Magnitude <= radius and offset.Y > heights.low and offset.Y < heights.high then
				table.insert(list, player)
			end
		end
	end
	return list
end

function NpcTargets.within(centre: Vector3, radius: number): { Player }
	local list = {}
	for _, player in Players:GetPlayers() do
		local root = NpcTargets.livingRoot(player)
		if root and flat(root.Position - centre).Magnitude <= radius then
			table.insert(list, player)
		end
	end
	return list
end

function NpcTargets.nearest(
	from: Vector3,
	current: Player?,
	leashCentre: Vector3,
	leashRadius: number,
	aggro: number,
	stickiness: number
): Player?
	local best, bestDistance = nil, math.huge
	for _, player in Players:GetPlayers() do
		local root = NpcTargets.livingRoot(player)
		if root == nil or flat(root.Position - leashCentre).Magnitude > leashRadius then
			continue
		end
		local distance = flat(root.Position - from).Magnitude
		if player == current then
			distance *= stickiness
		end
		if distance < aggro and distance < bestDistance then
			best, bestDistance = player, distance
		end
	end
	return best
end

return NpcTargets
