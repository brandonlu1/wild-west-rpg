--[[
	caves.luau: carves the caves in Shared/Tables/WorldMap (Caves) into the
	built terrain and hangs lanterns along them (Studio, Edit). Run it after
	territory.luau: a terrain rebuild fills the caves in again. It never
	yields, so an outside driver can run it in one call.

	User, 2026-12-04: "build a cave entrance, players will be able to go into
	the cave to mine for ores and stuff".

	A cave with carved = false is skipped (its mesa stays solid).

	Per cave: the floor height is read at its mouth (outside the cliff); the
	tunnel is a chain of air balls along the path, low on a flat dirt floor
	laid under them; a chamber is a ring of balls round its middle, wide and
	low, on the same floor; side branches like the tunnel. A sandstone shell
	ROOF studs thick goes round all of it but the open approach first. Lanterns (a post
	and a warm light; plain parts until the art exists) stand every
	LANTERN_EVERY studs along the way and round each chamber, in
	Workspace.Caves.<key>.Lanterns. The ore veins are the Mining service's,
	which reads the same WorldMap; the floor height is left on the cave's
	folder as attribute Floor for it.

	Returns a one-line report.
]]

local Terrain = workspace.Terrain
local LANTERN_EVERY = 34 -- studs along a tunnel
local STEP = 3 -- studs between the balls of a tunnel
local FLOOR = Enum.Material.Ground
local AIR = Enum.Material.Air
local SHELL = Enum.Material.Sandstone -- the rock kept round the cave
local ROOF = 8 -- studs of shell round every tunnel and room
local LANTERN_LIGHT = Color3.fromRGB(255, 184, 110)

-- Studio caches require() per session; a clone reads an edited WorldMap fresh
local function freshRequire(module)
	local sandbox = Instance.new("Folder")
	sandbox.Name = "CavesSandbox"
	local copy = module:Clone()
	copy.Parent = sandbox
	sandbox.Parent = game:GetService("ServerStorage")
	local ok, result = pcall(require, copy)
	sandbox:Destroy()
	assert(ok, result)
	return result
end
local WorldMap = freshRequire(game:GetService("ReplicatedStorage").Shared.Tables.WorldMap)

local onlyTerrain = RaycastParams.new()
onlyTerrain.FilterType = Enum.RaycastFilterType.Include
onlyTerrain.FilterDescendantsInstances = { Terrain }

local function surfaceAt(x, z)
	local hit = workspace:Raycast(Vector3.new(x, 2000, z), Vector3.new(0, -4000, 0), onlyTerrain)
	assert(hit, string.format("no ground at %.0f, %.0f", x, z))
	return hit.Position.Y
end

-- The cave's floor: the lowest ground from the mouth out along the way in,
-- so a mouth that lands on the talus still opens at the mesa's foot.
local MOUTH_REACH = 80 -- studs out from the mouth searched for the foot
local function floorOf(cave)
	local a, b = cave.path[2], cave.path[1]
	local out = Vector3.new(b.x - a.x, 0, b.z - a.z).Unit
	local lowest = math.huge
	for d = 0, MOUTH_REACH, 8 do
		lowest = math.min(lowest, surfaceAt(cave.mouth.x + out.X * d, cave.mouth.z + out.Z * d))
	end
	return lowest
end

-- The cave is collected as balls of air (with a rock shell round all but the
-- open approach) and floors, then written in passes: shells, air, floors. A
-- mesa's lower tiers can be thinner than a room is tall; the shell keeps a
-- roof over every room (seen 2026-12-04: rooms broke through to daylight).
local function tunnelShape(a, b, floorY, shape, roofed)
	local from = Vector3.new(a.x, floorY + a.rise, a.z)
	local to = Vector3.new(b.x, floorY + b.rise, b.z)
	local length = (to - from).Magnitude
	local steps = math.max(1, math.ceil(length / STEP))
	for i = 0, steps do
		local t = i / steps
		local r = a.radius + (b.radius - a.radius) * t
		table.insert(shape.air, { at = from:Lerp(to, t) + Vector3.new(0, r * 0.55, 0), r = r, roofed = roofed })
	end
	local r = math.max(a.radius, b.radius)
	local thick = r * 0.5 + 3
	local frame = CFrame.lookAt((from + to) / 2, to + Vector3.new(0, 0, 0.001)) * CFrame.new(0, -thick / 2, 0)
	table.insert(shape.floors, function()
		Terrain:FillBlock(frame, Vector3.new(r * 1.9, thick, length + r), FLOOR)
	end)
end

local function chamberShape(c, floorY, shape)
	local floorC = floorY + c.rise
	local rb = c.height * 0.6 -- ball radius: the room is about this tall over the floor
	local ring = math.max(c.radius - rb * 0.7, 0)
	table.insert(shape.air, { at = Vector3.new(c.x, floorC + rb * 0.55, c.z), r = rb, roofed = true })
	for _, dist in { ring, ring * 0.5 } do
		if dist > rb * 0.4 then
			local count = math.ceil(2 * math.pi * dist / (rb * 0.8))
			for k = 1, count do
				local angle = 2 * math.pi * k / count
				table.insert(shape.air, { at = Vector3.new(c.x + math.cos(angle) * dist, floorC + rb * 0.55, c.z + math.sin(angle) * dist), r = rb, roofed = true })
			end
		end
	end
	local thick = rb * 0.5 + 3
	table.insert(shape.floors, function()
		Terrain:FillCylinder(CFrame.new(c.x, floorC - thick / 2, c.z), thick, c.radius + rb * 0.3, FLOOR)
	end)
end

local function carve(shape)
	for _, ball in shape.air do
		if ball.roofed then
			Terrain:FillBall(ball.at, ball.r + ROOF, SHELL)
		end
	end
	for _, ball in shape.air do
		Terrain:FillBall(ball.at, ball.r, AIR)
	end
	for _, lay in shape.floors do
		lay()
	end
end

local function lantern(folder, at)
	local post = Instance.new("Part")
	post.Name = "LanternPost"
	post.Anchored = true
	post.Size = Vector3.new(0.6, 7, 0.6)
	post.Color = Color3.fromRGB(92, 64, 42)
	post.Material = Enum.Material.Wood
	post.CFrame = CFrame.new(at + Vector3.new(0, 3.5, 0))
	post.Parent = folder
	local lamp = Instance.new("Part")
	lamp.Name = "Lantern"
	lamp.Anchored = true
	lamp.CanCollide = false
	lamp.Size = Vector3.new(1.1, 1.4, 1.1)
	lamp.Color = LANTERN_LIGHT
	lamp.Material = Enum.Material.Neon
	lamp.CFrame = CFrame.new(at + Vector3.new(0, 7.6, 0))
	lamp.Parent = folder
	local light = Instance.new("PointLight")
	light.Color = LANTERN_LIGHT
	light.Range = 26
	light.Brightness = 1.4
	light.Shadows = true
	light.Parent = lamp
end

-- a spot near a tunnel's wall, on its floor
local function besideWall(a, b, floorY, side)
	local dir = Vector3.new(b.x - a.x, 0, b.z - a.z)
	if dir.Magnitude < 1e-3 then
		return nil
	end
	local across = Vector3.new(-dir.Unit.Z, 0, dir.Unit.X) * side
	return Vector3.new(a.x, floorY + a.rise, a.z) + across * (a.radius * 0.62)
end

local root = workspace:FindFirstChild("Caves") or Instance.new("Folder")
root.Name = "Caves"
root.Parent = workspace
local report = {}
local mapRegion = workspace:GetAttribute("MapRegion") -- the region this place is (WorldMap.Regions); nil: the whole map
for key, cave in WorldMap.Caves do
	local old = root:FindFirstChild(key)
	if old then
		old:Destroy()
	end
	if mapRegion and WorldMap.outsideRegion(mapRegion, cave.mouth.x, cave.mouth.z) > WorldMap.REGION_MARGIN then
		table.insert(report, key .. ": outside the region")
		continue
	end
	if not cave.carved then
		table.insert(report, key .. ": not carved (WorldMap.Caves." .. key .. ".carved)")
		continue
	end
	local mesa = WorldMap.Mesas[key]
	assert(not (mesa and mesa.model), key .. "'s mesa is a model: a carved cave needs a voxel mesa")
	local floorY = floorOf(cave) - 0.5
	local folder = Instance.new("Folder")
	folder.Name = key
	folder:SetAttribute("Floor", floorY)
	local lanterns = Instance.new("Folder")
	lanterns.Name = "Lanterns"
	lanterns.Parent = folder

	local shape = { air = {}, floors = {} }
	local walked, side = 0, 1
	local function walk(path, open)
		for i = 1, #path - 1 do
			local a, b = path[i], path[i + 1]
			tunnelShape(a, b, floorY, shape, not (open and i == 1)) -- the approach to the mouth has no shell
			walked += math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
			if walked >= LANTERN_EVERY then
				walked = 0
				local spot = besideWall(a, b, floorY, side)
				if spot then
					lantern(lanterns, spot)
					side = -side
				end
			end
		end
	end
	walk(cave.path, true)
	for _, branch in cave.branches do
		walk(branch, false)
	end
	for _, c in cave.chambers do
		chamberShape(c, floorY, shape)
		for k = 1, 3 do
			local angle = 2 * math.pi * k / 3 + 0.5
			lantern(lanterns, Vector3.new(c.x + math.cos(angle) * c.radius * 0.7, floorY + c.rise, c.z + math.sin(angle) * c.radius * 0.7))
		end
	end
	carve(shape)
	folder.Parent = root
	table.insert(report, string.format("%s: floor %.1f, %d lanterns", key, floorY, #lanterns:GetChildren() // 2))
end
return "caves carved: " .. table.concat(report, "; ")
