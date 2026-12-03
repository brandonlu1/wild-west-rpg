--[[
	Puts the hand-painted desert rocks into the place (Studio, Edit mode).

	Run the whole file in Studio's command bar or through MCP execute_luau
	(Edit). It is safe to run again: it rebuilds Workspace.DesertRocks from
	PLACE every time, so edit the list below and re-run rather than dragging
	rocks by hand (hand moves are lost on the next run; copy a rock out of
	ServerStorage.RockKit for one-offs instead).

	1. The kit: art/rocks/Rocks.glb (built by tools/terrain/rocks.py) is the
	   Model asset ROCKS_ASSET. Loaded once into ServerStorage.RockKit as one
	   Model per rock (Boulder, Spire, BoulderPile, RockArch, BigMesa = four
	   tiles). Every kit model's pivot is the rock's own origin on the ground
	   (the glb's origin; the rocks sink 0.35 below it), so placing a rock is
	   ScaleTo + PivotTo a ground point.
	2. The rocks: PLACE lists kind, ground point (world x, z), yaw in degrees
	   and scale. The ground height comes from a ray straight down.
	3. Checks, returned as a report: each rock's footprint against the areas
	   the game uses (town, railway, the look-test street, the monster
	   preview floor, every arena, den and nest, see KEEP_CLEAR) and
	   GetPartsInPart against everything already in the Workspace.

	Collision: the arch, the pile and the mesa tiles use precise convex
	decomposition (the arch's gap stays open, the pile and mesa can be
	climbed); the boulder a hull; the spire the default.
]]

local CollectionService = game:GetService("CollectionService")
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local InsertService = game:GetService("InsertService")
local ServerStorage = game:GetService("ServerStorage")

local ROCKS_ASSET = 85216237533917 -- "Desert Rocks" (Rocks.glb, 2026-12-03)
local TAG = "DesertRock"
local MARGIN = 20 -- studs every rock keeps from a KEEP_CLEAR area

local KINDS = {
	Boulder = { pieces = { "Boulder" }, fidelity = Enum.CollisionFidelity.Hull },
	Spire = { pieces = { "Spire" }, fidelity = Enum.CollisionFidelity.Default },
	BoulderPile = { pieces = { "BoulderPile" }, fidelity = Enum.CollisionFidelity.PreciseConvexDecomposition },
	RockArch = { pieces = { "RockArch" }, fidelity = Enum.CollisionFidelity.PreciseConvexDecomposition },
	BigMesa = {
		pieces = { "BigMesa_1", "BigMesa_2", "BigMesa_3", "BigMesa_4" },
		fidelity = Enum.CollisionFidelity.PreciseConvexDecomposition,
	},
}

-- World positions (the spawn is at the origin facing -Z, so these are also
-- the spawn-frame offsets the game code uses). { kind, name, x, z, yaw, scale }
local PLACE = {
	-- landmarks around the edge of the play area
	{ "BigMesa", "MesaNorth", 40, 430, 20, 1.7 }, -- behind the town, over its roofs from Main Street
	{ "BigMesa", "MesaWest", -470, -40, 100, 1.5 },
	{ "BigMesa", "MesaRailway", 580, -400, -35, 2.0 }, -- south of the railway, seen from the train
	{ "BigMesa", "MesaSouth", -260, -620, 160, 1.6 }, -- behind the snake arena, seen from the spawn
	-- arches: walk-through gaps on the way out of town
	{ "RockArch", "ArchWest", -280, 30, 90, 1.0 }, -- west of the barn, gap runs east-west
	{ "RockArch", "ArchWaterHole", 150, -265, -31, 1.0 }, -- gap lines up with the Judge's water hole
	-- piles
	{ "BoulderPile", "PileWest", -245, 95, 30, 1.0 },
	{ "BoulderPile", "PileNorthEast", 400, 250, 140, 1.0 },
	{ "BoulderPile", "PileSouthWest", -230, -250, 250, 1.1 },
	{ "BoulderPile", "PileRailway", 440, -270, 70, 1.2 },
	-- spires beside the arches and piles
	{ "Spire", "Spire1", -300, 55, 20, 1.3 },
	{ "Spire", "Spire2", -215, 120, 200, 1.0 },
	{ "Spire", "Spire3", 130, -292, 60, 1.4 },
	{ "Spire", "Spire4", 375, 280, 310, 1.2 },
	{ "Spire", "Spire5", -195, -275, 100, 1.5 },
	{ "Spire", "Spire6", 0, 250, 0, 1.6 },
	-- boulders scattered between them
	{ "Boulder", "Boulder1", -255, 5, 0, 1.2 },
	{ "Boulder", "Boulder2", -300, -10, 130, 0.9 },
	{ "Boulder", "Boulder3", -205, 60, 250, 1.4 },
	{ "Boulder", "Boulder4", 170, -240, 300, 1.0 },
	{ "Boulder", "Boulder5", 175, -295, 45, 1.3 },
	{ "Boulder", "Boulder6", 60, 215, 80, 1.1 },
	{ "Boulder", "Boulder7", -90, 230, 160, 1.4 },
	{ "Boulder", "Boulder8", 130, 300, 220, 0.9 },
	{ "Boulder", "Boulder9", 420, 210, 20, 1.0 },
	{ "Boulder", "Boulder10", -215, -215, 70, 1.2 },
	{ "Boulder", "Boulder11", -160, -330, 190, 1.0 },
	{ "Boulder", "Boulder12", 390, -230, 280, 1.1 },
	{ "Boulder", "Boulder13", -40, -470, 30, 1.3 },
	{ "Boulder", "Boulder14", 250, -500, 120, 1.2 },
}

-- Areas the game already uses (world x/z). Rectangles: x0, x1, z0, z1.
-- Circles: x, z, radius (the code's own radius; MARGIN is added on top).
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

local function buildKit(): Model
	local loaded = InsertService:LoadAsset(ROCKS_ASSET)
	local kit = Instance.new("Model")
	kit.Name = "RockKit"
	kit.Parent = ServerStorage -- CollisionFidelity only takes on parts inside the DataModel
	for kind, def in KINDS do
		local rock = Instance.new("Model")
		rock.Name = kind
		for _, pieceName in def.pieces do
			local part = loaded:FindFirstChild(pieceName, true)
			assert(part and part:IsA("MeshPart"), "asset has no MeshPart " .. pieceName)
			part.Anchored = true
			part.CanCollide = true
			part.CastShadow = true
			part.Material = Enum.Material.Rock -- footsteps; the SurfaceAppearance draws it
			part.RenderFidelity = Enum.RenderFidelity.Precise -- a few hundred triangles: no LOD pop
			part.Parent = rock
		end
		rock.WorldPivot = CFrame.identity -- the glb origin = the rock's origin on the ground
		rock.Parent = kit
		for _, part in rock:GetChildren() do
			part.CollisionFidelity = def.fidelity
		end
	end
	loaded:Destroy()
	return kit
end

local function footprint(model: Model): number
	local _, size = model:GetBoundingBox()
	return math.sqrt(size.X * size.X + size.Z * size.Z) / 2
end

local function clearOf(name: string, x: number, z: number, r: number, problems: { string })
	for _, rect in KEEP_CLEAR.rects do
		local label, x0, x1, z0, z1 = table.unpack(rect)
		local dx = math.max(x0 - x, 0, x - x1)
		local dz = math.max(z0 - z, 0, z - z1)
		local gap = math.sqrt(dx * dx + dz * dz) - r
		if gap < MARGIN then
			table.insert(problems, string.format("%s: %.0f studs from %s", name, gap, label))
		end
	end
	for _, circle in KEEP_CLEAR.circles do
		local label, cx, cz, radius = table.unpack(circle)
		local gap = math.sqrt((x - cx) ^ 2 + (z - cz) ^ 2) - radius - r
		if gap < MARGIN then
			table.insert(problems, string.format("%s: %.0f studs from %s", name, gap, label))
		end
	end
end

local kit = ServerStorage:FindFirstChild("RockKit") or buildKit()

local old = workspace:FindFirstChild("DesertRocks")
if old then
	old:Destroy()
end
local folder = Instance.new("Folder")
folder.Name = "DesertRocks"

local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude
groundParams.FilterDescendantsInstances = { folder, kit }

local report, problems = {}, {}
for _, entry in PLACE do
	local kind, name, x, z, yaw, scale = table.unpack(entry)
	local template = kit:FindFirstChild(kind)
	assert(template, "RockKit has no " .. kind)
	local hit = workspace:Raycast(Vector3.new(x, 400, z), Vector3.new(0, -800, 0), groundParams)
	local groundY = if hit then hit.Position.Y else 0
	if hit and hit.Instance.Name ~= "Baseplate" then
		table.insert(problems, name .. ": ground ray hit " .. hit.Instance:GetFullName())
	end
	local rock = template:Clone()
	rock.Name = name
	rock:ScaleTo(scale)
	rock:PivotTo(CFrame.new(x, groundY, z) * CFrame.Angles(0, math.rad(yaw), 0))
	rock:SetAttribute("Kind", kind)
	CollectionService:AddTag(rock, TAG)
	rock.Parent = folder
	local r = footprint(rock)
	clearOf(name, x, z, r, problems)
	local _, size = rock:GetBoundingBox()
	table.insert(report, string.format("%s %s at (%d, %d) yaw %d x%.1f: %.0f x %.0f x %.0f studs", name, kind, x, z, yaw, scale, size.X, size.Y, size.Z))
end
folder.Parent = workspace

-- Set again in place: a fidelity set outside the DataModel is silently dropped
-- (measured 2026-12-03), and scaled parts need their collision rebuilt anyway.
for _, rock in folder:GetChildren() do
	for _, part in rock:GetChildren() do
		part.CollisionFidelity = KINDS[rock:GetAttribute("Kind")].fidelity
	end
end

-- Overlaps with anything already in the place (the ground excluded).
local overlap = OverlapParams.new()
overlap.FilterType = Enum.RaycastFilterType.Exclude
local ignore = { folder, workspace:FindFirstChild("Baseplate") }
local town = workspace:FindFirstChild("Dustwater")
if town and town:FindFirstChild("Ground") then
	table.insert(ignore, town.Ground)
end
overlap.FilterDescendantsInstances = ignore
for _, rock in folder:GetChildren() do
	for _, part in rock:GetChildren() do
		for _, other in workspace:GetPartsInPart(part, overlap) do
			table.insert(problems, rock.Name .. " touches " .. other:GetFullName())
		end
	end
end

ChangeHistoryService:SetWaypoint("Place desert rocks")
return string.format("%d rocks placed in Workspace.DesertRocks\n%s\n\nproblems (%d):\n%s",
	#folder:GetChildren(), table.concat(report, "\n"), #problems, table.concat(problems, "\n"))
