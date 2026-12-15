--!strict
--[[
	Glass.Pools: the soft light a plate's glass holds in a corner. The canvas
	draws each pool as radial-gradient(sizeX% sizeY% at a corner, colour alpha,
	transparent stop%), so its reach is a share of the plate's width and height.
	A UIGradient is a straight ramp, so a pool here fades from its corner to
	the line between the two points where the canvas's pool ends on the edges,
	laid out again whenever the plate's shape changes.

	  Pools.radial(corner, size, stop, alpha, colour) -> Pool   the canvas's numbers
	  Pools.lay(gradient, pool?, plateSize)   nil pool: the layer shows nothing

	How Roblox lays a UIGradient out (measured in Studio, 2026-12-14): t runs
	0 to 1 along Rotation over the box's chord through its centre (the shorter
	of width / |cos| and height / |sin|, in pixels), and Offset moves the ramp
	by a share of the box's width and height.
]]

export type Corner = "topLeft" | "bottomRight"

export type Pool = {
	corner: Corner,
	reach: Vector2, -- where the light ends along each edge, as shares of the plate's width and height
	alpha: number,
	colour: Color3,
}

local CLEAR = NumberSequence.new(1)
local FULL_RAMP = 0.999 -- a ramp ending this close to the box's far side runs to it

local Pools = {}

function Pools.radial(corner: Corner, size: Vector2, stop: number, alpha: number, colour: Color3): Pool
	assert(size.X > 0 and size.Y > 0 and stop > 0, "Glass.Pools.radial: size and stop must be above 0")
	assert(alpha >= 0 and alpha <= 1, "Glass.Pools.radial: alpha runs 0 to 1")
	return table.freeze({ corner = corner, reach = size * stop, alpha = alpha, colour = colour })
end

-- Points `gradient` (on a layer filling the plate) so it draws `pool` on a plate of `plateSize`.
function Pools.lay(gradient: UIGradient, pool: Pool?, plateSize: Vector2)
	local w, h = plateSize.X, plateSize.Y
	if pool == nil or w <= 0 or h <= 0 then
		gradient.Transparency = CLEAR
		return
	end
	local rx, ry = pool.reach.X * w, pool.reach.Y * h
	-- The ramp runs square to the line from (rx, 0) to (0, ry).
	local angle = math.atan2(rx, ry)
	local c, s = math.cos(angle), math.sin(angle)
	local chord = math.min(w / c, h / s)
	local clear = rx * ry / math.sqrt(rx * rx + ry * ry) -- the corner's distance to that line
	local shift = chord / 2 - (w * c + h * s) / 2 -- moves t = 0 onto the corner
	if pool.corner == "topLeft" then
		gradient.Rotation = math.deg(angle)
		gradient.Offset = Vector2.new(shift * c / w, shift * s / h)
	else
		gradient.Rotation = math.deg(angle) + 180
		gradient.Offset = Vector2.new(-shift * c / w, -shift * s / h)
	end
	local ends = clear / chord
	if ends >= FULL_RAMP then
		gradient.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1 - pool.alpha),
			NumberSequenceKeypoint.new(1, 1 - pool.alpha * math.max(0, 1 - 1 / ends)),
		})
	else
		gradient.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1 - pool.alpha),
			NumberSequenceKeypoint.new(ends, 1),
			NumberSequenceKeypoint.new(1, 1),
		})
	end
end

return Pools
