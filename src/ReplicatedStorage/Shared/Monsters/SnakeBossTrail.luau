--!strict
--[[
	SnakeBossTrail: the ground path Old Rattlebarrel's body lies along.
	Shared by devices (the body, Client SnakeBossRenderer.Look) and the
	server (the hitboxes along the body, Server Npc/SnakeBoss), so both lay
	it the same way.

	A trail is a list of points, newest first: trail[1] is under the root,
	where the neck leaves the ground, and the body lies back along it.
	Wherever the root goes it lays a point, so the body follows the path its
	front took: the slither, the charge's rush, the dive's arc through the
	air (user, 2026-12-02: "the snake doesn't always need to be coiled up"),
	which falls to the ground once it lands (settle). Both lay it straight, with SnakeBoss.followTrail; Shared
	SnakeBossBody sets the body out to the side of it in an S and curls it
	into the coil, for the body devices draw and the server's hitboxes.
]]

local Trail = {}

export type Trail = { Vector3 }

local UP = Vector3.new(0, 1, 0)

local function flatUnit(v: Vector3, fallback: Vector3): Vector3
	local f = Vector3.new(v.X, 0, v.Z)
	return if f.Magnitude > 1e-4 then f.Unit else fallback
end

Trail.flatUnit = flatUnit

-- A fresh trail: `length` studs straight back from `base` (the ground under
-- the root, facing its way), a point every `step` studs, waving `wave`
-- studs either side once every `period` studs.
function Trail.lay(base: CFrame, length: number, step: number, wave: number, period: number): Trail
	local back = -flatUnit(base.LookVector, Vector3.new(0, 0, -1))
	local side = Vector3.new(-back.Z, 0, back.X)
	local trail: Trail = {}
	local d = 0
	while d <= length do
		table.insert(trail, base.Position + back * d + side * (wave * math.sin(d / period * 2 * math.pi)))
		d += step
	end
	return trail
end

-- The point `distance` studs back along the trail (past its end: straight on).
function Trail.along(trail: Trail, distance: number): Vector3
	local walked = 0
	for i = 1, #trail - 1 do
		local a, b = trail[i], trail[i + 1]
		local step = (b - a).Magnitude
		if walked + step >= distance and step > 1e-5 then
			return a:Lerp(b, (distance - walked) / step)
		end
		walked += step
	end
	local last = trail[#trail]
	local before = trail[math.max(#trail - 1, 1)]
	local dir = if (last - before).Magnitude > 1e-5 then (last - before).Unit else Vector3.new(0, 0, 1)
	return last + dir * (distance - walked)
end

-- The index of a trail point exactly `distance` back along it (one is put
-- in if none is there).
function Trail.pointAt(trail: Trail, distance: number): number
	local walked = 0
	for i = 1, #trail - 1 do
		local a, b = trail[i], trail[i + 1]
		local step = (b - a).Magnitude
		if walked + step >= distance and step > 1e-5 then
			local f = (distance - walked) / step
			if f < 1e-3 then
				return i
			elseif f > 1 - 1e-3 then
				return i + 1
			end
			table.insert(trail, i + 1, a:Lerp(b, f))
			return i + 1
		end
		walked += step
	end
	return #trail
end

-- Points every `step` studs back along the trail from its start (past its
-- end: straight on), in one walk: `count` steps, so count + 1 points.
function Trail.sample(trail: Trail, step: number, count: number): { Vector3 }
	local points: { Vector3 } = { trail[1] }
	local i, walked = 1, 0 -- trail[i] is `walked` studs back
	for n = 1, count do
		local d = n * step
		while i < #trail and walked + (trail[i + 1] - trail[i]).Magnitude < d do
			walked += (trail[i + 1] - trail[i]).Magnitude
			i += 1
		end
		if i < #trail then
			local a, b = trail[i], trail[i + 1]
			local length = (b - a).Magnitude
			points[n + 1] = if length > 1e-5 then a:Lerp(b, (d - walked) / length) else a
		else
			local last = trail[#trail]
			local before = trail[math.max(#trail - 1, 1)]
			local dir = if (last - before).Magnitude > 1e-5 then (last - before).Unit else Vector3.new(0, 0, 1)
			points[n + 1] = last + dir * (d - walked)
		end
	end
	return points
end

-- The root moved `moved` (flat) facing `ahead` (flat unit): backing up
-- slides the whole trail back with it (a snake can't reverse along its own
-- body). Returns the rest of the move, forward or sideways.
function Trail.slideBack(trail: Trail, moved: Vector3, ahead: Vector3): Vector3
	local back = moved:Dot(ahead)
	if back >= 0 then
		return moved
	end
	local shift = ahead * back
	for i = 1, #trail do
		trail[i] += shift
	end
	return moved - shift
end

-- The root's new point (`crumb`: the ground under it) goes on the front,
-- in place of the last one while they are closer than `gap`; the trail is
-- cut to `keep` studs.
function Trail.push(trail: Trail, crumb: Vector3, gap: number, keep: number)
	if #trail >= 2 and (crumb - trail[2]).Magnitude < gap then
		trail[1] = crumb
	else
		table.insert(trail, 1, crumb)
	end
	local walked = 0
	for i = 2, #trail do
		walked += (trail[i] - trail[i - 1]).Magnitude
		if walked > keep then
			for _ = #trail, i + 1, -1 do
				table.remove(trail)
			end
			break
		end
	end
end

-- What is left up in the air (the dive's arc, laid as it flew) falls to
-- `floor` (the ground under the root, once it has landed): a share `rate`
-- of its height a second, the same however the steps fall.
function Trail.settle(trail: Trail, floor: number, rate: number, dt: number)
	local keep = math.exp(-rate * dt)
	for i = 2, #trail do
		local p = trail[i]
		if p.Y > floor + 1e-3 then
			trail[i] = Vector3.new(p.X, floor + (p.Y - floor) * keep, p.Z)
		end
	end
end

-- No folds (SnakeRenderer.Look's straighten): wherever the trail behind
-- the root turns sharper than the body can bend, the rest of it is swung
-- round, and the bends after that turn back toward the old line as far as
-- they may, so a turn in place curls the front of the body round and the
-- rest only shifts. `ahead`: the way the root faces (flat unit); the first
-- `count` chords of `chord` studs are checked; the first may turn `first`
-- radians off straight back, the others `most` each.
function Trail.straighten(trail: Trail, ahead: Vector3, chord: number, count: number, first: number, most: number)
	local prev = -ahead
	local swung = 0
	local a = trail[1]
	for k = 0, count - 1 do
		local b = Trail.along(trail, (k + 1) * chord)
		local dir = Vector3.new(b.X - a.X, 0, b.Z - a.Z)
		if dir.Magnitude > 1e-4 then
			dir = dir.Unit
			local angle = math.atan2(prev:Cross(dir).Y, prev:Dot(dir))
			local limit = if k == 0 then first else most
			local turnBy = math.clamp(angle - swung, -limit, limit) - angle
			if math.abs(turnBy) > 1e-4 then
				swung += turnBy
				local turn = CFrame.fromAxisAngle(UP, turnBy)
				local from = Trail.pointAt(trail, k * chord)
				local pivot = trail[from]
				for j = from + 1, #trail do
					trail[j] = pivot + turn:VectorToWorldSpace(trail[j] - pivot)
				end
				b = pivot + turn:VectorToWorldSpace(b - pivot)
				dir = turn:VectorToWorldSpace(dir)
			end
			prev = dir
		end
		a = b
	end
end

return Trail
