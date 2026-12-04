--[[
	Puts the hand-painted desert plants into the place (Studio, Edit mode).

	Run the whole file in Studio's command bar or through MCP execute_luau
	(Edit). It is safe to run again: it rebuilds Workspace.DesertPlants from
	the same seed every time, so the same plants land in the same spots.
	Change the numbers below and re-run rather than dragging plants by hand
	(hand moves are lost on the next run). Run tools/terrain/place_rocks.luau
	first: plants gather round the rocks it placed.

	1. The kit: art/plants/Plants.glb (built by tools/terrain/plants.py) is
	   the Model asset PLANTS_ASSET. Loaded once into ServerStorage.PlantKit,
	   one MeshPart per plant, each with attribute Offset = its box centre
	   from the plant's origin on the ground (the glb's origin; the plants
	   sink 0.35 below it).
	2. The plants are bare MeshParts (no Model each: fewer instances) in
	   Workspace.DesertPlants, tagged DesertPlant, attribute Kind. They are
	   scattered from SEED in four passes:
	     cactus stands  a saguaro, young saguaros, barrels and grass round it
	     brush patches  dry brush and grass (the design's rattlesnakes hide
	                    in brush)
	     rock gardens   a few plants at the foot of every placed rock
	     fill           single grass tufts and sage bushes in between
	   Full density within NEAR studs of the spawn, thinner out to the edge.
	3. Every plant is checked before it goes in: inside the baseplate, clear
	   of the areas the game uses (KEEP_CLEAR, the same list as
	   place_rocks.luau), apart from other plants, standing on the baseplate,
	   and not touching anything (a box probe against the real geometry of
	   the rocks and buildings). Rock-garden plants must also be within
	   NEARBY studs of their rock. The report counts what went in and why
	   spots were skipped.

	Collision: cacti are solid cover (CanCollide and CanQuery: they stop
	players and bullets); saguaros use precise convex decomposition so the
	gaps between the arms stay open, the others a hull. Sage, brush and
	grass are walked and shot through (no collide, query or touch; box
	fidelity, the cheapest). Grass casts no shadow. RenderFidelity stays
	Automatic so far plants drop detail (frame rate first).
]]

local CollectionService = game:GetService("CollectionService")
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local InsertService = game:GetService("InsertService")
local ServerStorage = game:GetService("ServerStorage")

local PLANTS_ASSET = 100196384008230 -- "Desert Plants" (Plants.glb, 2026-12-03)
local TAG = "DesertPlant"
local SEED = 20261203
local EDGE = 970 -- plants stay within |x|, |z| <= EDGE (the baseplate is 2048 across)
local NEAR = 650 -- full density within this radius of the spawn
local FAR_DENSITY = 0.4 -- share of spots kept past NEAR
local GAP = 0.4 -- studs between two plants' footprints
local NEARBY = 3 -- a rock-garden plant is at most this far from its rock
local MARGIN = { solid = 16, soft = 8 } -- studs from a KEEP_CLEAR area

local STANDS = 18 -- cactus stands
local PATCHES = 11 -- brush patches
local FILL = { GrassTuft = 26, SageBush = 12 }

local KINDS = {
	Saguaro = { solid = true, fidelity = Enum.CollisionFidelity.PreciseConvexDecomposition, shadow = true, scale = { 0.8, 1.25 } },
	SaguaroYoung = { solid = true, fidelity = Enum.CollisionFidelity.Hull, shadow = true, scale = { 0.75, 1.2 } },
	BarrelCactus = { solid = true, fidelity = Enum.CollisionFidelity.Hull, shadow = true, scale = { 0.8, 1.35 } },
	SageBush = { solid = false, fidelity = Enum.CollisionFidelity.Box, shadow = true, scale = { 0.8, 1.3 } },
	DryBrush = { solid = false, fidelity = Enum.CollisionFidelity.Box, shadow = true, scale = { 0.85, 1.25 } },
	GrassTuft = { solid = false, fidelity = Enum.CollisionFidelity.Box, shadow = false, scale = { 0.7, 1.3 } },
}
local TRIANGLES = { Saguaro = 3648, SaguaroYoung = 648, BarrelCactus = 1692, SageBush = 1847, DryBrush = 3350, GrassTuft = 504 }

-- What grows at the foot of each kind of placed rock: { kind, min, max }.
local GARDENS = {
	Boulder = { { "GrassTuft", 1, 2 }, { "SageBush", 0, 1 }, { "BarrelCactus", 0, 1 } },
	Spire = { { "GrassTuft", 1, 2 }, { "SageBush", 0, 1 }, { "DryBrush", 0, 1 } },
	BoulderPile = { { "GrassTuft", 2, 3 }, { "SageBush", 1, 2 }, { "DryBrush", 1, 1 }, { "BarrelCactus", 0, 1 }, { "SaguaroYoung", 0, 1 } },
	RockArch = { { "GrassTuft", 2, 2 }, { "SageBush", 1, 1 }, { "DryBrush", 0, 1 } },
	BigMesa = {
		{ "GrassTuft", 3, 4 },
		{ "SageBush", 2, 3 },
		{ "DryBrush", 2, 2 },
		{ "BarrelCactus", 1, 2 },
		{ "SaguaroYoung", 1, 2 },
		{ "Saguaro", 0, 1 },
	},
}

-- Areas the game already uses (world x/z), as in place_rocks.luau.
-- Rectangles: x0, x1, z0, z1. Circles: x, z, radius.
local KEEP_CLEAR = {
	rects = {
		{ "Dustwater town", -175, 335, -70, 175 },
		{ "railway, depot, halt", 85, 1024, -190, -100 },
		{ "look-test street", -90, 85, -300, -45 },
		{ "monster preview floor", 495, 705, 495, 705 },
	},
	circles = {
		{ "snake boss arena", 0, -380, 50 },
		{ "Judge water hole", 220, -380, 62 },
		{ "tarantula nest + leash", 150, -120, 52 },
		{ "scorpion den", -70, -30, 34 },
		{ "coyote den", -60, 55, 30 },
		{ "wolf den", 60, 55, 32 },
		{ "snake pit", 70, -30, 30 },
		{ "gunslinger yard", 0, -80, 25 },
		{ "test racks", 0, 20, 40 },
	},
}

local function buildKit(): Folder
	local loaded = InsertService:LoadAsset(PLANTS_ASSET)
	local kit = Instance.new("Folder")
	kit.Name = "PlantKit"
	for kind in KINDS do
		local part = loaded:FindFirstChild(kind, true)
		assert(part and part:IsA("MeshPart"), "asset has no MeshPart " .. kind)
		part:SetAttribute("Offset", part.Position) -- loaded where the glb put it: origin = the plant's foot
		part.Parent = kit
	end
	loaded:Destroy()
	kit.Parent = ServerStorage
	return kit
end

local function clearOf(x: number, z: number, r: number, margin: number): boolean
	for _, rect in KEEP_CLEAR.rects do
		local _, x0, x1, z0, z1 = table.unpack(rect)
		local dx = math.max(x0 - x, 0, x - x1)
		local dz = math.max(z0 - z, 0, z - z1)
		if math.sqrt(dx * dx + dz * dz) - r < margin then
			return false
		end
	end
	for _, circle in KEEP_CLEAR.circles do
		local _, cx, cz, radius = table.unpack(circle)
		if math.sqrt((x - cx) ^ 2 + (z - cz) ^ 2) - radius - r < margin then
			return false
		end
	end
	return true
end

local kit = ServerStorage:FindFirstChild("PlantKit") or buildKit()
local baseplate = workspace:FindFirstChild("Baseplate")
assert(baseplate, "no Workspace.Baseplate to stand the plants on")
local rocks = workspace:FindFirstChild("DesertRocks")

local old = workspace:FindFirstChild("DesertPlants")
if old then
	old:Destroy()
end
local folder = Instance.new("Folder")
folder.Name = "DesertPlants"
folder.Parent = workspace

local probe = Instance.new("Part")
probe.Name = "PlantProbe"
probe.Anchored = true
probe.CanCollide = false
probe.CanTouch = false
probe.Transparency = 1
probe.Parent = workspace

local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude
groundParams.FilterDescendantsInstances = { folder, kit, probe }

local overlap = OverlapParams.new()
overlap.FilterType = Enum.RaycastFilterType.Exclude
overlap.FilterDescendantsInstances = { folder, probe, baseplate }

local nearParams = OverlapParams.new()
nearParams.FilterType = Enum.RaycastFilterType.Include

local rng = Random.new(SEED)
local placed: { { x: number, z: number, r: number } } = {}
local counts: { [string]: number } = {}
local skipped: { [string]: number } = {}
local made = 0

local function skip(reason: string): boolean
	skipped[reason] = (skipped[reason] or 0) + 1
	return false
end

-- One plant at (x, z) if the spot passes every check. `by`: the rock it
-- must stand beside (rock gardens).
local function tryPlace(kind: string, x: number, z: number, by: Instance?): boolean
	local def = KINDS[kind]
	if math.abs(x) > EDGE or math.abs(z) > EDGE then
		return skip("off the baseplate")
	end
	local template = kit:FindFirstChild(kind) :: MeshPart
	local s = rng:NextNumber(def.scale[1], def.scale[2])
	local yaw = rng:NextNumber(0, 2 * math.pi)
	local size = template.Size * s
	local r = math.sqrt(size.X * size.X + size.Z * size.Z) / 2 * 0.8 -- plants don't fill their box
	if not clearOf(x, z, r, if def.solid then MARGIN.solid else MARGIN.soft) then
		return skip("too near a game area")
	end
	for _, p in placed do
		if (p.x - x) ^ 2 + (p.z - z) ^ 2 < (p.r + r + GAP) ^ 2 then
			return skip("too near another plant")
		end
	end
	local hit = workspace:Raycast(Vector3.new(x, 300, z), Vector3.new(0, -600, 0), groundParams)
	if hit == nil or hit.Instance ~= baseplate then
		return skip("not on open ground")
	end
	local foot = CFrame.new(x, hit.Position.Y, z) * CFrame.Angles(0, yaw, 0)
	local offset = (template:GetAttribute("Offset") :: Vector3) * s
	-- The plant's box, narrowed and lifted off the ground, against everything.
	local h = math.max(size.Y - 0.8, 0.4)
	probe.Size = Vector3.new(size.X * 0.7, h, size.Z * 0.7)
	probe.CFrame = foot * CFrame.new(offset.X, 0.5 + h / 2, offset.Z)
	if #workspace:GetPartsInPart(probe, overlap) > 0 then
		return skip("touches a rock or building")
	end
	if by then
		probe.Size += Vector3.new(2 * NEARBY, 0, 2 * NEARBY)
		nearParams.FilterDescendantsInstances = { by }
		if #workspace:GetPartsInPart(probe, nearParams) == 0 then
			return skip("too far from its rock")
		end
	end

	local plant = template:Clone()
	plant.Name = kind
	plant.Size = size
	plant.CFrame = foot * CFrame.new(offset)
	plant.Anchored = true
	plant.CanCollide = def.solid
	plant.CanQuery = def.solid
	plant.CanTouch = false
	plant.CastShadow = def.shadow
	plant.Color = Color3.new(1, 1, 1) -- the colour map draws it
	plant.Material = Enum.Material.SmoothPlastic
	plant:SetAttribute("Offset", nil)
	plant:SetAttribute("Kind", kind)
	CollectionService:AddTag(plant, TAG)
	plant.Parent = folder
	plant.CollisionFidelity = def.fidelity -- in the DataModel, or it is silently dropped
	table.insert(placed, { x = x, z = z, r = r })
	counts[kind] = (counts[kind] or 0) + 1
	made += 1
	if made % 40 == 0 then
		task.wait()
	end
	return true
end

-- `n` plants of `kind` between rMin and rMax studs from (cx, cz).
local function ring(kind: string, cx: number, cz: number, rMin: number, rMax: number, n: number, by: Instance?, tries: number?)
	local got = 0
	for _ = 1, n * (tries or 8) do
		if got >= n then
			break
		end
		local a = rng:NextNumber(0, 2 * math.pi)
		local d = rMin + (rMax - rMin) * math.sqrt(rng:NextNumber())
		if tryPlace(kind, cx + math.cos(a) * d, cz + math.sin(a) * d, by) then
			got += 1
		end
	end
end

-- A random spot on the map: everywhere inside NEAR, fewer past it.
local function openSpot(): (number, number)
	while true do
		local x, z = rng:NextNumber(-EDGE, EDGE), rng:NextNumber(-EDGE, EDGE)
		if x * x + z * z < NEAR * NEAR or rng:NextNumber() < FAR_DENSITY then
			return x, z
		end
	end
end

-- 1. Cactus stands.
local stands = 0
for _ = 1, 600 do
	if stands >= STANDS then
		break
	end
	local x, z = openSpot()
	if tryPlace("Saguaro", x, z) then
		stands += 1
		if rng:NextNumber() < 0.3 then
			ring("Saguaro", x, z, 7, 13, 1)
		end
		ring("SaguaroYoung", x, z, 4, 11, rng:NextInteger(0, 2))
		ring("BarrelCactus", x, z, 3, 9, rng:NextInteger(1, 2))
		ring("GrassTuft", x, z, 2, 9, rng:NextInteger(1, 3))
		if rng:NextNumber() < 0.4 then
			ring("SageBush", x, z, 4, 10, 1)
		end
	end
end

-- 2. Brush patches.
local patches = 0
for _ = 1, 400 do
	if patches >= PATCHES then
		break
	end
	local x, z = openSpot()
	if tryPlace("DryBrush", x, z) then
		patches += 1
		ring("DryBrush", x, z, 4, 9, rng:NextInteger(1, 2))
		ring("GrassTuft", x, z, 2, 10, rng:NextInteger(1, 3))
		if rng:NextNumber() < 0.5 then
			ring("SageBush", x, z, 4, 10, 1)
		end
		if rng:NextNumber() < 0.25 then
			ring("BarrelCactus", x, z, 3, 9, 1)
		end
	end
end

-- 3. Rock gardens: round the foot of every rock place_rocks.luau put in.
local gardens = 0
if rocks then
	for _, rock in rocks:GetChildren() do
		local list = GARDENS[rock:GetAttribute("Kind")]
		if list and rock:IsA("Model") then
			local centre, box = rock:GetBoundingBox()
			local reach = math.max(box.X, box.Z) / 2
			local tries = if rock:GetAttribute("Kind") == "BigMesa" then 24 else 12
			for _, entry in list do
				local kind, low, high = entry[1], entry[2], entry[3]
				ring(kind, centre.X, centre.Z, reach * 0.4, reach * 1.1, rng:NextInteger(low, high), rock, tries)
			end
			gardens += 1
		end
	end
end

-- 4. Fill.
for kind, n in FILL do
	local got = 0
	for _ = 1, n * 10 do
		if got >= n then
			break
		end
		local x, z = openSpot()
		if tryPlace(kind, x, z) then
			got += 1
		end
	end
end

probe:Destroy()

local lines, triangles = {}, 0
for kind, n in counts do
	triangles += n * TRIANGLES[kind]
	table.insert(lines, string.format("%s %d", kind, n))
end
table.sort(lines)
local why = {}
for reason, n in skipped do
	table.insert(why, string.format("%s %d", reason, n))
end
table.sort(why)

ChangeHistoryService:SetWaypoint("Place desert plants")
return string.format(
	"%d plants in Workspace.DesertPlants (%d cactus stands, %d brush patches, %d rock gardens)\n%s\n%d triangles in all (each plant drops detail with distance)\n\nspots skipped: %s",
	made,
	stands,
	patches,
	gardens,
	table.concat(lines, ", "),
	triangles,
	table.concat(why, ", ")
)
