--!strict
--[[
	ScorpionRenderer.RockArt: the effects around a Giant Scorpion, in the
	game's VFX style (flat colours, nothing fades: things snap off or shrink
	to nothing, and everything keeps moving):

	  Warning circles  flat red discs on the ground that grow until the hit
	                   comes: under the stinger's point while it rears, and
	                   where a thrown boulder will land while it flies
	  Boulder flight   the thrown rock, tumbling along the server's arc
	  Shatter          the rock breaks along its painted cracks into the
	                   pieces it was cut into (RockBreak: they burst away from
	                   the hit, tumble, topple and roll, lie a moment and sink),
	                   a sand ring bursts out and dust puffs pop up (chunks
	                   that fly and shrink away until the pieces have loaded)
	  Sting impact     the same sand ring and dust where the stinger lands,
	                   and dust while it tugs it out
	  Digging          dust bursting up round its feet while it shakes its
	                   body in the sand, and the ground rumbles near it
	  Rising rocks     a new boulder in a den breaks out of the sand: a mound
	                   heaves up and cracks open, the boulder pushes up through
	                   it (overshooting a touch and settling) throwing rock
	                   chunks and dust, then the mound sinks away
	  Impacts          the same sand ring and dust for another monster's heavy
	                   landing (impact: Old Rattlebarrel's dive and tail slam)
	  Desert boulders  a Boulder in Workspace.DesertRocks shot apart
	                   (boulderBreak, for DesertRockRenderer): it shakes, its
	                   cracks open and it bursts the same way; growing back
	                   it pushes up out of the sand like a rising rock
	Rock chunks and the sand mound are the Blender pieces
	(tools/vfx/boulder.py, ReplicatedStorage.Art.boulder) once loaded.

	Big hits near this player's character shake the camera (Feel.CameraShake).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Boulder = require(ReplicatedStorage.Shared.Monsters.Boulder)
local Scorpion = require(ReplicatedStorage.Shared.Monsters.Scorpion)
local CameraShake = require(script.Parent.Parent.Feel.CameraShake)
local RockBreak = require(script.Parent.RockBreak)

local RockArt = {}

local WARN = Color3.fromRGB(255, 72, 48)
local SAND = Color3.fromRGB(238, 204, 150)
local SAND_EDGE = Color3.fromRGB(176, 124, 78)
local ROCK_TONES = { Color3.fromRGB(196, 138, 86), Color3.fromRGB(168, 110, 66), Color3.fromRGB(214, 164, 108) }

type Piece = {
	part: BasePart?,
	gui: BillboardGui?,
	update: (number) -> boolean, -- seconds since it began; false when it is done
	age: number,
}

type Flight = {
	id: number,
	rock: Model,
	marker: BasePart,
	origin: Vector3,
	velocity: Vector3,
	at: number,
	flight: number,
	landing: Vector3,
	splashRadius: number,
	spin: Vector3,
}

-- A copy of one of the Blender boulder pieces, `width` studs across at its
-- widest (nil until the art has loaded).
local function artPiece(name: string, width: number): MeshPart?
	local art = ReplicatedStorage:FindFirstChild("Art")
	local set = art and art:FindFirstChild("boulder")
	local template = set and set:FindFirstChild(name)
	if template == nil or not template:IsA("MeshPart") then
		return nil
	end
	local piece = template:Clone()
	local size = template.Size
	piece.Size = size * (width / math.max(size.X, size.Y, size.Z))
	piece.Color = Color3.new(1, 1, 1) -- its colours are the mesh's own (vertex colours)
	piece.Material = Enum.Material.SmoothPlastic
	piece.Anchored = true
	piece.CanCollide = false
	piece.CanQuery = false
	piece.CanTouch = false
	return piece
end

local folder: Instance = Workspace
local pieces: { Piece } = {}
local flights: { [number]: Flight } = {}
local roll = Random.new()

function RockArt.setFolder(parent: Instance)
	folder = parent
end

local function clock(): number
	return Workspace:GetServerTimeNow()
end

local function add(piece: Piece)
	table.insert(pieces, piece)
end

local function flatPart(color: Color3, transparency: number): BasePart
	local disc = Instance.new("Part")
	disc.Shape = Enum.PartType.Cylinder
	disc.Size = Vector3.new(0.12, 0.1, 0.1)
	disc.Color = color
	disc.Transparency = transparency
	disc.Material = Enum.Material.SmoothPlastic
	disc.Anchored = true
	disc.CanCollide = false
	disc.CanQuery = false
	disc.CanTouch = false
	disc.CastShadow = false
	disc.Parent = folder
	return disc
end

local function onGround(point: Vector3, lift: number): CFrame
	return CFrame.new(point + Vector3.new(0, lift, 0)) * CFrame.Angles(0, 0, math.pi / 2)
end

local function shake(point: Vector3, strength: number, reach: number)
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") then
		return
	end
	local distance = (root.Position - point).Magnitude
	if distance < reach then
		CameraShake.addTrauma(strength * (1 - distance / reach))
	end
end

-- A flat drawn puff that pops up, drifts and shrinks to nothing.
local function puff(point: Vector3, size: number, life: number, drift: Vector3)
	-- An attachment in Terrain (at the origin, so its position is the world's), as ShotArt does.
	local spot = Instance.new("Attachment")
	spot.Position = point
	spot.Parent = Workspace.Terrain
	local gui = Instance.new("BillboardGui")
	gui.AlwaysOnTop = false
	gui.LightInfluence = 0
	gui.Size = UDim2.fromScale(size, size)
	local circle = Instance.new("Frame")
	circle.AnchorPoint = Vector2.new(0.5, 0.5)
	circle.Position = UDim2.fromScale(0.5, 0.5)
	circle.Size = UDim2.fromScale(0.4, 0.4)
	circle.BackgroundColor3 = SAND
	circle.BorderSizePixel = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = circle
	local stroke = Instance.new("UIStroke")
	stroke.Color = SAND_EDGE
	stroke.Thickness = 2
	stroke.Parent = circle
	circle.Parent = gui
	gui.Parent = spot
	add({
		gui = gui,
		age = 0,
		update = function(age)
			if age >= life then
				spot:Destroy()
				return false
			end
			local p = age / life
			local scale = if p < 0.25 then 0.4 + 2.4 * p else 1 - (p - 0.25) / 0.75
			circle.Size = UDim2.fromScale(scale, scale)
			spot.Position = point + drift * age
			return true
		end,
	})
end

-- A ring of sand bursting out flat along the ground, then gone.
local function sandRing(point: Vector3, radius: number)
	local ring = flatPart(SAND, 0.15)
	local inner = flatPart(SAND_EDGE, 0)
	local life = 0.22
	add({
		part = ring,
		age = 0,
		update = function(age)
			if age >= life then
				ring:Destroy()
				inner:Destroy()
				return false
			end
			local p = 1 - (1 - age / life) ^ 2
			local d = radius * 2 * (0.3 + 0.7 * p)
			ring.Size = Vector3.new(0.14, d, d)
			ring.CFrame = onGround(point, 0.12)
			local di = d * (0.55 + 0.4 * p)
			inner.Size = Vector3.new(0.16, di, di)
			inner.CFrame = onGround(point, 0.13)
			inner.Color = SAND_EDGE
			return true
		end,
	})
end

local function dustBurst(point: Vector3, count: number, spread: number)
	for _ = 1, count do
		local angle = roll:NextNumber(0, 2 * math.pi)
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
		puff(
			point + out * roll:NextNumber(0.3, spread) + Vector3.new(0, roll:NextNumber(0.4, 1.4), 0),
			roll:NextNumber(2, 3.6),
			roll:NextNumber(0.35, 0.6),
			out * roll:NextNumber(2, 6) + Vector3.new(0, roll:NextNumber(1, 3), 0)
		)
	end
end

local function chunks(point: Vector3, count: number, power: number?)
	local push = power or 1
	for i = 1, count do
		local size = roll:NextNumber(0.5, 1.1)
		local chunk: BasePart = artPiece(`Rock{i % 3 + 1}`, size) :: any
		if chunk == nil then
			local block = Instance.new("Part")
			block.Size = Vector3.new(size, size * roll:NextNumber(0.6, 1), size * roll:NextNumber(0.7, 1.2))
			block.Color = ROCK_TONES[i % #ROCK_TONES + 1]
			block.Material = Enum.Material.SmoothPlastic
			block.Anchored = true
			block.CanCollide = false
			block.CanQuery = false
			block.CanTouch = false
			chunk = block
		end
		chunk.Parent = folder
		local angle = roll:NextNumber(0, 2 * math.pi)
		local velocity = Vector3.new(math.cos(angle) * roll:NextNumber(8, 16), roll:NextNumber(10, 20), math.sin(angle) * roll:NextNumber(8, 16)) * push
		local spin = Vector3.new(roll:NextNumber(-12, 12), roll:NextNumber(-12, 12), roll:NextNumber(-12, 12))
		local start = point + Vector3.new(0, 0.8, 0)
		local base = chunk.Size
		local life = roll:NextNumber(0.4, 0.6)
		add({
			part = chunk,
			age = 0,
			update = function(age)
				if age >= life then
					chunk:Destroy()
					return false
				end
				local position = start + velocity * age + Vector3.new(0, -0.5 * 60 * age * age, 0)
				chunk.CFrame = CFrame.new(position) * CFrame.Angles(spin.X * age, spin.Y * age, spin.Z * age)
				chunk.Size = base * (1 - age / life)
				return true
			end,
		})
	end
end

-- A growing red disc: full size at `finish` (server time), then removed by
-- whoever made it.
local function marker(point: Vector3): BasePart
	local disc = flatPart(WARN, 0.45)
	disc.CFrame = onGround(point, 0.15)
	return disc
end

local function sizeMarker(disc: BasePart, point: Vector3, radius: number, p: number)
	local d = radius * 2 * math.clamp(p, 0.08, 1)
	disc.Size = Vector3.new(0.12, d, d)
	disc.CFrame = onGround(point, 0.15)
end

-- Thrown boulders -----------------------------------------------------------

function RockArt.thrown(event: any)
	local rock = Boulder.build(event.seed, false, event.radius, Boulder.THROW_LOOK)
	rock.Parent = folder
	local landing = event.landing :: Vector3
	flights[event.id] = {
		id = event.id,
		rock = rock,
		marker = marker(landing),
		origin = event.origin,
		velocity = event.velocity,
		at = event.at,
		flight = event.flight,
		landing = landing,
		splashRadius = event.splashRadius or 7,
		spin = Vector3.new(roll:NextNumber(4, 8), roll:NextNumber(-3, 3), roll:NextNumber(-2, 2)),
	}
end

-- The thrown rock breaks where it lands, along its cracks: turned as it was
-- tumbling, lifted to sit on the ground (or where it met a player, in the
-- air), hit from the side it came in on. The numbers are the approved
-- preview's (breakables.py clip B, at the Mother's size).
local function breakThrown(flight: Flight, event: any): boolean
	local origin, scale = Boulder.origin(flight.rock)
	if origin == nil or scale == nil then
		return false
	end
	local point = event.position :: Vector3
	local incoming = flight.velocity - Vector3.new(0, Scorpion.GRAVITY * flight.flight, 0)
	local flat = Vector3.new(incoming.X, 0, incoming.Z)
	local along = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.xAxis
	local step = RockBreak.burst("ThrowRock", CFrame.new(point) * origin.Rotation, scale, {
		centre = point - along * 1.0 + Vector3.new(0, 0.8, 0),
		velocity = flat * 0.35,
		push = 14,
		up = 26,
		spin = 10,
		tip = 3,
		reach = 5.5,
		open = 1 / 30,
		openDist = 0.1,
		lie = 2.2,
		sink = 0.6,
		rest = if event.direct then nil else point.Y,
	}, folder)
	if step == nil then
		return false
	end
	add({ age = 0, update = step })
	return true
end

function RockArt.landed(event: any)
	local flight = flights[event.id]
	local broke = false
	if flight then
		broke = breakThrown(flight, event)
		flight.rock:Destroy()
		flight.marker:Destroy()
		flights[event.id] = nil
	end
	local point = event.position :: Vector3
	if not broke then
		chunks(point, 9)
	end
	sandRing(point, event.splashRadius or 7)
	dustBurst(point, 7, 3)
	shake(point, if event.direct then 0.55 else 0.4, 30)
end

-- Another monster's heavy landing (Old Rattlebarrel's dive and tail slam,
-- SnakeBossRenderer.Look): the same sand ring, `dust` puffs within
-- `radius`, and the camera shaken `strength` for a player within `reach`.
function RockArt.impact(point: Vector3, radius: number, dust: number, strength: number, reach: number)
	sandRing(point, radius)
	dustBurst(point, dust, math.max(radius * 0.4, 1.5))
	shake(point, strength, reach)
end

-- Per scorpion, per frame ---------------------------------------------------

type Watch = { stingMarker: BasePart?, stungAt: number?, nextDust: number }
local watches: { [Model]: Watch } = {}

function RockArt.forget(model: Model)
	local watch = watches[model]
	if watch and watch.stingMarker then
		watch.stingMarker:Destroy()
	end
	watches[model] = nil
end

-- What the scorpion's state calls for this frame: the sting's warning and
-- impact, dust while it digs or tugs its stinger out.
function RockArt.scorpion(model: Model, base: CFrame, state: string, t: number, stateAt: number, kind: Scorpion.Kind)
	local watch = watches[model]
	if watch == nil then
		watch = { stingMarker = nil, stungAt = nil, nextDust = 0 }
		watches[model] = watch
	end
	local now = clock()

	local sting = kind.sting
	if state == "sting" and t < sting.hit then
		local point = base:PointToWorldSpace(sting.point)
		point = Vector3.new(point.X, base.Y, point.Z)
		if watch.stingMarker == nil then
			watch.stingMarker = marker(point)
		end
		sizeMarker(watch.stingMarker :: BasePart, point, sting.radius, t / sting.hit)
	elseif watch.stingMarker then
		watch.stingMarker:Destroy()
		watch.stingMarker = nil
	end

	if state == "sting" and t >= sting.hit and watch.stungAt ~= stateAt then
		watch.stungAt = stateAt
		local point = base:PointToWorldSpace(sting.point)
		point = Vector3.new(point.X, base.Y, point.Z)
		sandRing(point, sting.radius)
		dustBurst(point, if kind.scale < 1 then 3 else 6, 2 * kind.scale)
		shake(point, 0.35 * math.min(kind.scale, 1), 22 * kind.scale)
	end

	local dig = kind.dig
	local shaking = state == "dig" and t >= dig.shakeFrom and t < dig.shakeTo
	if shaking and now >= watch.nextDust then
		-- Sand bursting up all round it as it shakes, and the ground rumbling.
		watch.nextDust = now + 0.07
		local angle = roll:NextNumber(0, 2 * math.pi)
		local out = Vector3.new(math.cos(angle) * 6.5, 0, math.sin(angle) * 7.5 - 1) * kind.scale
		local point = base:PointToWorldSpace(out)
		dustBurst(Vector3.new(point.X, base.Y, point.Z), 2, 1.8 * kind.scale)
		shake(base.Position, 0.06, 30 * kind.scale)
	end
	local dusty = state == "sting" and t >= sting.hit and t < sting.pullOut + 0.1
	if dusty and now >= watch.nextDust then
		watch.nextDust = now + 0.12
		local point = base:PointToWorldSpace(sting.point)
		dustBurst(Vector3.new(point.X, base.Y, point.Z), 1, 1.5 * kind.scale)
	end
end

-- Den boulders ---------------------------------------------------------------

-- A boulder just grown in a den: pushed up from under the sand.
-- `size`: the rock's radius (default the Mother's boulder); `height`: its
-- pivot above the ground (default a den boulder's, 0.75 x radius; a desert
-- Boulder's pivot is its foot, 0).
function RockArt.rising(rock: Model, size: number?, height: number?)
	local riseAt = rock:GetAttribute("RiseAt") :: number?
	if riseAt == nil or clock() - riseAt > 0.6 then
		return
	end
	local final = rock:GetPivot()
	local radius = size or Scorpion.kind("Mother").boulderRadius
	local depth = radius * 2.2
	local life = 0.55
	local ground = final.Position - Vector3.new(0, height or radius * 0.75, 0)
	rock:PivotTo(final - Vector3.new(0, depth, 0))
	-- The sand heaves up first, then cracks open as the rock comes through.
	local mound = artPiece("SandMound", radius * 3.2)
	if mound then
		mound.Parent = folder
	end
	local moundSize = if mound then mound.Size else Vector3.zero
	local burst = false
	add({
		part = mound,
		age = 0,
		update = function(age)
			if rock.Parent == nil and mound == nil then
				return false
			end
			if age >= 0.08 and not burst then
				burst = true
				sandRing(ground, radius * 1.9)
				dustBurst(ground, 7, radius * 1.2)
				chunks(ground, 5, 0.7)
				shake(ground, 0.18, 30)
			end
			-- The rock: up fast, a little past, and settles.
			local p = math.min(1, age / life)
			local rise = 1 - (1 - p) ^ 3
			local over = math.sin(math.pi * math.clamp((p - 0.55) / 0.45, 0, 1)) * 0.12
			if rock.Parent then
				rock:PivotTo(final - Vector3.new(0, depth * (1 - rise) - radius * over, 0))
			end
			-- The mound: heaves up, holds round the rock, sinks away.
			if mound then
				local grow = math.clamp(age / 0.12, 0, 1)
				local sink = math.clamp((age - 0.9) / 0.5, 0, 1)
				local scale = (0.35 + 0.65 * grow) * (1 - 0.3 * sink)
				mound.Size = Vector3.new(moundSize.X * scale, moundSize.Y * scale * (1 - sink), moundSize.Z * scale)
				mound.CFrame = CFrame.new(ground + Vector3.new(0, mound.Size.Y * 0.5 - 0.05, 0))
				if sink >= 1 then
					mound:Destroy()
					mound = nil
				end
			end
			return mound ~= nil or p < 1
		end,
	})
end

-- A desert Boulder (Workspace.DesertRocks, tools/terrain/place_rocks.luau)
-- shot apart at `from` (Server DesertBoulders hides the whole rock): its
-- pieces shake, the cracks open and they burst, as in the approved preview
-- (breakables.py clip A), sized by the rock's own scale. False if the
-- pieces haven't loaded.
function RockArt.boulderBreak(model: Model, from: Vector3): boolean
	local origin = model:GetPivot()
	local scale = model:GetScale()
	local middle = origin.Position + Vector3.new(0, 1.5 * scale, 0)
	local side = Vector3.new(middle.X - from.X, 0, middle.Z - from.Z)
	local step = RockBreak.burst("Boulder", origin, scale, {
		centre = from,
		push = 18,
		up = 30,
		spin = 9,
		tip = 3,
		reach = 6.5 * scale,
		shake = 0.13,
		shakeDir = if side.Magnitude > 1e-3 then side.Unit else Vector3.xAxis,
		open = 0.1,
		openDist = 0.14 * scale,
		lie = 2.5,
		sink = 0.6,
	}, folder)
	if step == nil then
		return false
	end
	add({ age = 0, update = step })
	local ground = origin.Position
	task.delay(0.23, function()
		sandRing(ground, 5.5 * scale)
		dustBurst(ground, 9, 3 * scale)
		shake(ground, 0.35, 40)
	end)
	return true
end

function RockArt.update(dt: number)
	local now = clock()
	for id, flight in flights do
		local t = math.max(0, now - flight.at)
		if t > flight.flight + 1.5 then
			flight.rock:Destroy()
			flight.marker:Destroy()
			flights[id] = nil
			continue
		end
		local position = Scorpion.flightAt(flight.origin, flight.velocity, t)
		flight.rock:PivotTo(CFrame.new(position) * CFrame.Angles(flight.spin.X * t, flight.spin.Y * t, flight.spin.Z * t))
		sizeMarker(flight.marker, flight.landing, flight.splashRadius, t / flight.flight)
	end

	for i = #pieces, 1, -1 do
		local piece = pieces[i]
		piece.age += dt
		if not piece.update(piece.age) then
			table.remove(pieces, i)
		end
	end
end

return RockArt
