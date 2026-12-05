--[[
	HomeGround: a monster home (Shared/Tables/WorldMap Homes) placed on the
	terrain, for the server's monster services. A home's pad is levelled by
	tools/terrain/territory.luau, so one ray from high above finds its floor.

	  HomeGround.centre(name)    the home's middle on the ground
	  HomeGround.approach(name)  the point players come from, on the ground
	  HomeGround.at(x, z, what)  any spot on the ground, e.g. a demo arena that
	                             isn't on the map (what names it in a warning)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local WorldMap = require(ReplicatedStorage.Shared.Tables.WorldMap)

local HomeGround = {}

local CAST_FROM = 2000 -- above the tallest ground on the map
local CAST_DEPTH = 4000

local function onGround(x: number, z: number, what: string): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace.Terrain }
	local hit = Workspace:Raycast(Vector3.new(x, CAST_FROM, z), Vector3.new(0, -CAST_DEPTH, 0), params)
	if not hit then
		-- no terrain under a home means the map was not built; the monsters stand at 0 so the game still runs
		warn(string.format("HomeGround: no terrain under %s at %.0f, %.0f; using height 0", what, x, z))
		return Vector3.new(x, 0, z)
	end
	return hit.Position
end

local function homeOf(name: string): WorldMap.Home
	local home = WorldMap.Homes[name]
	assert(home, "HomeGround: no home named " .. tostring(name))
	return home
end

function HomeGround.at(x: number, z: number, what: string): Vector3
	return onGround(x, z, what)
end

function HomeGround.centre(name: string): Vector3
	local home = homeOf(name)
	return onGround(home.x, home.z, name)
end

function HomeGround.approach(name: string): Vector3
	local home = homeOf(name)
	return onGround(home.approachX, home.approachZ, name .. "'s approach")
end

return HomeGround
