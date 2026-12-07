--!strict
--[[
	Reach: who an event in the world is sent to (Net.toNear). Plain
	arithmetic with no engine calls, so its tests run outside Studio.

	An event happens at a point (a hit, an impact) or along a path (a
	bullet's whole flight, from its muzzle to where its life runs out). A
	player is sent it when their spot is within `radius` studs of that point
	or of any part of that path, so a long shot reaches players by its
	start, its end and everywhere between. The path is a straight line: a
	bullet's drop bends its arc a few studs off it, nothing beside the radius.

	  also     always sent, wherever they are: the shooter of a hit or impact
	  except   never sent: a shooter whose own device drew it already
	A shot's target stands on its path, so it is always in reach.
	A player whose spot is unknown (no character yet) is sent everything:
	a missed shot is worse than one extra message.
]]

local Reach = {}

local POINT_PATH = 1e-6 -- squared studs: a path shorter than this is measured as a point

export type Near = {
	at: Vector3, -- where it happens, or where its path starts
	to: Vector3?, -- where its path ends
	also: { Player }?,
	except: Player?,
}

-- Studs from `spot` to the segment from `at` to `to` (just `at` when there is no `to`).
function Reach.distance(spot: Vector3, at: Vector3, to: Vector3?): number
	if to == nil then
		return (spot - at).Magnitude
	end
	local path = to - at
	local length2 = path:Dot(path)
	if length2 < POINT_PATH then
		return (spot - at).Magnitude
	end
	local along = math.clamp((spot - at):Dot(path) / length2, 0, 1)
	return (spot - (at + path * along)).Magnitude
end

-- Is `who`, standing at `spot` (nil: unknown), sent the event `near`?
function Reach.includes(near: Near, who: Player, spot: Vector3?, radius: number): boolean
	if who == near.except then
		return false
	end
	if near.also and table.find(near.also, who) then
		return true
	end
	return spot == nil or Reach.distance(spot, near.at, near.to) <= radius
end

return Reach
