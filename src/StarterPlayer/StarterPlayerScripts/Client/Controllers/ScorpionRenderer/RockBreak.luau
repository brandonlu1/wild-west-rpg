--!strict
--[[
	ScorpionRenderer.RockBreak: a rock bursting into the pieces it was cut
	into along its own painted cracks (tools/terrain/breakables.py; user
	2026-12-03: "make the rock breaking more realistic ... break where the
	cracks are"), drawn on this device only.

	The same fall as the preview clips the user approved (breakables.py
	debris()), in Luau. The pieces appear exactly where they sat in the whole
	rock; the rock may shake first (`shake` seconds) and the cracks open
	(`open` seconds, `openDist` studs apart, away from the rock's middle).
	Then each piece gets the rock's own velocity, a push away from the hit
	and a lift, both strongest next to the hit and down to 30% at `reach`
	studs (far pieces mostly slump), a spin and an outward tip. They fly
	under Workspace gravity and land on their own hull corners
	(Shared.Tables.BreakableHulls), so they lie on their faces: a hard
	landing bounces and loses most of its slide and spin, a piece whose
	weight hangs past the edge it rests on tips over that edge, and it rolls
	instead of skating. They lie still for `lie` seconds, then sink and
	shrink away over `sink`.

	The pieces are anchored, untouchable parts moved by CFrame: nothing for
	players to bump into and nothing for the server-authority movement to
	correct. They stop only on solid ground (Shared.Util.GroundRay) and pass
	through each other, as in the preview.

	  local step = RockBreak.burst("ThrowRock", origin, scale, options, folder)
	  -- nil until ReplicatedStorage.Art.breakables has loaded; otherwise call
	  -- step(secondsSinceBurstCall) every frame until it returns false

	`origin` is the whole rock's own origin in the world (the glb's: the
	thrown rock's centre of mass, the desert Boulder's foot) and `scale` its
	size against the Blender model.
]]

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local BreakableHulls = require(ReplicatedStorage.Shared.Tables.BreakableHulls)
local GroundRay = require(ReplicatedStorage.Shared.Util.GroundRay)

local RockBreak = {}

export type Options = {
	centre: Vector3, -- where it was hit
	velocity: Vector3?, -- the rock's own, carried into every piece
	push: number, -- studs/s away from the hit
	up: number, -- studs/s of lift
	spin: number, -- rad/s, random axis
	tip: number?, -- rad/s outward (default 3)
	reach: number, -- studs over which push and lift fade to 30%
	shake: number?, -- seconds the whole rock shakes first, along shakeDir
	shakeDir: Vector3?,
	open: number?, -- seconds the cracks take to open before the burst
	openDist: number?, -- studs each piece moves apart by then
	lie: number?, -- seconds after the burst before the pieces sink (default 2.2)
	sink: number?, -- seconds to sink (default 0.6)
	rest: number?, -- a ground height: the whole rock (and centre) is lifted so its lowest corner sits on it
	seed: number?,
}

type Body = {
	part: MeshPart,
	size: Vector3,
	com: Vector3, -- centre of mass, from the part's centre (its own frame)
	rel: { Vector3 }, -- hull corners from the centre of mass (own frame)
	world: { Vector3 }, -- the same, turned into the world (scratch)
	rest: CFrame, -- where it sat in the whole rock
	gap: Vector3, -- how far its crack opens
	pos: Vector3, -- centre of mass, world
	rot: CFrame, -- rotation only
	vel: Vector3,
	w: Vector3, -- angular velocity, world
	size2: number,
	depth: number, -- how far it sinks at the end
	floor: number, -- ground height under it
	still: number, -- seconds it has lain still
	asleep: boolean,
}

local STEP = 1 / 180 -- the preview's 30 fps x 6 substeps
local UP = Vector3.yAxis
local SHAKE = { 0, 0.12, -0.1, 0.06 } -- the preview's shake, studs at scale 1, a quarter each

local ground = GroundRay.new(Instance.new("Folder")) -- skips characters; pieces don't collide, so it passes them

local function turn(o: Vector2, a: Vector2, b: Vector2): number
	return (a.X - o.X) * (b.Y - o.Y) - (a.Y - o.Y) * (b.X - o.X)
end

-- Contact points (x, z from the centre of mass) -> nil when the centre of
-- mass is over the patch they span (the piece stands), else the patch's
-- nearest point to it (the piece tips over that).
local function supportPoint(points: { Vector2 }): Vector2?
	local seen: { [number]: boolean } = {}
	local pts: { Vector2 } = {}
	for _, p in points do
		local key = math.round(p.X * 1e4) * 1e6 + math.round(p.Y * 1e4)
		if not seen[key] then
			seen[key] = true
			table.insert(pts, p)
		end
	end
	table.sort(pts, function(a, b)
		return if a.X == b.X then a.Y < b.Y else a.X < b.X
	end)
	local hull: { Vector2 } = pts
	if #pts >= 3 then
		local lower, upper = {}, {}
		for _, q in pts do
			while #lower >= 2 and turn(lower[#lower - 1], lower[#lower], q) <= 0 do
				table.remove(lower)
			end
			table.insert(lower, q)
		end
		for i = #pts, 1, -1 do
			local q = pts[i]
			while #upper >= 2 and turn(upper[#upper - 1], upper[#upper], q) <= 0 do
				table.remove(upper)
			end
			table.insert(upper, q)
		end
		table.remove(lower)
		table.remove(upper)
		hull = lower
		for _, q in upper do
			table.insert(hull, q)
		end
		if #hull >= 3 then
			local inside = true
			for i = 1, #hull do
				if turn(hull[i], hull[i % #hull + 1], Vector2.zero) <= 0 then
					inside = false
					break
				end
			end
			if inside then
				return nil
			end
		end
	end
	local best, bestDistance = hull[1], math.huge
	for i = 1, #hull do
		local a, b = hull[i], hull[i % #hull + 1]
		local ab = b - a
		local length = ab:Dot(ab)
		local t = if length < 1e-12 then 0 else math.clamp(-a:Dot(ab) / length, 0, 1)
		local q = a + ab * t
		if q.Magnitude < bestDistance then
			best, bestDistance = q, q.Magnitude
		end
	end
	return best
end

local function stepBody(b: Body, dt: number, gravity: number)
	b.vel -= UP * (gravity * dt)
	b.pos += b.vel * dt
	local spin = b.w.Magnitude
	if spin > 1e-6 then
		b.rot = CFrame.fromAxisAngle(b.w / spin, spin * dt) * b.rot
	end
	local lowY = math.huge
	for k, r in b.rel do
		local q = b.rot:VectorToWorldSpace(r)
		b.world[k] = q
		if q.Y < lowY then
			lowY = q.Y
		end
	end
	local low = lowY + b.pos.Y - b.floor
	if low >= 0.02 then
		b.still = 0
		return
	end
	if low < 0 then
		b.pos -= UP * low
	end
	if b.vel.Y < 0 then -- a bounce: most of the drop and some of the slide and spin are lost
		if b.vel.Y < -14 then
			b.vel = Vector3.new(b.vel.X * 0.62, -b.vel.Y * 0.28, b.vel.Z * 0.62)
			b.w *= 0.55
		else
			b.vel = Vector3.new(b.vel.X, 0, b.vel.Z)
		end
	end
	local touch: { Vector2 } = {}
	local sum, n = Vector3.zero, 0
	for _, q in b.world do
		if q.Y - lowY < 0.05 then
			table.insert(touch, Vector2.new(q.X, q.Z))
			sum += q
			n += 1
		end
	end
	local edge = supportPoint(touch)
	local contact: Vector3
	if edge == nil then -- stands on its footing: settles
		contact = sum / n
		b.w *= math.max(0, 1 - 10 * dt)
	else -- its weight hangs past the edge: gravity tips it over
		contact = Vector3.new(edge.X, lowY, edge.Y)
		local arm = Vector3.new(edge.X, 0, edge.Y)
		b.w += (-arm):Cross(Vector3.new(0, -gravity, 0)) / (arm:Dot(arm) + b.size2) * dt
		b.w *= math.max(0, 1 - 2 * dt)
	end
	-- It rolls on the ground instead of skating: the contact point stops.
	local roll = -b.w:Cross(contact)
	local k = math.min(1, 20 * dt)
	b.vel = Vector3.new(b.vel.X + (roll.X - b.vel.X) * k, b.vel.Y, b.vel.Z + (roll.Z - b.vel.Z) * k)
	if b.vel.Magnitude < 0.05 and b.w.Magnitude < 0.05 then
		b.still += dt
		b.asleep = b.still > 0.3
	else
		b.still = 0
	end
end

-- The pieces of `set` ("ThrowRock" or "Boulder"), sorted by name.
local function templates(set: string): { MeshPart }
	local art = ReplicatedStorage:FindFirstChild("Art")
	local kit = art and art:FindFirstChild("breakables")
	local found: { MeshPart } = {}
	if kit == nil then
		return found
	end
	for _, item in kit:GetChildren() do
		if item:IsA("MeshPart") and string.match(item.Name, "^" .. set .. "_P%d+$") and BreakableHulls[item.Name] then
			table.insert(found, item)
		end
	end
	table.sort(found, function(a, b)
		return a.Name < b.Name
	end)
	return found
end

-- Fetches the pieces' meshes and colour maps (and the whole thrown rock's)
-- as soon as the kit arrives, so the first break on this device doesn't
-- show grey pieces while their maps download (seen in Studio 2026-12-03).
function RockBreak.preload()
	task.spawn(function()
		local art = ReplicatedStorage:WaitForChild("Art", 60)
		local kit = art and art:WaitForChild("breakables", 60)
		if kit then
			pcall(function()
				ContentProvider:PreloadAsync(kit:GetDescendants())
			end)
		end
	end)
end

function RockBreak.ready(set: string): boolean
	return #templates(set) > 0
end

function RockBreak.burst(set: string, origin: CFrame, scale: number, o: Options, folder: Instance): ((number) -> boolean)?
	local list = templates(set)
	if #list == 0 then
		return nil
	end
	local rng = if o.seed then Random.new(o.seed) else Random.new()
	local centre = o.centre

	-- Where each piece sits in the whole rock.
	local frames: { CFrame } = {}
	for i, template in list do
		frames[i] = origin * CFrame.new(template.Position * scale)
	end
	if o.rest then
		local low = math.huge
		for i, template in list do
			for _, p in BreakableHulls[template.Name] do
				low = math.min(low, frames[i]:PointToWorldSpace(p * scale).Y)
			end
		end
		local lift = Vector3.new(0, o.rest + 0.03 - low, 0)
		for i in frames do
			frames[i] += lift
		end
		centre += lift
	end

	local bodies: { Body } = {}
	local middle = Vector3.zero
	for i, template in list do
		local points = BreakableHulls[template.Name]
		local com = Vector3.zero
		for _, p in points do
			com += p
		end
		com = com * scale / #points
		local rel = table.create(#points)
		for k, p in points do
			rel[k] = p * scale - com
		end
		local part = template:Clone()
		part.Name = template.Name
		part.Size = template.Size * scale
		part.Color = Color3.new(1, 1, 1) -- its colour map draws it
		part.Material = Enum.Material.SmoothPlastic
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = true
		part.Massless = true
		part.CFrame = frames[i]
		local biggest = math.max(part.Size.X, part.Size.Y, part.Size.Z)
		local pos = frames[i]:PointToWorldSpace(com)
		middle += pos
		bodies[i] = {
			part = part,
			size = part.Size,
			com = com,
			rel = rel,
			world = table.create(#rel),
			rest = frames[i],
			gap = Vector3.zero,
			pos = pos,
			rot = frames[i].Rotation,
			vel = Vector3.zero,
			w = Vector3.zero,
			size2 = biggest * biggest / 12,
			depth = biggest * 0.9 + 0.3,
			floor = o.rest or (pos.Y - 60),
			still = 0,
			asleep = false,
		}
	end
	middle /= #bodies

	for _, b in bodies do
		local out = Vector3.new(b.pos.X - centre.X, 0, b.pos.Z - centre.Z)
		out = if out.Magnitude > 1e-4 then out.Unit else Vector3.xAxis
		local near = math.max(0.3, 1 - (b.pos - centre).Magnitude / o.reach)
		b.vel = (o.velocity or Vector3.zero)
			+ out * (o.push * near * rng:NextNumber(0.8, 1.2))
			+ UP * (o.up * near * rng:NextNumber(0.6, 1.1))
		b.w = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-1, 1), rng:NextNumber(-1, 1)) * (o.spin * (0.4 + 0.6 * near))
		local gap = b.pos - middle
		local flat = Vector3.new(gap.X, 0, gap.Z)
		if flat.Magnitude > 1e-4 then
			b.w += UP:Cross(flat.Unit) * ((o.tip or 3) * rng:NextNumber(0.7, 1.2))
		end
		if gap.Magnitude > 1e-4 then
			b.gap = gap.Unit * (o.openDist or 0)
		end
		local y = ground:y(b.pos, 80)
		if y ~= b.pos.Y then
			b.floor = y
		end
		b.part.Parent = folder
	end

	local shake = o.shake or 0
	local open = o.open or 0
	local burstAt = shake + open
	local lie = burstAt + (o.lie or 2.2)
	local finish = lie + (o.sink or 0.6)
	local shakeDir = o.shakeDir or Vector3.xAxis
	local simulated = 0 -- seconds since the burst that have been stepped
	local burst = false
	local parts: { BasePart } = table.create(#bodies)
	local cframes: { CFrame } = table.create(#bodies)
	for i, b in bodies do
		parts[i] = b.part
	end

	return function(age: number): boolean
		if age >= finish then
			for _, b in bodies do
				b.part:Destroy()
			end
			return false
		end
		if age < burstAt then
			local shift = Vector3.zero
			if age < shake then
				shift = shakeDir * (SHAKE[math.clamp(math.floor(age / shake * 4) + 1, 1, 4)] * scale)
			end
			local opened = if age >= shake and open > 0 then (age - shake) / open else 0
			for i, b in bodies do
				cframes[i] = b.rest + shift + b.gap * opened
			end
			Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
			return true
		end
		if not burst then
			burst = true
			for _, b in bodies do
				b.pos += b.gap
			end
		end

		local gravity = Workspace.Gravity
		for _, b in bodies do
			if not b.asleep then
				local y = ground:y(b.pos, 80)
				if y ~= b.pos.Y then
					b.floor = y
				end
			end
		end
		local target = age - burstAt
		while simulated + STEP <= target do
			simulated += STEP
			for _, b in bodies do
				if not b.asleep then
					stepBody(b, STEP, gravity)
				end
			end
		end

		local e = 0
		if age > lie then
			local t = math.min(1, (age - lie) / (finish - lie))
			e = t * t * (3 - 2 * t)
		end
		local shrink = 1 - 0.35 * e
		for i, b in bodies do
			if e > 0 then
				b.part.Size = b.size * shrink
			end
			cframes[i] = CFrame.new(b.pos - UP * (b.depth * e)) * b.rot * CFrame.new(-b.com * shrink)
		end
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
		return true
	end
end

return RockBreak
