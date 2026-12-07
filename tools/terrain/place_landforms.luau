--[[
	place_landforms.luau: puts the painted rock kit into the place (Studio, Edit), on the terrain
	tools/terrain/territory.luau builds. Roblox's own pattern: terrain for the natural ground, mesh
	kits for hard shapes (user, 2026-12-06: "rebuild the map using this").

	Run after territory.luau and caves.luau. Safe to re-run: it rebuilds Workspace.Landforms every
	time, so edit WorldMap and the constants here, not the models.

	- Mesas: each WorldMap.Mesas entry with a model, its version stretched to the mesa's size and
	  turned by its yaw.
	- Cliffs: chains of cliff modules every MODULE_STEP studs, each classed (tall, mid, low) and
	  stretched to the wall behind it, runs tapered with end pieces: both walls of each
	  WorldMap.Canyons entry (cliffAt out from its centre line), each WorldMap.CliffLines line (the
	  Sundown Cliffs' foot), and a ring round each voxel mesa (Hollow Mesa), standing at its foot:
	  closed, or open at the mouth and clear of the tunnels if a carved cave comes out there.
	- Peaks: WorldMap.Peaks along the edge ranges' inner feet (granite and red sandstone), where
	  territory.luau keeps the range's lift off each footprint.
	- Waterlines: every shore on the map found on the terrain; beach stones where it is sand, a low
	  rock outcrop where a bank climbs steeply.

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

local KIT_ASSETS = { -- Model asset ids (smooth-sand kit uploaded 2026-12-06; BeachStones unchanged)
	MesaHuge = 139425910704552,
	MesaWide = 85037920431670,
	MesaLong = 75227737990212,
	Butte = 107395855188257,
	LowButte = 88860455731526,
	CliffWall = 92928982420704,
	CliffCornerOut = 130343550203531,
	CliffCornerIn = 134750330762572,
	CliffEndLeft = 135563263627698,
	CliffEndRight = 90223207056933,
	CliffWallMid = 121628869272416,
	CliffCornerOutMid = 80869031244140,
	CliffEndLeftMid = 77367731910046,
	CliffEndRightMid = 137727586118280,
	CliffWallLow = 121362765594746,
	CliffCornerOutLow = 132411483494194,
	CliffEndLeftLow = 93210826879967,
	CliffEndRightLow = 93983380275464,
	GranitePeak = 75362819360676,
	RedPeak = 70936394571815,
	BeachStones = 117104706265416,
}
local GROUND_SINK = 1 -- studs every buried vertex stays under the terrain

-- cliffs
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

-- a voxel mesa ringed with cliffs, standing at its foot
local RING_SAMPLES = 360
local RING_START = 40 -- studs out from the mesa's middle its foot is looked for from ...
local RING_MAX = 700 -- ... and up to
local RING_STEP = 8 -- studs between the ground samples along a bearing
local RING_STEEP = 3 -- studs the ground falls over one step on a cliff (about 1 in 3 or steeper)
local RING_FLAT_STEPS = 2 -- steps gentler than that end a cliff (one can be a ledge on its face)
local RING_WALL_LEAST = 30 -- studs a drop must fall to be ringed: over the low class's least, so a river bank never wins
local RING_SMOOTH = 3 -- samples either side the foot's radius is averaged over, so the ring does not zigzag
local RING_OUT = 2 -- studs the cliff line stands out from the voxel foot, so it sits on the plain
local MODULE_DEPTH = 80 -- studs a module reaches behind its cliff line (columns and mass)
local CAVE_CLEAR = 24 -- studs a module keeps from the cave's tunnels and rooms

-- waterlines
local SCAN_STEP = 24 -- studs between the map scan's samples (the narrowest river is about 40 wide)
local SHORE_RADIUS = 14 -- studs round a shore point the way out of the water is read at
local STONE_EVERY = 30 -- studs of shore per chance of a stone cluster
local STONE_CHANCE = 0.45
local STONE_OUT = NumberRange.new(2, 10) -- studs past the waterline
local STONE_SCALE = NumberRange.new(0.8, 1.5)
local OUTCROP_RISE = 20 -- studs a bank must climb within OUTCROP_PROBE of the water for a rock outcrop
local OUTCROP_PROBE = 50
local OUTCROP_SPACING = 160 -- studs between outcrops
local TOWN_CLEAR = 60 -- studs round a town's ground left without stones or outcrops, so the town reaches its water
local OUTCROP_SET = 24 -- studs up the bank from the waterline an outcrop's cliff line stands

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
local TownGround = freshRequire(ReplicatedStorage.Shared.Util.TownGround)
-- the region this place is (Workspace attribute MapRegion): pieces past its margin are left out
local MAP_REGION = workspace:GetAttribute("MapRegion")
assert(MAP_REGION == nil or WorldMap.Regions[MAP_REGION], "Workspace MapRegion names no WorldMap.Regions entry: " .. tostring(MAP_REGION))
local outsideRegion = 0
local rng = Random.new(20261206) -- fixed, so a re-run lays the same map

-- ---------------------------------------------------------------- the kit
local kit = ServerStorage:FindFirstChild("LandformKit")
if not kit then
	kit = Instance.new("Model")
	kit.Name = "LandformKit"
	kit.Parent = ServerStorage -- CollisionFidelity only takes on parts inside the DataModel
end

local function template(piece: string): Model
	local id = KIT_ASSETS[piece]
	assert(id, "no asset for kit piece " .. piece)
	local have = kit:FindFirstChild(piece)
	if have and have:GetAttribute("AssetId") == id then
		return have
	elseif have then
		have:Destroy() -- an older upload of the piece
	end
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
	model:SetAttribute("AssetId", id)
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
-- The height a piece's origin settles at so every buried vertex is on or under the ground (the
-- lowest ground under them wins), and how many of them have no ground under them.
local function settle(piece: string, x: number, z: number, yaw: number, scale: Vector3): (number, number)
	local frame = CFrame.new(x, 0, z) * CFrame.Angles(0, yaw, 0)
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
	return base, misses
end

local function place(piece: string, name: string, x: number, z: number, yaw: number, scale: Vector3, folder: Folder, tag: string): Model?
	if MAP_REGION and WorldMap.outsideRegion(MAP_REGION, x, z) > WorldMap.REGION_MARGIN then
		outsideRegion += 1
		return nil
	end
	local turn = CFrame.Angles(0, yaw, 0)
	local base, misses = settle(piece, x, z, yaw, scale)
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

-- ---------------------------------------------------------------- cliff chains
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
	error("a cliff path needs two points")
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

-- Spots every MODULE_STEP along a polyline, each `offset` studs out along its normal (the right
-- going along it, times side), looking facingOf(out). On a closed path (a ring) the step is evened
-- out so the seam is one step like the rest, and tangents wrap across it.
local function spotsAlong(path, side: number, offset: number, facingOf: (Vector3) -> Vector3, closed: boolean?)
	local length = pathLength(path)
	local step = if closed then length / math.max(3, math.round(length / MODULE_STEP)) else MODULE_STEP
	local function pointAt(s: number): Vector3
		return (along(path, if closed then s % length else math.clamp(s, 0, length)))
	end
	local spots = {}
	local s = step / 2
	while s < length do
		local centre = along(path, s)
		local tangent = (pointAt(s + TANGENT_SPAN) - pointAt(s - TANGENT_SPAN)).Unit
		local out = Vector3.new(-tangent.Z, 0, tangent.X) * side
		table.insert(spots, {
			at = centre + out * (offset + rng:NextNumber(-1, 1) * CLIFF_JITTER.shift),
			tangent = tangent,
			facing = facingOf(out),
		})
		s += step
	end
	return spots
end

-- Cliff modules on a row of spots ({at, tangent, facing}): each classed by the wall behind it (floor
-- at its foot, rim RIM_PROBE behind) and stretched from where it settles (often below that floor,
-- where the ground falls away in front) up to the rim, runs of neighbours laid with an end piece at each end
-- tapering away from the run, a lone module left out as a stub. keep(spot) may veto a spot.
-- closed: the spots go round a ring, so a run may cross the seam, and a whole ring has no ends.
local function chainModules(name: string, spots, folder: Folder, keep: ((any) -> boolean)?, closed: boolean?): number
	local modules = {}
	for _, spot in spots do
		local floorY = groundAt(spot.at.X, spot.at.Z)
		local back = spot.at - spot.facing * RIM_PROBE
		local rimY = groundAt(back.X, back.Z)
		local class = floorY and rimY and classFor(rimY - floorY)
		if class and keep and not keep(spot) then
			class = nil
		end
		table.insert(modules, {
			at = spot.at,
			tangent = spot.tangent,
			facing = spot.facing,
			class = class,
			rimY = rimY,
			jitter = 1 + rng:NextNumber(-1, 1) * CLIFF_JITTER.height,
		})
	end
	local wholeRing = false
	if closed then
		local gap = nil
		for k, m in modules do
			if not m.class then
				gap = k
				break
			end
		end
		if gap then -- start at a gap so a run across the seam is laid as one run
			local turned = table.move(modules, gap, #modules, 1, {})
			modules = table.move(modules, 1, gap - 1, #turned + 1, turned)
		else
			wholeRing = true
		end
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
			continue
		end
		for k = first, last do
			local m = modules[k]
			-- a module faces its -Z: Roblox yaw a turns -Z to (-sin a, -cos a) and +X to (cos a, -sin a)
			local yaw = math.atan2(-m.facing.X, -m.facing.Z) + rng:NextNumber(-1, 1) * CLIFF_JITTER.yaw
			local piece = "CliffWall" .. m.class.suffix
			if not wholeRing and (k == first or k == last) then
				local plusXAhead = math.cos(yaw) * m.tangent.X - math.sin(yaw) * m.tangent.Z > 0
				local diesPlusX = if k == last then plusXAhead else not plusXAhead -- the low end points out of the run
				piece = (if diesPlusX then "CliffEndLeft" else "CliffEndRight") .. m.class.suffix
			end
			-- buried vertices sit at most a few studs down, so settling at full height is near enough to size by
			local footY = settle(piece, m.at.X, m.at.Z, yaw, Vector3.one) - GROUND_SINK
			local stretch = math.clamp((m.rimY - footY) / m.class.height, CLIFF_STRETCH.Min, CLIFF_STRETCH.Max) * m.jitter
			if place(piece, string.format("%s%03d", name, k), m.at.X, m.at.Z, yaw, Vector3.new(1, stretch, 1), folder, "Cliff") then
				placed += 1
			end
		end
	end
	return placed
end

-- Studs from (px, pz) to the segment a..b in plan
local function segDist(px: number, pz: number, a: Vector3, b: Vector3): number
	local ab = Vector3.new(b.X - a.X, 0, b.Z - a.Z)
	local t = if ab.Magnitude > 1e-6 then math.clamp(((px - a.X) * ab.X + (pz - a.Z) * ab.Z) / ab.Magnitude ^ 2, 0, 1) else 0
	return math.sqrt((px - (a.X + ab.X * t)) ^ 2 + (pz - (a.Z + ab.Z * t)) ^ 2)
end

-- Studs out from (x, z) along (dx, dz) to the foot of the biggest steep drop (at least
-- RING_WALL_LEAST), or nil. The biggest, not the first: a lower shelf is ringed at its own outer
-- cliff, not at the small step onto it, and a river bank further out is too low to win.
local function footAlong(x: number, z: number, dx: number, dz: number): number?
	local best, bestDrop = nil, RING_WALL_LEAST
	local zoneTop, footR, footY, flat = nil, nil, nil, 0
	local r = RING_START
	local y = groundAt(x + dx * r, z + dz * r)
	while y and r < RING_MAX do
		local ahead = groundAt(x + dx * (r + RING_STEP), z + dz * (r + RING_STEP))
		if not ahead then
			break
		end
		if y - ahead >= RING_STEEP then
			zoneTop = zoneTop or y
			footR, flat = nil, 0
		elseif zoneTop then
			if flat == 0 then
				footR, footY = r, y
			end
			flat += 1
			if flat >= RING_FLAT_STEPS then
				if zoneTop - footY >= bestDrop then
					best, bestDrop = footR, zoneTop - footY
				end
				zoneTop, flat = nil, 0
			end
		end
		r += RING_STEP
		y = ahead
	end
	return best
end

-- Spots round a voxel mesa's foot, facing out, from angle start (a carved cave's mouth, so an open
-- ring's ends fall in its gap). Each module stands on the plain like a canyon wall's and its back
-- is buried in the voxel slope; chainModules sizes it to the rim behind.
local function ringSpots(name: string, m, start: number, closed: boolean)
	local found = table.create(RING_SAMPLES)
	local any = false
	for k = 1, RING_SAMPLES do
		local a = start + 2 * math.pi * (k - 1) / RING_SAMPLES
		found[k] = footAlong(m.x, m.z, math.cos(a), math.sin(a))
		any = any or found[k] ~= nil
	end
	assert(any, name .. ": no cliff of " .. RING_WALL_LEAST .. " studs found round it to ring")
	local radii = table.create(RING_SAMPLES)
	for k = 1, RING_SAMPLES do -- a bearing with no cliff takes its nearest neighbour's foot
		for step = 0, RING_SAMPLES // 2 do
			local r = found[(k - 1 + step) % RING_SAMPLES + 1] or found[(k - 1 - step) % RING_SAMPLES + 1]
			if r then
				radii[k] = r
				break
			end
		end
	end
	local points = table.create(RING_SAMPLES)
	for k = 1, RING_SAMPLES do
		local sum = 0
		for j = -RING_SMOOTH, RING_SMOOTH do
			sum += radii[(k - 1 + j) % RING_SAMPLES + 1]
		end
		local a = start + 2 * math.pi * (k - 1) / RING_SAMPLES
		local r = sum / (2 * RING_SMOOTH + 1) + RING_OUT
		points[k] = Vector3.new(m.x + math.cos(a) * r, 0, m.z + math.sin(a) * r)
	end
	local path = {}
	for k = 1, RING_SAMPLES + 1 do
		local p = points[(k - 1) % RING_SAMPLES + 1]
		table.insert(path, { p.X, p.Z })
	end
	-- the ring runs the way the angle grows, so its right is inward: side -1 is out from the mesa
	return spotsAlong(path, -1, 0, function(out)
		return out -- a ring module looks out from the mesa
	end, closed)
end

-- Does a module standing at spot reach into the cave (its tunnels, branches or rooms)?
local function clearOfCave(cave)
	local points = {}
	for _, p in cave.path do
		table.insert(points, { x = p.x, z = p.z, r = p.radius })
	end
	for _, branch in cave.branches do
		for _, p in branch do
			table.insert(points, { x = p.x, z = p.z, r = p.radius })
		end
	end
	for _, c in cave.chambers do
		table.insert(points, { x = c.x, z = c.z, r = c.radius })
	end
	return function(spot): boolean
		local deep = spot.at - spot.facing * MODULE_DEPTH
		for _, p in points do
			if segDist(p.x, p.z, spot.at, deep) < p.r + CAVE_CLEAR then
				return false
			end
		end
		return true
	end
end

local function placeCliffs(folder: Folder)
	for name, canyon in WorldMap.Canyons do
		local count = 0
		for _, side in { 1, -1 } do
			-- side +1 is on the right going along the path (facing +Z, right is -X)
			local spots = spotsAlong(canyon.path, side, canyon.cliffAt, function(out)
				return -out -- the cliff looks across the floor
			end)
			count += chainModules(name .. (if side > 0 then "Right" else "Left"), spots, folder)
		end
		table.insert(report, string.format("%s Canyon: %d cliff modules", name, count))
	end
	for name, line in WorldMap.CliffLines do
		local faces = Vector3.new(line.faces[1], 0, line.faces[2]).Unit
		local spots = spotsAlong(line.path, 1, 0, function(out)
			return if out:Dot(faces) >= 0 then out else -out
		end)
		table.insert(report, string.format("%s cliff line: %d modules", name, chainModules(name, spots, folder)))
	end
	for name, m in WorldMap.Mesas do -- a voxel mesa, ringed with kit cliffs
		if m.model then
			continue
		end
		local cave = WorldMap.Caves[name]
		local open = cave ~= nil and cave.carved -- a carved cave keeps its mouth and tunnels clear
		local start = if open then math.atan2(cave.mouth.z - m.z, cave.mouth.x - m.x) else 0
		local spots = ringSpots(name, m, start, not open)
		local placed = chainModules(name .. "Ring", spots, folder, if open then clearOfCave(cave) else nil, not open)
		table.insert(report, string.format("%s ring (%s): %d modules", name, if open then "open at its cave" else "closed", placed))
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

-- The peaks of WorldMap.Peaks, where territory.luau left them the plains to stand on. A peak with
-- water under its footprint is a mistake in the table (it would dam a river): left out and reported.
local function placePeaks(folder: Folder)
	local counts = {}
	for k, peak in WorldMap.Peaks do
		local name = string.format("%s%02d", peak.model, k)
		if not dryRound(peak.x, peak.z, WorldMap.PeakVersion.half * peak.scale) then
			table.insert(problems, name .. ": water under its footprint, left out (move it in WorldMap.Peaks)")
			continue
		end
		if place(peak.model, name, peak.x, peak.z, math.rad(peak.yaw), Vector3.one * peak.scale, folder, "Peak") then
			counts[peak.model] = (counts[peak.model] or 0) + 1
		end
	end
	local parts = {}
	for model, n in counts do
		table.insert(parts, n .. " " .. model)
	end
	table.sort(parts)
	table.insert(report, string.format("peaks: %s of %d", table.concat(parts, ", "), #WorldMap.Peaks))
end

-- ---------------------------------------------------------------- waterlines
-- Every waterline on the map, found on the terrain (rivers and lakes alike): beach stones along it
-- where the shore is sand, and a low rock outcrop wherever a bank climbs OUTCROP_RISE within
-- OUTCROP_PROBE of the water (user, 2026-12-06: river shores, stones and outcrops approved).
local function shoreOut(edge: Vector3): Vector3?
	local sum = Vector3.zero
	for k = 0, 15 do
		local a = 2 * math.pi * k / 16
		local d = Vector3.new(math.cos(a), 0, math.sin(a))
		local hit = hitAt(edge.X + d.X * SHORE_RADIUS, edge.Z + d.Z * SHORE_RADIUS)
		if hit and hit.Material ~= Enum.Material.Water then
			sum += d
		end
	end
	return if sum.Magnitude > 0.5 then sum.Unit else nil
end

local function placeWaterlines(stoneFolder: Folder, cliffFolder: Folder)
	local west, north = WorldMap.CENTRE_X - WorldMap.SIZE / 2, WorldMap.CENTRE_Z - WorldMap.SIZE / 2
	local shores = {}
	for x = west + SCAN_STEP / 2, west + WorldMap.SIZE, SCAN_STEP do
		for z = north + SCAN_STEP / 2, north + WorldMap.SIZE, SCAN_STEP do
			local hit = hitAt(x, z)
			if not (hit and hit.Material == Enum.Material.Water) then
				continue
			end
			for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
				local side = hitAt(x + d[1] * SCAN_STEP, z + d[2] * SCAN_STEP)
				if side and side.Material ~= Enum.Material.Water then
					for t = 2, SCAN_STEP, 2 do -- the first dry ground from the water out
						local h = hitAt(x + d[1] * t, z + d[2] * t)
						if h and h.Material ~= Enum.Material.Water then
							table.insert(shores, { edge = h.Position, material = h.Material })
							break
						end
					end
					break
				end
			end
		end
		task.wait()
	end
	local stoneCells, outcrops = {}, {}
	local stones, rocks, townShores = 0, 0, 0
	-- a fixed shuffle, so a re-run lays the same stones
	for i = #shores, 2, -1 do
		local j = rng:NextInteger(1, i)
		shores[i], shores[j] = shores[j], shores[i]
	end
	for n, shore in shores do
		local edge = shore.edge
		local out = shoreOut(edge)
		if not out then
			continue
		end
		if TownGround.near(edge.X, edge.Z, TOWN_CLEAR, WorldMap.Towns) then
			townShores += 1
			continue
		end
		local probe = groundAt(edge.X + out.X * OUTCROP_PROBE, edge.Z + out.Z * OUTCROP_PROBE)
		local clear = true
		for _, o in outcrops do
			if (o - edge).Magnitude < OUTCROP_SPACING then
				clear = false
				break
			end
		end
		if probe and probe - edge.Y >= OUTCROP_RISE and clear then
			table.insert(outcrops, edge)
			local at = edge + out * OUTCROP_SET -- the cliff line up the bank; its sand runs down to the water
			if place("CliffWallLow", string.format("Outcrop%04d", n), at.X, at.Z, math.atan2(out.X, out.Z),
				Vector3.new(1, rng:NextNumber(0.9, 1.15), 1), cliffFolder, "Cliff") then
				rocks += 1
			end
			continue
		end
		if shore.material ~= Enum.Material.Sand then
			continue -- a rocky or grassy bank: no stones
		end
		local cell = string.format("%d:%d", edge.X // STONE_EVERY, edge.Z // STONE_EVERY)
		if stoneCells[cell] or rng:NextNumber() > STONE_CHANCE then
			stoneCells[cell] = true
			continue
		end
		stoneCells[cell] = true
		local spot = edge + out * rng:NextNumber(STONE_OUT.Min, STONE_OUT.Max)
		if place("BeachStones", string.format("Stones%04d", n), spot.X, spot.Z, rng:NextNumber(0, 2 * math.pi),
			Vector3.one * rng:NextNumber(STONE_SCALE.Min, STONE_SCALE.Max), stoneFolder, "BeachStones") then
			stones += 1
		end
		if n % 200 == 0 then
			task.wait()
		end
	end
	table.insert(report, string.format("waterlines: %d shore points (%d by towns, kept clear), %d stone clusters, %d rock outcrops",
		#shores, townShores, stones, rocks))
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
placeCliffs(folders.Cliffs)
task.wait()
placePeaks(folders.Peaks)
task.wait()
placeWaterlines(folders.BeachStones, folders.Cliffs)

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
if MAP_REGION then
	table.insert(report, 1, string.format("region %s: %d pieces past its margin left out", MAP_REGION, outsideRegion))
end
return string.format("Workspace.Landforms: %s%s%d left out for buildings%sproblems (%d):%s%s", table.concat(report, "; "), NL,
	leftOut, NL, #problems, NL, table.concat(problems, NL))
