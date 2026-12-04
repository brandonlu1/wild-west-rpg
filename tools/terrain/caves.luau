--[[
	caves.luau: carves the caves in Shared/Tables/WorldMap (Caves) into the
	built terrain and hangs lanterns along them (Studio, Edit). Run it after
	territory.luau: a terrain rebuild fills the caves in again. It never
	yields, so an outside driver can run it in one call.

	User, 2026-12-04: "build a cave entrance, players will be able to go into
	the cave to mine for ores and stuff".

	Per cave: the floor height is read at its mouth (outside the cliff); the
	tunnel is a chain of air balls along the path, low on a flat dirt floor
	laid under them; a chamber is a ring of balls round its middle, wide and
	low, on the same floor; side branches like the tunnel. Lanterns (a post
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

-- a tunnel from a to b: balls whose bottoms dip under the floor, then the floor laid flat under them
local function tunnel(a, b, floorY)
	local from = Vector3.new(a.x, floorY + a.rise, a.z)
	local to = Vector3.new(b.x, floorY + b.rise, b.z)
	local length = (to - from).Magnitude
	local steps = math.max(1, math.ceil(length / STEP))
	for i = 0, steps do
		local t = i / steps
		local r = a.radius + (b.radius - a.radius) * t
		local at = from:Lerp(to, t)
		Terrain:FillBall(at + Vector3.new(0, r * 0.55, 0), r, AIR)
	end
	local r = math.max(a.radius, b.radius)
	local mid = (from + to) / 2
	local thick = r * 0.5 + 3
	local frame = CFrame.lookAt(mid, to + Vector3.new(0, 0, 0.001)) * CFrame.new(0, -thick / 2, 0)
	Terrain:FillBlock(frame, Vector3.new(r * 1.9, thick, length + r), FLOOR)
end

local function chamber(c, floorY)
	local floorC = floorY + c.rise
	local rb = c.height * 0.6 -- ball radius: the room is about this tall over the floor
	local ring = math.max(c.radius - rb * 0.7, 0)
	Terrain:FillBall(Vector3.new(c.x, floorC + rb * 0.55, c.z), rb, AIR)
	for _, dist in { ring, ring * 0.5 } do
		if dist > rb * 0.4 then
			local count = math.ceil(2 * math.pi * dist / (rb * 0.8))
			for k = 1, count do
				local angle = 2 * math.pi * k / count
				Terrain:FillBall(Vector3.new(c.x + math.cos(angle) * dist, floorC + rb * 0.55, c.z + math.sin(angle) * dist), rb, AIR)
			end
		end
	end
	local thick = rb * 0.5 + 3
	Terrain:FillCylinder(CFrame.new(c.x, floorC - thick / 2, c.z), thick, c.radius + rb * 0.3, FLOOR)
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
for key, cave in WorldMap.Caves do
	local floorY = surfaceAt(cave.mouth.x, cave.mouth.z) - 0.5
	local old = root:FindFirstChild(key)
	if old then
		old:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = key
	folder:SetAttribute("Floor", floorY)
	local lanterns = Instance.new("Folder")
	lanterns.Name = "Lanterns"
	lanterns.Parent = folder

	local walked, side = 0, 1
	local function walk(path)
		for i = 1, #path - 1 do
			local a, b = path[i], path[i + 1]
			tunnel(a, b, floorY)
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
	walk(cave.path)
	for _, branch in cave.branches do
		walk(branch)
	end
	for _, c in cave.chambers do
		chamber(c, floorY)
		for k = 1, 3 do
			local angle = 2 * math.pi * k / 3 + 0.5
			lantern(lanterns, Vector3.new(c.x + math.cos(angle) * c.radius * 0.7, floorY + c.rise, c.z + math.sin(angle) * c.radius * 0.7))
		end
	end
	folder.Parent = root
	table.insert(report, string.format("%s: floor %.1f, %d lanterns", key, floorY, #lanterns:GetChildren() // 2))
end
return "caves carved: " .. table.concat(report, "; ")
