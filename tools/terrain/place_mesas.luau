--[[
	Puts the painted mesas into the place (Studio, Edit mode), where the terrain generator used to
	raise voxel mesas (user, 2026-12-05: replace them with the rock-kit mesas, "okay lets do it").

	Run after tools/terrain/territory.luau (which now keeps the ground natural under every mesa with
	a model) and caves.luau, from Studio's command bar or MCP execute_luau (Edit). Safe to re-run: it
	rebuilds Workspace.Mesas from WorldMap.Mesas every time, so edit that table, not the models.

	1. The kit: one Model asset per mesa version (MESA_ASSETS: art/rocks/Mesas_<version>.glb from
	   tools/terrain/mountains.py ... only=<versions> export each jpeg; one file each, since Open Cloud
	   takes at most 20 MB a file), loaded once into ServerStorage.MesaKit as one Model per version.
	   Its tiles sit at the glb's origin: the cliff line's centre, on the ground.
	2. Each mesa: its version stretched per axis by the mesa's size over the version's
	   (WorldMap.MesaVersions), turned by its yaw, stood on the lowest terrain under its cliff line so
	   no side floats.
	3. Collision is precise convex decomposition (the apron and the top can be walked), set again once
	   the parts are in the DataModel. LevelOfDetail SLIM keeps mesas on the skyline past the
	   streaming radius.
	4. The report lists each mesa's size and anything it overlaps.
]]

local ChangeHistoryService = game:GetService("ChangeHistoryService")
local CollectionService = game:GetService("CollectionService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local MESA_ASSETS = { -- Model asset ids of art/rocks/Mesas_<version>.glb (uploaded 2026-12-06)
	MesaHuge = 76651190504835,
	MesaWide = 92857877702854,
	MesaLong = 82245771519402,
	Butte = 92515541452874,
	LowButte = 87376795016358,
}
local TAG = "Mesa"
local EDGE_SAMPLES = 32 -- ground rays round each cliff line
local GROUND_SINK = 1 -- studs a mesa sits below the lowest ground under its edge
local FIDELITY = Enum.CollisionFidelity.PreciseConvexDecomposition

for version, id in MESA_ASSETS do
	assert(id ~= 0, "set MESA_ASSETS." .. version .. " to the uploaded Mesas_" .. version .. ".glb model asset id")
end

local function freshRequire(module: ModuleScript)
	-- a clone, so an edited table is read fresh instead of from Studio's require cache
	local copy = module:Clone()
	copy.Parent = ServerStorage
	local ok, result = pcall(require, copy)
	copy:Destroy()
	assert(ok, result)
	return result
end

local WorldMap = freshRequire(ReplicatedStorage.Shared.Tables.WorldMap)

local function buildKit(): Model
	local kit = Instance.new("Model")
	kit.Name = "MesaKit"
	kit.Parent = ServerStorage -- CollisionFidelity only takes on parts inside the DataModel
	for version in WorldMap.MesaVersions do
		local id = MESA_ASSETS[version]
		assert(id, "no asset for mesa version " .. version)
		local loaded = InsertService:LoadAsset(id)
		local model = Instance.new("Model")
		model.Name = version
		for _, part in loaded:GetDescendants() do
			if part:IsA("MeshPart") and part.Name:match("^" .. version .. "_%d+$") then
				part.Anchored = true
				part.CanCollide = true
				part.CastShadow = true
				part.Material = Enum.Material.Sandstone -- footsteps; the SurfaceAppearance draws it
				part.Parent = model
			end
		end
		assert(#model:GetChildren() > 0, "Mesas asset has no tiles for " .. version)
		model.WorldPivot = CFrame.identity -- the glb origin: the cliff line's centre on the ground
		model.Parent = kit
		loaded:Destroy()
	end
	return kit
end

-- Scales a model per axis about its pivot. Its tiles carry no rotation of their own (the glb has
-- none), so each tile's size and its offset from the pivot scale component-wise.
local function stretch(model: Model, scale: Vector3)
	local pivot = model:GetPivot()
	for _, part in model:GetChildren() do
		local local_ = pivot:ToObjectSpace(part.CFrame)
		part.Size = part.Size * scale
		part.CFrame = pivot * (local_.Rotation + local_.Position * scale)
	end
end

local terrainOnly = RaycastParams.new()
terrainOnly.FilterType = Enum.RaycastFilterType.Include
terrainOnly.FilterDescendantsInstances = { workspace.Terrain }

-- halfX, halfZ along the world axes, as WorldMap.Mesas gives them
local function lowestGroundUnder(x: number, z: number, halfX: number, halfZ: number): (number, number)
	local lowest, misses = math.huge, 0
	for i = 1, EDGE_SAMPLES do
		local a = 2 * math.pi * i / EDGE_SAMPLES
		local px, pz = x + math.cos(a) * halfX, z + math.sin(a) * halfZ
		local hit = workspace:Raycast(Vector3.new(px, 2000, pz), Vector3.new(0, -4000, 0), terrainOnly)
		if hit then
			lowest = math.min(lowest, hit.Position.Y)
		else
			misses += 1
		end
	end
	return lowest, misses
end

local kit = ServerStorage:FindFirstChild("MesaKit") or buildKit()

local old = workspace:FindFirstChild("Mesas")
if old then
	old:Destroy()
end
local folder = Instance.new("Folder")
folder.Name = "Mesas"

local report, problems = {}, {}
for name, m in WorldMap.Mesas do
	if not m.model then
		table.insert(report, name .. ": voxel mesa (no model yet)")
		continue
	end
	local version = WorldMap.MesaVersions[m.model]
	assert(version, name .. " names an unknown mesa version " .. tostring(m.model))
	local template = kit:FindFirstChild(m.model)
	assert(template, "MesaKit has no " .. m.model)
	-- the generator's footprints are axis-aligned, so a mesa turns in quarter turns only
	assert(m.yaw % 90 == 0, name .. ": yaw must be a multiple of 90")
	local groundY, misses = lowestGroundUnder(m.x, m.z, m.halfX, m.halfZ)
	if misses > 0 then
		table.insert(problems, string.format("%s: %d of %d ground rays found no terrain", name, misses, EDGE_SAMPLES))
	end
	local model = template:Clone()
	model.Name = name
	-- WorldMap sizes run along the world axes; a version turned a quarter spans them the other way round
	local quarter = (m.yaw / 90) % 2 == 1
	local alongX = if quarter then m.halfZ else m.halfX
	local alongZ = if quarter then m.halfX else m.halfZ
	stretch(model, Vector3.new(alongX / version.halfX, m.height / version.height, alongZ / version.halfZ))
	model:PivotTo(CFrame.new(m.x, groundY - GROUND_SINK, m.z) * CFrame.Angles(0, math.rad(m.yaw), 0))
	model.LevelOfDetail = Enum.ModelLevelOfDetail.SLIM
	model:SetAttribute("Version", m.model)
	CollectionService:AddTag(model, TAG)
	model.Parent = folder
	local _, size = model:GetBoundingBox()
	table.insert(report, string.format("%s: %s at (%.0f, %.0f, %.0f) yaw %d, %.0f x %.0f x %.0f studs", name, m.model,
		m.x, groundY - GROUND_SINK, m.z, m.yaw, size.X, size.Y, size.Z))
end
folder.Parent = workspace

-- Set again in place: a fidelity set outside the DataModel is silently dropped (place_rocks.luau,
-- measured 2026-12-03), and stretched parts need their collision rebuilt anyway.
for _, model in folder:GetChildren() do
	for _, part in model:GetChildren() do
		part.CollisionFidelity = FIDELITY
	end
end

local overlap = OverlapParams.new()
overlap.FilterType = Enum.RaycastFilterType.Exclude
overlap.FilterDescendantsInstances = { folder, workspace.Terrain }
for _, model in folder:GetChildren() do
	for _, part in model:GetChildren() do
		for _, other in workspace:GetPartsInPart(part, overlap) do
			table.insert(problems, model.Name .. " touches " .. other:GetFullName())
		end
	end
end

ChangeHistoryService:SetWaypoint("Place mesas")
table.sort(report)
local NL = string.char(10) -- not a backslash escape: the MCP bridge unescapes code once more
return string.format("%d mesas placed in Workspace.Mesas%s%s%s%sproblems (%d):%s%s", #folder:GetChildren(), NL,
	table.concat(report, NL), NL, NL, #problems, NL, table.concat(problems, NL))
