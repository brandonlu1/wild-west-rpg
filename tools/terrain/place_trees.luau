--[[
	Puts the two trees into the place (Studio, Edit mode).

	Run the whole file in Studio's command bar or through MCP execute_luau
	(Edit). Safe to run again: it rebuilds Workspace.DesertTrees from the
	same seed. Run place_rocks.luau and place_plants.luau first: trees keep
	off the rocks, the buildings and the plants already standing.

	1. The kit: art/plants/Trees.glb (tools/terrain/trees.py) is the Model
	   asset TREES_ASSET, loaded once into ServerStorage.TreeKit, one MeshPart
	   per tree with attribute Offset = its box centre from the tree's foot.
	2. Where (user 2026-12-03: "add these"):
	     Joshua trees   the open desert, in loose groves and alone, clear of
	                    the areas the game uses (KEEP_CLEAR, as place_rocks)
	     cottonwoods    where there is water or people: three round the
	                    Judge's water hole, just outside its sand (the fight
	                    stays open), and seven at the ends of Dustwater's
	                    Main Street and behind its rows (never on the street)
	3. Each tree: the painted MeshPart, which nothing collides with or hits
	   (walk and shoot under the crown), and an invisible upright cylinder
	   round its trunk (child "Trunk") that stops players and bullets.
	   RenderFidelity stays Automatic so far trees drop detail.
]]

local CollectionService = game:GetService("CollectionService")
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local InsertService = game:GetService("InsertService")
local ServerStorage = game:GetService("ServerStorage")

-- "Desert Trees v2" (Trees.glb, 2026-12-03): colour + normal maps, so it loads
-- as a SurfaceAppearance (matte, bark scales catch the light). v1 was colour
-- only (MeshPart.TextureID on SmoothPlastic), which looked plastic; switching
-- the part's Material (Concrete etc.) barely changed that, the texture covers it.
local TREES_ASSET = 137629009223967
local TAG = "DesertTree"
local SEED = 20261204
local EDGE = 960
local NEAR = 650 -- full density within this radius of the spawn
local FAR_DENSITY = 0.4
local MARGIN = 16 -- studs from a KEEP_CLEAR area (Joshua trees)
local GROVES = 10 -- Joshua groves of 2 to 4
local SINGLES = 12 -- lone Joshua trees

local KINDS = {
	JoshuaTree = {
		scale = { 0.8, 1.25 },
		crown = 5.2, -- studs, the crown's radius at scale 1
		trunk = { centre = Vector3.new(0.12, 2.3, 0.05), height = 4.9, across = 1.15 },
		triangles = 3018,
	},
	Cottonwood = {
		scale = { 0.9, 1.15 },
		crown = 10.5,
		trunk = { centre = Vector3.new(0.3, 3.6, 0.15), height = 7.8, across = 2.1 },
		triangles = 4436,
	},
}

-- The Judge's water hole (Shared.Monsters.Judge.ARENA): the sand is 62
-- studs round (220, -380), the pond 16 left and 10 back of the middle.
local WATER_HOLE = { x = 220, z = -380, sand = 62 }
local WATER_TREES = { { 148, 74 }, { 122, 80 }, { 174, 77 } } -- bearing (degrees, from +x toward +z), distance

-- Dustwater: buildings x -148..207; the south row ends at z 48, the north
-- row starts at z 84, and Main Street (WorldMap.Towns.Dustwater's painted
-- street) is x -156..218, z 38..98. Spots past the street's ends and behind
-- the rows; each is still checked against the buildings. Town trees may stand
-- on the town's painted yards, but never on Main Street or the rail bed.
local TOWN_TREES = {
	{ -178, 112 }, { -176, 20 }, { 252, 104 }, { 252, 22 }, { 58, 182 }, { 112, -34 }, { 332, -92 },
}
local MAIN_STREET = { x0 = -156, x1 = 218, z0 = 38, z1 = 98 }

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
	local loaded = InsertService:LoadAsset(TREES_ASSET)
	local kit = Instance.new("Folder")
	kit.Name = "TreeKit"
	for kind in KINDS do
		local part = loaded:FindFirstChild(kind, true)
		assert(part and part:IsA("MeshPart"), "asset has no MeshPart " .. kind)
		part:SetAttribute("Offset", part.Position) -- loaded where the glb put it: origin = the tree's foot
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

local kit = ServerStorage:FindFirstChild("TreeKit") or buildKit()
local baseplate = workspace:FindFirstChild("Baseplate")
assert(baseplate, "no Workspace.Baseplate to stand the trees on")

local old = workspace:FindFirstChild("DesertTrees")
if old then
	old:Destroy()
end
local folder = Instance.new("Folder")
folder.Name = "DesertTrees"
folder.Parent = workspace

local probe = Instance.new("Part")
probe.Name = "TreeProbe"
probe.Anchored = true
probe.CanCollide = false
probe.CanTouch = false
probe.Transparency = 1
probe.Parent = workspace

local plantsFolder = workspace:FindFirstChild("DesertPlants")
-- clones, so an edited table is read fresh instead of from Studio's require cache
local function freshRequire(module: ModuleScript)
	local copy = module:Clone()
	copy.Parent = ServerStorage
	local ok, result = pcall(require, copy)
	copy:Destroy()
	assert(ok, result)
	return result
end
local Shared = game:GetService("ReplicatedStorage").Shared
local dustwater = freshRequire(Shared.Tables.WorldMap).Towns.Dustwater
local TownGround = freshRequire(Shared.Util.TownGround)
local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude
groundParams.FilterDescendantsInstances = { folder, kit, probe, plantsFolder }

local overlap = OverlapParams.new()
overlap.FilterType = Enum.RaycastFilterType.Exclude
overlap.FilterDescendantsInstances = { folder, probe, baseplate, plantsFolder }

-- the plants already standing: a trunk keeps off them (a crown may hang over them)
local plants: { { x: number, z: number, r: number } } = {}
if plantsFolder then
	for _, p in plantsFolder:GetChildren() do
		if p:IsA("BasePart") then
			table.insert(plants, { x = p.Position.X, z = p.Position.Z, r = math.max(p.Size.X, p.Size.Z) * 0.4 })
		end
	end
end

local rng = Random.new(SEED)
local trees: { { x: number, z: number, r: number } } = {}
local counts: { [string]: number } = {}
local skipped: { [string]: number } = {}
local made = 0

local function skip(reason: string): boolean
	skipped[reason] = (skipped[reason] or 0) + 1
	return false
end

-- One tree at (x, z) if the spot passes. `free`: a hand-picked spot (town,
-- water hole) that skips the KEEP_CLEAR test but not the others.
local function tryPlace(kind: string, x: number, z: number, free: boolean?): boolean
	local def = KINDS[kind]
	if math.abs(x) > EDGE or math.abs(z) > EDGE then
		return skip("off the baseplate")
	end
	local template = kit:FindFirstChild(kind) :: MeshPart
	local s = rng:NextNumber(def.scale[1], def.scale[2])
	local yaw = rng:NextNumber(0, 2 * math.pi)
	local size = template.Size * s
	local crown = def.crown * s
	local trunkR = def.trunk.across * s / 2
	if not free and not clearOf(x, z, crown * 0.8, MARGIN) then
		return skip("too near a game area")
	end
	if x + crown > MAIN_STREET.x0 and x - crown < MAIN_STREET.x1 and z + crown > MAIN_STREET.z0 and z - crown < MAIN_STREET.z1 then
		return skip("over Main Street")
	end
	local hole = math.sqrt((x - WATER_HOLE.x) ^ 2 + (z - WATER_HOLE.z) ^ 2)
	if hole - trunkR < WATER_HOLE.sand + 4 then
		return skip("on the water hole's sand")
	end
	for _, t in trees do
		if (t.x - x) ^ 2 + (t.z - z) ^ 2 < ((t.r + crown) * 0.75) ^ 2 then
			return skip("too near another tree")
		end
	end
	for _, p in plants do
		if (p.x - x) ^ 2 + (p.z - z) ^ 2 < (p.r + trunkR + 0.6) ^ 2 then
			return skip("trunk on a plant")
		end
	end
	local hit = workspace:Raycast(Vector3.new(x, 300, z), Vector3.new(0, -600, 0), groundParams)
	local townGround = free
		and hit ~= nil
		and hit.Instance == workspace.Terrain
		and TownGround.paintAt(dustwater, x, z) == "yard"
	if hit == nil or (hit.Instance ~= baseplate and not townGround) then
		return skip("not on open ground")
	end
	local foot = CFrame.new(x, hit.Position.Y, z) * CFrame.Angles(0, yaw, 0)
	local offset = (template:GetAttribute("Offset") :: Vector3) * s
	-- the trunk, then the crown, against the rocks and buildings
	local trunkTop = def.trunk.height * s
	probe.Size = Vector3.new(trunkR * 2.4, trunkTop - 0.6, trunkR * 2.4)
	probe.CFrame = foot * CFrame.new(def.trunk.centre.X * s, 0.5 + (trunkTop - 0.6) / 2, def.trunk.centre.Z * s)
	if #workspace:GetPartsInPart(probe, overlap) > 0 then
		return skip("trunk touches a rock or building")
	end
	local crownLow = trunkTop * 0.9
	probe.Size = Vector3.new(size.X * 0.75, math.max(size.Y - crownLow - 0.5, 1), size.Z * 0.75)
	probe.CFrame = foot * CFrame.new(offset.X, crownLow + probe.Size.Y / 2, offset.Z)
	if #workspace:GetPartsInPart(probe, overlap) > 0 then
		return skip("crown touches a rock or building")
	end

	local tree = template:Clone()
	tree.Name = kind
	tree.Size = size
	tree.CFrame = foot * CFrame.new(offset)
	tree.Anchored = true
	tree.CanCollide = false
	tree.CanQuery = false
	tree.CanTouch = false
	tree.CastShadow = true
	tree.Color = Color3.new(1, 1, 1) -- the SurfaceAppearance draws it
	tree.Material = Enum.Material.Wood -- sounds only: the SurfaceAppearance covers the look
	tree:SetAttribute("Offset", nil)
	tree:SetAttribute("Kind", kind)
	CollectionService:AddTag(tree, TAG)

	local trunk = Instance.new("Part")
	trunk.Name = "Trunk"
	trunk.Shape = Enum.PartType.Cylinder -- along its X: stood up below
	trunk.Size = Vector3.new(def.trunk.height * s, def.trunk.across * s, def.trunk.across * s)
	trunk.CFrame = foot * CFrame.new(def.trunk.centre * s) * CFrame.Angles(0, 0, math.pi / 2)
	trunk.Anchored = true
	trunk.CanCollide = true
	trunk.CanQuery = true -- bullets stop at the trunk
	trunk.CanTouch = false
	trunk.CastShadow = false
	trunk.Transparency = 1
	trunk.Parent = tree
	tree.Parent = folder
	table.insert(trees, { x = x, z = z, r = crown })
	counts[kind] = (counts[kind] or 0) + 1
	made += 1
	if made % 20 == 0 then
		task.wait()
	end
	return true
end

local function openSpot(): (number, number)
	while true do
		local x, z = rng:NextNumber(-EDGE, EDGE), rng:NextNumber(-EDGE, EDGE)
		if x * x + z * z < NEAR * NEAR or rng:NextNumber() < FAR_DENSITY then
			return x, z
		end
	end
end

-- 1. Cottonwoods at the water hole and in town (hand-picked spots, checked).
for _, spot in WATER_TREES do
	local a = math.rad(spot[1])
	local d = spot[2]
	tryPlace("Cottonwood", WATER_HOLE.x + math.cos(a) * d, WATER_HOLE.z + math.sin(a) * d, true)
end
for _, spot in TOWN_TREES do
	for try = 1, 6 do -- the spot itself first, then nudged a little
		local jx = if try == 1 then 0 else rng:NextNumber(-6, 6)
		local jz = if try == 1 then 0 else rng:NextNumber(-6, 6)
		if tryPlace("Cottonwood", spot[1] + jx, spot[2] + jz, true) then
			break
		end
	end
end

-- 2. Joshua groves.
local groves = 0
for _ = 1, 500 do
	if groves >= GROVES then
		break
	end
	local x, z = openSpot()
	if tryPlace("JoshuaTree", x, z) then
		groves += 1
		local more = rng:NextInteger(1, 3)
		local got = 0
		for _ = 1, more * 8 do
			if got >= more then
				break
			end
			local a = rng:NextNumber(0, 2 * math.pi)
			local d = rng:NextNumber(8, 20)
			if tryPlace("JoshuaTree", x + math.cos(a) * d, z + math.sin(a) * d) then
				got += 1
			end
		end
	end
end

-- 3. Lone Joshua trees.
local singles = 0
for _ = 1, SINGLES * 12 do
	if singles >= SINGLES then
		break
	end
	local x, z = openSpot()
	if tryPlace("JoshuaTree", x, z) then
		singles += 1
	end
end

probe:Destroy()

local lines, triangles = {}, 0
for kind, n in counts do
	triangles += n * KINDS[kind].triangles
	table.insert(lines, string.format("%s %d", kind, n))
end
table.sort(lines)
local why = {}
for reason, n in skipped do
	table.insert(why, string.format("%s %d", reason, n))
end
table.sort(why)

ChangeHistoryService:SetWaypoint("Place desert trees")
return string.format(
	"%d trees in Workspace.DesertTrees (%d Joshua groves, %d lone Joshua trees)\n%s\n%d triangles in all\n\nspots skipped: %s",
	made,
	groves,
	singles,
	table.concat(lines, ", "),
	triangles,
	table.concat(why, ", ")
)
