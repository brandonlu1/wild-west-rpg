--!strict
--[[
	NpcGround: where the ground is under a creature, and spots inside its home.
	The server's creature and boss services share it.

	  NpcGround.worldParams(services, own)
	      raycast params that see only the world: they skip creature bodies
	      (services.Entities), the players' hitbox characters
	      (services.PlayerHitboxes), the Hitboxes and PlayerHitboxes folders and
	      the service's own folder (own may be nil)
	  NpcGround.groundAt(point, floorY, params)
	      the ground's height under point, cast from above point (or floorY if
	      that is higher); floorY when the ray hits nothing
	  NpcGround.clampToCircle(point, centre, radius)
	      point pulled back inside the circle (its height kept), and whether it moved
	  NpcGround.randomInCircle(centre, radius, rng)
	      an evenly spread random spot in the circle, at centre's height
]]

local Workspace = game:GetService("Workspace")

local NpcGround = {}

-- The two server services worldParams reads; a service passes its registry.
export type WorldSources = {
	Entities: { bodies: () -> { Instance } },
	PlayerHitboxes: { characters: () -> { Instance } },
}

-- Ground rays start this far above the floor (or the point, if higher): never under
-- the ground where a pad's edge rises, and an underground point (a burrow, a tunnel)
-- still finds the surface above it.
local CAST_ABOVE = 60
local CAST_DEPTH = 300
local HITBOX_FOLDERS = { "Hitboxes", "PlayerHitboxes" }

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

function NpcGround.worldParams(services: WorldSources, own: Instance?): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local skip = services.Entities.bodies() -- a new list each call, so adding to it is safe
	for _, item in services.PlayerHitboxes.characters() do
		table.insert(skip, item)
	end
	for _, name in HITBOX_FOLDERS do
		local item = Workspace:FindFirstChild(name)
		if item then
			table.insert(skip, item)
		end
	end
	if own then
		table.insert(skip, own)
	end
	params.FilterDescendantsInstances = skip
	return params
end

function NpcGround.groundAt(point: Vector3, floorY: number, params: RaycastParams): number
	local from = Vector3.new(point.X, math.max(point.Y, floorY) + CAST_ABOVE, point.Z)
	local result = Workspace:Raycast(from, Vector3.new(0, -CAST_DEPTH, 0), params)
	return if result then result.Position.Y else floorY
end

function NpcGround.clampToCircle(point: Vector3, centre: Vector3, radius: number): (Vector3, boolean)
	local offset = flat(point - centre)
	if offset.Magnitude <= radius then
		return point, false
	end
	local edge = centre + offset.Unit * radius
	return Vector3.new(edge.X, point.Y, edge.Z), true
end

function NpcGround.randomInCircle(centre: Vector3, radius: number, rng: Random): Vector3
	local angle = rng:NextNumber(0, 2 * math.pi)
	-- the square root spreads spots evenly over the area instead of bunching them at the middle
	local reach = radius * math.sqrt(rng:NextNumber())
	return centre + Vector3.new(math.cos(angle) * reach, 0, math.sin(angle) * reach)
end

return NpcGround
