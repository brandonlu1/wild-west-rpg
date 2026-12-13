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
	                                 point): GROUND_BAND by default, ANY_HEIGHT to
	                                 ignore height
	  NpcTargets.nearest(chase)      the closest living player inside the leash
	                                 circle and closer than aggro; the current
	                                 target counts as stickiness times as far, so
	                                 a near tie doesn't flip the chase
]]

local Players = game:GetService("Players")

local NpcTargets = {}

export type Band = { low: number, high: number }

export type Chase = {
	from: Vector3, -- where the creature is
	current: Player?, -- who it chases now
	leashCentre: Vector3,
	leashRadius: number, -- players outside this circle are ignored
	aggro: number?, -- studs it notices a player from; no limit if nil
	stickiness: number?, -- DEFAULT_STICKINESS if nil
}

-- A player standing on the ground beside the creature, not one on a roof above it.
NpcTargets.GROUND_BAND = table.freeze({ low = -3, high = 6 }) :: Band
NpcTargets.ANY_HEIGHT = table.freeze({ low = -math.huge, high = math.huge }) :: Band

-- How much closer the current target counts, so the chase doesn't flip on a near tie.
local DEFAULT_STICKINESS = 0.8
-- Bosses hold on to their current target harder than creatures do.
NpcTargets.BOSS_STICKINESS = 0.7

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

function NpcTargets.nearest(chase: Chase): Player?
	local aggro = chase.aggro or math.huge
	local stickiness = chase.stickiness or DEFAULT_STICKINESS
	local best, bestDistance = nil, math.huge
	for _, player in Players:GetPlayers() do
		local root = NpcTargets.livingRoot(player)
		if root == nil or flat(root.Position - chase.leashCentre).Magnitude > chase.leashRadius then
			continue
		end
		local distance = flat(root.Position - chase.from).Magnitude
		if player == chase.current then
			distance *= stickiness
		end
		if distance < aggro and distance < bestDistance then
			best, bestDistance = player, distance
		end
	end
	return best
end

return NpcTargets
