--[[
	place_landforms.luau: puts the painted rock kit into the place (Studio, Edit), on the terrain
	tools/terrain/territory.luau builds. Roblox's own pattern: terrain for the natural ground, mesh
	kits for hard shapes (user, 2026-12-06: "rebuild the map using this").

	Run after territory.luau and caves.luau. Safe to re-run: it rebuilds Workspace.Landforms every
	time, so edit WorldMap and the constants here, not the models.

	- Mesas: each WorldMap.Mesas entry with a model, its version stretched to the mesa's size and
	  turned by its yaw.
	- Canyon cliffs: both cliff lines of each WorldMap.Canyons entry (cliffAt out from its centre
	  line, where territory.luau leaves the floor flat) lined with cliff modules every MODULE_STEP
	  studs, facing the floor. A module's height class (tall, mid, low) and its stretch come from
	  the wall behind it, floor to rim; a run tapers with end pieces.
	- Peaks: the granite peak along the Sawtooth Sierra's inner foot, which is found on the terrain
	  (where the range comes down to within FOOT_RISE of the plains), not copied from the generator.
	- Beach stones: small clusters along each WorldMap.Lakes waterline, where the beach is sand.

	Every piece is set so each vertex built to sit under its ground line stays under the terrain:
	the kit's bottoms are cut flat (user, 2026-12-06: "rocks with flat bottoms but the bottom isn't
	the ground"). A cliff module or peak that would overlap a building is left out and reported.
	Verify with check_landform_ground.luau.

	The kit: one Model asset per piece (KIT_ASSETS), from tools/terrain/mountains.py ... export each
	jpeg (art/rocks/Mesas_<version>.glb, art/rocks/Kit_<piece>.glb); loaded once into
	ServerStorage.LandformKit. A piece's origin is its cliff line's centre on the ground; a cliff
	module faces its -Z.
]]

local AssetService = game:GetService("AssetService")
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local CollectionService = game:GetService("CollectionService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local KIT_ASSETS = { -- Model asset ids (uploaded 2026-12-06)
	MesaHuge = 76651190504835,
	MesaWide = 92857877702854,
	MesaLong = 82245771519402,
	Butte = 92515541452874,
	LowButte = 87376795016358,
	CliffWall = 113160200605757,
	CliffCornerOut = 124576700972120,
	CliffCornerIn = 140097038845906,
	CliffEndLeft = 70868181413031,
	CliffEndRight = 126749670819610,
	CliffWallMid = 75802973476280,
	CliffCornerOutMid = 102259966663128,
	CliffEndLeftMid = 102789835189647,
	CliffEndRightMid = 139219627402048,
	CliffWallLow = 138292653748799,
	CliffCornerOutLow = 137004166893869,
	CliffEndLeftLow = 75863234038211,
	CliffEndRightLow = 77074541997117,
	GranitePeak = 127771342240109,
	BeachStones = 117104706265416,
}
local GROUND_SINK = 1 -- studs every buried vertex stays under the terrain

-- canyon cliffs
local MODULE_STEP = 88 -- studs between modules; their cliff line is 96, so neighbours overlap and seams hide
local RIM_PROBE = 110 -- studs behind the cliff line where the rim is measured (the voxel wall's top)
local TANGENT_SPAN = 30 -- studs either side a module's facing is averaged over, so bends turn smoothly
local CLIFF_CLASSES = { -- tallest first: suffix, built height, least wall it stands for
	{ suffix = "", height = 100, least = 80 },
	{ suffix = "Mid", height = 65, least = 48 },
	{ suffix = "Low", height = 35, least = 22 },
}
local CLIFF_STRETCH = NumberRange.new(0.8, 1.35) -- most a module is stretched up or squashed to fit its wall
local CLIFF_JITTER = { height = 0.06, shift = 6, yaw = 0.08 } -- so a run never reads as a built wall

-- peaks
-- TODO: the generator must leave each peak a base first. Set into the voxel range's steep foot, a peak
-- sinks to its lowest buried vertex and the range swallows its uphill side (seen 2026-12-06: stumps
-- and stray apron plates). Needs WorldMap.Peaks read by territory.luau, as the canyon's cliffAt is.
local PLACE_PEAKS = false
local PEAK_SPACING = 760 -- studs between peaks along the range
local PEAK_SCALE = NumberRange.new(1.25, 1.6) -- the built peak is 296 studs tall; the Sierra stands 420
local PLAINS_PROBE = 2600 -- studs in from the north edge, past the Sierra's deepest reach, where the plains are read
local FOOT_RISE = 70 -- the range's foot: where the ground comes within this of the plains
local FOOT_HOLD = 300 -- studs the ground must stay that low south of the foot (a gorge is not the foot)
local PEAK_INSET = 180 -- studs a peak's centre stands up the slope from the foot
local PEAK_CLEAR = 260 -- studs round a peak (times its scale) that must be dry land

-- beach stones
local STONE_EVERY = 34 -- studs of shore between chances of a cluster
local STONE_CHANCE = 0.5
local STONE_OUT = NumberRange.new(2, 14) -- studs past the waterline
local STONE_SCALE = NumberRange.new(0.8, 1.5)
local SHORE_SEARCH = NumberRange.new(0.8, 1.35) -- share of a lake's radius the waterline is looked for in
local SHORE_STEP = 0.01

local NL = string.char(10) -- not a backslash escape: the MCP bridge unescapes code once more

for piece, id in KIT_ASSETS do
	assert(id ~= 0, "set KIT_ASSETS." .. piece .. " to its uploaded model asset id")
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
local rng = Random.new(20261206) -- fixed, so a re-run lays the same map

-- ---------------------------------------------------------------- the kit
local kit = ServerStorage:FindFirstChild("LandformKit")
if not kit then
	kit = Instance.new("Model")
	kit.Name = "LandformKit"
	kit.Parent = ServerStorage -- CollisionFidelity only takes on parts inside the DataModel
end

local function template(piece: string): Model
	local have = kit:FindFirstChild(piece)
	if have then
		return have
	end
	local id = KIT_ASSETS[piece]
	assert(id, "no asset for kit piece " .. piece)
	local loaded = InsertService:LoadAsset(id)
	local model = Instance.new("Model")
	model.Name = piece
	for _, part in loaded:GetDescendants() do
		if part:IsA("MeshPart") and (part.Name == piece or part.Name:match("^" .. piece .. "_%d+$")) then
			part.Anchored = true
			part.CanCollide = true
			part.CastShadow = true
			part.Material = Enum.Material.Sandstone -- footsteps; the SurfaceAppearance draws it
			part.Parent = model
		end
	end
	assert(#model:GetChildren() > 0, "asset " .. id .. " has no tiles for " .. piece)
	model.WorldPivot = CFrame.identity -- the glb origin
	model.Parent = kit
	loaded:Destroy()
	return model
end

-- Every vertex of a piece built to sit at or under its ground line (y <= 0 about the glb origin),
-- in the piece's own space, read from its meshes.
local buriedCache = {}
local function buriedVerts(piece: string): { Vector3 }
	if buriedCache[piece] then
		return buriedCache[piece]
	end
	local model = template(piece)
	local pivot = model:GetPivot()
	local buried = {}
	for _, part in model:GetChildren() do
		local mesh = AssetService:CreateEditableMeshAsync(Content.fromUri(part.MeshId))
		local positions, lo, hi = {}, Vector3.one * math.huge, -Vector3.one * math.huge
		for _, id in mesh:GetVertices() do
			local p = mesh:GetPosition(id)
			table.insert(positions, p)
			lo, hi = lo:Min(p), hi:Max(p)
		end
		mesh:Destroy()
		-- a MeshPart centres its mesh's box on its CFrame and stretches the box to its Size
		local centre, toPart = (lo + hi) / 2, part.Size / (hi - lo)
		for _, p in positions do
			local v = pivot:PointToObjectSpace(part.CFrame:PointToWorldSpace((p - centre) * toPart))
			if v.Y <= 0 then
				table.insert(buried, v)
			end
		end
	end
	assert(#buried > 0, piece .. " has no vertex at or under its ground line")
	buriedCache[piece] = buried
	return buried
end

-- ---------------------------------------------------------------- terrain
local terrainOnly = RaycastParams.new()
terrainOnly.FilterType = Enum.RaycastFilterType.Include
terrainOnly.FilterDescendantsInstances = { workspace.Terrain }

local function hitAt(x: number, z: number): RaycastResult?
	return workspace:Raycast(Vector3.new(x, 2000, z), Vector3.new(0, -4000, 0), terrainOnly)
end

local function groundAt(x: number, z: number): number?
	local hit = hitAt(x, z)
	return hit and hit.Position.Y
end

-- ---------------------------------------------------------------- placing one piece
-- Scales a model per axis about its pivot. Its tiles carry no rotation of their own (the glb has
-- none), so each tile's size and its offset from the pivot scale component-wise.
local function stretch(model: Model, scale: Vector3)
	local pivot = model:GetPivot()
	for _, part in model:GetChildren() do
		local offset = pivot:ToObjectSpace(part.CFrame)
		part.Size = part.Size * scale
		part.CFrame = pivot * (offset.Rotation + offset.Position * scale)
	end
end

local report, problems = {}, {}

-- A copy of `piece` at x, z turned by yaw (radians) and stretched by scale, set so every buried
-- vertex is GROUND_SINK under the terrain; nil (and a problem) if some vertex has no terrain under it.
local function place(piece: string, name: string, x: number, z: number, yaw: number, scale: Vector3, folder: Folder, tag: string): Model?
	local turn = CFrame.Angles(0, yaw, 0)
	local frame = CFrame.new(x, 0, z) * turn
	local base, misses = math.huge, 0
	for _, v in buriedVerts(piece) do
		local at = frame:PointToWorldSpace(Vector3.new(v.X * scale.X, 0, v.Z * scale.Z))
		local y = groundAt(at.X, at.Z)
		if y then
			base = math.min(base, y - v.Y * scale.Y)
		else
			misses += 1
		end
	end
	if misses > 0 then
		table.insert(problems, string.format("%s: %d vertices over no terrain, left out", name, misses))
		return nil
	end
	local model = template(piece):Clone()
	model.Name = name
	stretch(model, scale)
	model:PivotTo(CFrame.new(x, base - GROUND_SINK, z) * turn)
	model.LevelOfDetail = Enum.ModelLevelOfDetail.SLIM
	model:SetAttribute("Piece", piece)
	CollectionService:AddTag(model, tag)
	model.Parent = folder
	return model
end

-- ---------------------------------------------------------------- mesas
local function placeMesas(folder: Folder)
	local count = 0
	for name, m in WorldMap.Mesas do
		if not m.model then
			table.insert(report, name .. ": voxel mesa (no model yet)")
			continue
		end
		local version = WorldMap.MesaVersions[m.model]
		assert(version, name .. " names an unknown mesa version " .. tostring(m.model))
		-- the generator's footprints are axis-aligned, so a mesa turns in quarter turns only
		assert(m.yaw % 90 == 0, name .. ": yaw must be a multiple of 90")
		-- WorldMap sizes run along the world axes; a version turned a quarter spans them the other way round
		local quarter = (m.yaw / 90) % 2 == 1
		local alongX = if quarter then m.halfZ else m.halfX
		local alongZ = if quarter then m.halfX else m.halfZ
		local scale = Vector3.new(alongX / version.halfX, m.height / version.height, alongZ / version.halfZ)
		if place(m.model, name, m.x, m.z, math.rad(m.yaw), scale, folder, "Mesa") then
			count += 1
		end
	end
	table.insert(report, count .. " mesas")
end

-- ---------------------------------------------------------------- canyon cliffs
-- A point and its unit tangent at arc length s along a polyline of {x, z}
local function along(path, s: number): (Vector3, Vector3)
	for i = 1, #path - 1 do
		local a = Vector3.new(path[i][1], 0, path[i][2])
		local b = Vector3.new(path[i + 1][1], 0, path[i + 1][2])
		local length = (b - a).Magnitude
		if s <= length or i == #path - 1 then
			return a + (b - a) * math.clamp(s / length, 0, 1), (b - a).Unit
		end
		s -= length
	end
	error("a canyon path needs two points")
end

local function pathLength(path): number
	local total = 0
	for i = 1, #path - 1 do
		total += (Vector3.new(path[i + 1][1], 0, path[i + 1][2]) - Vector3.new(path[i][1], 0, path[i][2])).Magnitude
	end
	return total
end

local function classFor(wall: number)
	for _, class in CLIFF_CLASSES do
		if wall >= class.least then
			return class
		end
	end
	return nil
end

-- One side of a canyon: the modules' plan (position, facing, class, stretch), then each run of
-- neighbouring modules laid with an end piece at each end, tapering away from the run.
local function lineCanyonSide(canyonName: string, canyon, side: number, folder: Folder): number
	local length = pathLength(canyon.path)
	local modules = {}
	local s = MODULE_STEP / 2
	while s < length do
		local centre = along(canyon.path, s)
		local behind = along(canyon.path, math.max(0, s - TANGENT_SPAN))
		local ahead = along(canyon.path, math.min(length, s + TANGENT_SPAN))
		local tangent = (ahead - behind).Unit
		local out = Vector3.new(-tangent.Z, 0, tangent.X) * side -- from the centre line to this wall
		local foot = centre + out * (canyon.cliffAt + rng:NextNumber(-1, 1) * CLIFF_JITTER.shift)
		local floorY = groundAt(foot.X, foot.Z)
		local rimY = groundAt(foot.X + out.X * RIM_PROBE, foot.Z + out.Z * RIM_PROBE)
		local class = floorY and rimY and classFor(rimY - floorY)
		table.insert(modules, {
			at = foot,
			tangent = tangent,
			facing = -out, -- the cliff looks across the floor
			class = class,
			stretch = class and math.clamp((rimY - floorY) / class.height, CLIFF_STRETCH.Min, CLIFF_STRETCH.Max)
				* (1 + rng:NextNumber(-1, 1) * CLIFF_JITTER.height),
		})
		s += MODULE_STEP
	end
	local placed = 0
	local i = 1
	while i <= #modules do
		if not modules[i].class then
			i += 1
			continue
		end
		local first = i
		while i + 1 <= #modules and modules[i + 1].class do
			i += 1
		end
		local last = i
		i += 1
		if last == first then
			continue -- a lone module is a stub, not a cliff
		end
		for k = first, last do
			local m = modules[k]
			-- a module faces its -Z: Roblox yaw a turns -Z to (-sin a, -cos a) and +X to (cos a, -sin a)
			local yaw = math.atan2(-m.facing.X, -m.facing.Z) + rng:NextNumber(-1, 1) * CLIFF_JITTER.yaw
			local piece = "CliffWall" .. m.class.suffix
			if k == first or k == last then
				local plusXAhead = math.cos(yaw) * m.tangent.X - math.sin(yaw) * m.tangent.Z > 0
				local diesPlusX = if k == last then plusXAhead else not plusXAhead -- the low end points out of the run
				piece = (if diesPlusX then "CliffEndLeft" else "CliffEndRight") .. m.class.suffix
			end
			-- side +1 is on the right going along the path (facing +Z, right is -X)
			local name = string.format("%s%s%03d", canyonName, if side > 0 then "Right" else "Left", k)
			if place(piece, name, m.at.X, m.at.Z, yaw, Vector3.new(1, m.stretch, 1), folder, "Cliff") then
				placed += 1
			end
		end
	end
	return placed
end

local function placeCanyonCliffs(folder: Folder)
	for name, canyon in WorldMap.Canyons do
		local count = lineCanyonSide(name, canyon, 1, folder) + lineCanyonSide(name, canyon, -1, folder)
		table.insert(report, string.format("%s Canyon: %d cliff modules", name, count))
	end
end

-- ---------------------------------------------------------------- peaks
local function dryRound(x: number, z: number, radius: number): boolean
	for k = 0, 12 do
		local a = 2 * math.pi * k / 12
		local r = if k == 0 then 0 else radius
		local hit = hitAt(x + math.cos(a) * r, z + math.sin(a) * r)
		if not hit or hit.Material == Enum.Material.Water then
			return false
		end
	end
	return true
end

local function placeSierraPeaks(folder: Folder)
	local north = WorldMap.CENTRE_Z - WorldMap.SIZE / 2
	local west = WorldMap.CENTRE_X - WorldMap.SIZE / 2
	local count, wet, noFoot = 0, 0, 0
	local k = 0
	for x0 = west + PEAK_SPACING / 2, west + WorldMap.SIZE - PEAK_SPACING / 2, PEAK_SPACING do
		k += 1
		local x = x0 + rng:NextNumber(-0.2, 0.2) * PEAK_SPACING
		local plains = groundAt(x, north + PLAINS_PROBE)
		local footZ = nil
		if plains then
			for z = north + 200, north + PLAINS_PROBE - FOOT_HOLD, 16 do
				local low = true
				for dz = 0, FOOT_HOLD, 50 do
					local y = groundAt(x, z + dz)
					if not y or y > plains + FOOT_RISE then
						low = false
						break
					end
				end
				if low then
					footZ = z
					break
				end
			end
		end
		if not footZ then
			noFoot += 1
			continue
		end
		local scale = rng:NextNumber(PEAK_SCALE.Min, PEAK_SCALE.Max)
		local z = footZ - PEAK_INSET * scale
		if not dryRound(x, z, PEAK_CLEAR * scale) then
			wet += 1
			continue
		end
		local name = string.format("SierraPeak%02d", k)
		if place("GranitePeak", name, x, z, rng:NextNumber(0, 2 * math.pi), Vector3.one * scale, folder, "Peak") then
			count += 1
		end
	end
	table.insert(report, string.format("Sawtooth Sierra: %d peaks (%d spots by water, %d with no foot found)", count, wet, noFoot))
end

-- ---------------------------------------------------------------- beach stones
-- Clusters along each lake's waterline, where its beach is sand. The waterline is found on the
-- terrain, walking out from the lake's middle, since territory.luau roughens the shore with noise.
local function placeBeachStones(folder: Folder)
	local counts = {}
	for lakeName, lake in WorldMap.Lakes do
		local rx, rz = lake.rx, lake.rz
		local perimeter = math.pi * (3 * (rx + rz) - math.sqrt((3 * rx + rz) * (rx + 3 * rz))) -- Ramanujan
		local count = 0
		local samples = math.floor(perimeter / STONE_EVERY)
		for k = 1, samples do
			if rng:NextNumber() > STONE_CHANCE then
				continue
			end
			local a = 2 * math.pi * (k + rng:NextNumber(-0.4, 0.4)) / samples
			local reach = Vector3.new(math.cos(a) * rx, 0, math.sin(a) * rz)
			local centre = Vector3.new(lake.x, 0, lake.z)
			local shore = nil
			for f = SHORE_SEARCH.Min, SHORE_SEARCH.Max, SHORE_STEP do
				local p = centre + reach * f
				local hit = hitAt(p.X, p.Z)
				if hit and hit.Material ~= Enum.Material.Water then
					shore = p
					break
				end
			end
			if not shore then
				continue
			end
			local spot = shore + reach.Unit * rng:NextNumber(STONE_OUT.Min, STONE_OUT.Max)
			local ground = hitAt(spot.X, spot.Z)
			if not ground or ground.Material ~= Enum.Material.Sand then
				continue -- a rocky bank, a town, a river mouth: no beach here
			end
			local name = string.format("%sStones%03d", lakeName, k)
			if place("BeachStones", name, spot.X, spot.Z, rng:NextNumber(0, 2 * math.pi), Vector3.one * rng:NextNumber(STONE_SCALE.Min, STONE_SCALE.Max),
				folder, "BeachStones") then
				count += 1
			end
		end
		table.insert(counts, lakeName .. " " .. count)
	end
	table.insert(report, "beach stones: " .. table.concat(counts, ", "))
end

-- ---------------------------------------------------------------- run
for _, oldName in { "Mesas", "Landforms" } do -- Workspace.Mesas: place_mesas.luau's folder, before this tool
	local old = workspace:FindFirstChild(oldName)
	if old then
		old:Destroy()
	end
end
local root = Instance.new("Folder")
root.Name = "Landforms"
local folders = {}
for _, kind in { "Mesas", "Cliffs", "Peaks", "BeachStones" } do
	folders[kind] = Instance.new("Folder")
	folders[kind].Name = kind
	folders[kind].Parent = root
end
root.Parent = workspace

placeMesas(folders.Mesas)
task.wait()
placeCanyonCliffs(folders.Cliffs)
task.wait()
if PLACE_PEAKS then
	placeSierraPeaks(folders.Peaks)
	task.wait()
end
placeBeachStones(folders.BeachStones)

-- Collision is set in place: a fidelity set outside the DataModel is silently dropped (place_rocks.luau,
-- measured 2026-12-03), and stretched parts need it rebuilt anyway. Peaks are scenery, never climbed;
-- beach stones are small, so their default decomposition is close enough.
for kind, folder in folders do
	local fidelity = if kind == "Peaks" or kind == "BeachStones" then Enum.CollisionFidelity.Default
		else Enum.CollisionFidelity.PreciseConvexDecomposition
	for _, model in folder:GetChildren() do
		for _, part in model:GetChildren() do
			part.CollisionFidelity = fidelity
		end
	end
	task.wait()
end

-- A cliff module or peak in a building is left out; a mesa is only reported (it is placed by hand in WorldMap).
local overlap = OverlapParams.new()
overlap.FilterType = Enum.RaycastFilterType.Exclude
overlap.FilterDescendantsInstances = { root, workspace.Terrain }
local leftOut = 0
for kind, folder in folders do
	for _, model in folder:GetChildren() do
		local touching = nil
		for _, part in model:GetChildren() do
			local others = workspace:GetPartsInPart(part, overlap)
			if #others > 0 then
				touching = others[1]
				break
			end
		end
		if touching then
			table.insert(problems, string.format("%s touches %s%s", model.Name, touching:GetFullName(), if kind == "Mesas" then "" else ", left out"))
			if kind ~= "Mesas" then
				model:Destroy()
				leftOut += 1
			end
		end
	end
end

ChangeHistoryService:SetWaypoint("Place landforms")
table.sort(report)
return string.format("Workspace.Landforms: %s%s%d left out for buildings%sproblems (%d):%s%s", table.concat(report, "; "), NL,
	leftOut, NL, #problems, NL, table.concat(problems, NL))
