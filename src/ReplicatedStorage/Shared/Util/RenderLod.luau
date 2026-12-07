--!strict
--[[
	RenderLod (device side)

	How often a client renderer poses one creature, from where this device's
	camera is. Posing every creature on the map every frame cost about 10 ms
	of a 16.7 ms frame (measured 2026-12-03: snake boss 1.9 ms even asleep in
	its arena, giant snake 1.0, rattlesnake 0.6, scorpion 0.5, tarantula 0.5,
	horse 0.25, coyote or wolf 0.2), so creatures nobody can see are posed
	less often or not at all:

	  within near of the camera, any side        every frame
	  on screen, nearer than full                every frame
	  on screen, nearer than mid                 MID_RATE a second
	  on screen, further                         FAR_RATE a second
	  off screen, nearer than off                OFF_RATE a second
	  off screen, further                        not posed (it catches up the
	                                             moment it can be seen)

	The distances are by this device's quality tier (DISTANCES,
	Shared.Util.Quality): a low-end device poses fewer creatures every frame.

	A skipped creature keeps its last pose. When it is posed again it gets the
	whole time since its last pose as its dt, so speeds measured from how far
	it moved stay right and every eased value catches up in one step. Gates
	start at random points, so the slowed creatures don't all land on the
	same frame.

	  local view = RenderLod.view()                     -- once per frame
	  local gate = RenderLod.gate()                     -- one per creature
	  local step = RenderLod.step(gate, view, at, radius, dt, force, least)
	  if step then Look.update(look, now, step) end     -- nil = skip this frame
	  RenderLod.take(gate)                              -- all time owed, now

	`radius` is about how far the creature reaches from `at` (a snake's tail,
	a scorpion's claws), so one half on screen counts as on screen. `force`
	poses it every frame whatever the camera sees (a boss while this player is
	in its fight: its warnings and muzzle must follow every frame). `least`
	is the fewest poses a second it gets wherever it is, for a Look that
	starts and stops sounds as it poses (a looped one would play on while it
	went unposed).
]]

local Workspace = game:GetService("Workspace")

local Quality = require(script.Parent.Quality)

local RenderLod = {}

export type Distances = {
	near: number, -- studs from the camera: every frame, even behind it
	full: number, -- on screen and this near: every frame
	mid: number, -- on screen and this near: MID_RATE
	off: number, -- off screen and this near: OFF_RATE
}

-- By quality tier; medium and high are the distances measured on 2026-12-03.
RenderLod.DISTANCES = {
	high = { near = 60, full = 160, mid = 320, off = 140 },
	medium = { near = 60, full = 160, mid = 320, off = 140 },
	low = { near = 40, full = 100, mid = 200, off = 90 },
} :: { low: Distances, medium: Distances, high: Distances }
RenderLod.MID_RATE = 30 -- poses a second
RenderLod.FAR_RATE = 10 -- poses a second, on screen further than the tier's mid
RenderLod.OFF_RATE = 6 -- poses a second

local EVERY = math.huge

export type View = {
	valid: boolean,
	at: Vector3,
	look: Vector3,
	half: number, -- radians from the screen's centre to its corner
}

export type Gate = {
	owed: number, -- seconds since its last pose
}

-- Where the camera is and how wide it sees, this frame.
function RenderLod.view(camera: Camera?): View
	local cam = camera or Workspace.CurrentCamera
	if cam == nil then
		return { valid = false, at = Vector3.zero, look = -Vector3.zAxis, half = math.pi }
	end
	local cf = cam.CFrame
	local size = cam.ViewportSize
	local tanV = math.tan(math.rad(cam.FieldOfView) / 2)
	local aspect = if size.Y > 0 then size.X / size.Y else 16 / 9
	local tanH = tanV * aspect
	return {
		valid = true,
		at = cf.Position,
		look = cf.LookVector,
		half = math.atan(math.sqrt(tanV * tanV + tanH * tanH)),
	}
end

-- Poses a second this creature should get (math.huge = every frame, 0 = none).
function RenderLod.rate(view: View, at: Vector3, radius: number): number
	if not view.valid then
		return EVERY
	end
	local distances = Quality.at(RenderLod.DISTANCES)
	local offset = at - view.at
	local dist = offset.Magnitude
	if dist <= distances.near + radius then
		return EVERY
	end
	local angle = math.acos(math.clamp(offset:Dot(view.look) / dist, -1, 1))
	local spread = math.asin(math.min(radius / dist, 1))
	local reach = dist - radius
	if angle - spread <= view.half then
		if reach <= distances.full then
			return EVERY
		elseif reach <= distances.mid then
			return RenderLod.MID_RATE
		end
		return RenderLod.FAR_RATE
	end
	if reach <= distances.off then
		return RenderLod.OFF_RATE
	end
	return 0
end

function RenderLod.gate(): Gate
	-- A random start spreads the slowed poses over the frames.
	return { owed = math.random() / RenderLod.OFF_RATE }
end

-- The dt to pose with this frame, or nil to keep last frame's pose.
function RenderLod.step(
	gate: Gate,
	view: View,
	at: Vector3,
	radius: number,
	dt: number,
	force: boolean?,
	least: number?
): number?
	gate.owed += dt
	if gate.owed <= 0 then
		return nil -- no time has passed (the Looks divide by it)
	end
	local rate = if force then EVERY else RenderLod.rate(view, at, radius)
	if least and rate < least then
		rate = least
	end
	if rate == EVERY or (rate > 0 and gate.owed >= 1 / rate) then
		local step = gate.owed
		gate.owed = 0
		return step
	end
	return nil
end

-- All the time owed since its last pose, now (for a creature something else
-- decides about: a hitched horse is drawn when its caravan is).
function RenderLod.take(gate: Gate): number
	local step = gate.owed
	gate.owed = 0
	return step
end

return RenderLod
