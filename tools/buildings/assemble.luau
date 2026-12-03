--[[
	Dustwater building assembler. Run in Studio (Edit, command bar or MCP) after inserting an uploaded
	building glb from art/buildings. Not part of the game: it reads the [tags] that rbx_export.py puts in
	each mesh name.

	Set before running:
		SRC      the inserted model (anywhere in Workspace)
		BUILDING "Gunsmith" | "Saloon" | "Bank" | "Jail" | "GeneralStore" | "Tailor" | "Saddlery" | "Hotel" | "House" | "Barn"
		         | "Forge" | "Chapel" | "Depot" | "Halt" | "Track" | "Train"
		PLACE    CFrame: where the kit's (0, 0, 0) goes and which way the building faces. Kit (x, y, z)
		         lands at PLACE * (x, z, -y), so an unturned front faces +Z. Main Street's are in
		         Shared/Tables/TownGrid.luau (TownGrid.PLACE[BUILDING]). A Vector3 means CFrame.new(it).
		TEXTURES the inserted DustwaterTextures model: TexAtlas (trim, posts, letters) and one Tex<Name> per
		         tiling texture (TexSidingSaloon, TexPlankDeck, TexTinRoof, TexStucco, ...)

	Tags: [precise|box|hull|none  <look>], <look> = atlas, glass, neon or a tiling texture's name in lower case;
	[collider], [colliderR], [probe], [grid], [ref].

	Flat export: walls, floors, decks and roofs are a few flat faces with tiling textures. Walls do not collide
	themselves (role none); their invisible box colliders do.
]]

local CollectionService = game:GetService("CollectionService")

local REF0, REF1 = Vector3.new(0, 0.5, 60), Vector3.new(200, 0.5, 60) -- kit (0,-60,0.5) and (200,-60,0.5) in Roblox axes
local FIDELITY = {
	precise = Enum.CollisionFidelity.PreciseConvexDecomposition,
	box = Enum.CollisionFidelity.Box,
	hull = Enum.CollisionFidelity.Hull,
	none = Enum.CollisionFidelity.Box,
}

local function parse(name: string): (string, { string })
	local base, tag = string.match(name, "^(.-) %[(.-)%]$")
	if not base then
		return name, {}
	end
	return base, string.split(tag, " ")
end

return function(SRC: Instance, BUILDING: string, PLACE: CFrame | Vector3, TEXTURES: Instance)
	local report = { building = BUILDING }

	-- 1. the texture sets from the carrier
	local looks = {}
	for _, d in TEXTURES:GetDescendants() do
		if d:IsA("MeshPart") then
			local sa = d:FindFirstChildWhichIsA("SurfaceAppearance")
			local key = string.lower(string.gsub(string.match(d.Name, "^Tex(%a+)") or "", "%s", ""))
			if sa and key ~= "" then
				looks[key] = sa
			end
		end
	end
	assert(looks.atlas, "texture carrier is missing TexAtlas")

	-- 2. undo the importer's move and turn with the two markers
	local parts, refs = {}, {}
	for _, d in SRC:GetDescendants() do
		if d:IsA("MeshPart") then
			local base, tag = parse(d.Name)
			if tag[1] == "ref" then
				refs[base] = d
			end
			table.insert(parts, d)
		end
	end
	local r0, r1 = refs[BUILDING .. "_Ref0"], refs[BUILDING .. "_Ref1"]
	assert(r0 and r1, "reference markers not found")
	local d = r1.Position - r0.Position
	report.markerSpan = math.round(d.Magnitude * 100) / 100 -- must be 200 (else the importer scaled it)
	assert(math.abs(d.Magnitude - 200) < 0.05 and math.abs(d.Y) < 0.05, "importer scaled or tilted the model")
	local yaw = math.atan2(-d.Z, d.X) -- the importer's turn about Y
	local A = CFrame.new(r0.Position) * CFrame.Angles(0, yaw, 0) * CFrame.new(-REF0)
	local at = if typeof(PLACE) == "Vector3" then CFrame.new(PLACE) else PLACE
	local place = at * A:Inverse()

	-- 3. the building model and its folders
	local town = workspace:FindFirstChild("Dustwater") or Instance.new("Model")
	town.Name = "Dustwater"
	town.Parent = workspace
	local old = town:FindFirstChild(BUILDING)
	if old then
		old:Destroy()
	end
	local model = Instance.new("Model")
	model.Name = BUILDING
	local colliders = Instance.new("Folder")
	colliders.Name = "Colliders"
	colliders.Parent = model
	local grid = Instance.new("Folder")
	grid.Name = "FurnitureGrid"
	grid.Parent = model

	local probes = {}
	local counts = { precise = 0, box = 0, hull = 0, none = 0, glass = 0, collider = 0, probe = 0, grid = 0 }
	for _, p in parts do
		local base, tag = parse(p.Name)
		local cf = place * p.CFrame
		local kind = tag[1]
		if kind == "ref" then
			p:Destroy()
		elseif kind == "collider" then
			local c = Instance.new("Part")
			c.Name = base
			c.Size = p.Size
			c.CFrame = cf
			c.Anchored = true
			c.Transparency = 1
			c.CanCollide = true
			c.CanTouch = false
			c.CastShadow = false
			c.Material = Enum.Material.WoodPlanks
			c.Parent = colliders
			p:Destroy()
			counts.collider += 1
		elseif kind == "colliderR" then
			p.Name = base
			p.CFrame = cf
			p.Anchored = true
			p.Transparency = 1
			p.CollisionFidelity = Enum.CollisionFidelity.Hull
			p.CanCollide = true
			p.CanTouch = false
			p.CastShadow = false
			p.Material = Enum.Material.WoodPlanks
			p.Parent = colliders
			counts.collider += 1
		elseif kind == "probe" then
			local c = Instance.new("Part")
			c.Name = base
			c.Size = p.Size
			c.CFrame = cf
			c.Anchored = true
			c.Transparency = 1
			c.CanCollide = false
			c.CanQuery = false
			table.insert(probes, c)
			p:Destroy()
			counts.probe += 1
		elseif kind == "grid" then
			p.Name = base
			p.CFrame = cf
			p.Anchored = true
			p.Transparency = 1
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			p.CastShadow = false
			p.Color = Color3.fromRGB(255, 70, 160)
			p.Material = Enum.Material.Neon
			p:SetAttribute("Tile", 4)
			p:SetAttribute("Cols", math.floor(p.Size.X / 4 + 0.01))
			p:SetAttribute("Rows", math.floor(p.Size.Z / 4 + 0.01))
			p:SetAttribute("Floor", string.match(base, "_Grid(%w+)$")) -- Room1, StallL1: digits too
			CollectionService:AddTag(p, "FurnitureGrid")
			p.Parent = grid
			counts.grid += 1
		else
			local role, look = kind or "precise", tag[2] or "atlas"
			p.Name = base
			p.CFrame = cf
			p.Anchored = true
			p.CanTouch = false
			p.CollisionFidelity = FIDELITY[role] or Enum.CollisionFidelity.Box
			p.CanCollide = role ~= "none"
			for _, sa in p:GetChildren() do
				if sa:IsA("SurfaceAppearance") then
					sa:Destroy()
				end
			end
			if look == "glass" then
				-- plain see-through: the Glass material adds a refraction pass, costly with many windows
				p.Material = Enum.Material.SmoothPlastic
				p.Color = Color3.fromRGB(58, 66, 70)
				p.Transparency = 0.5
				p.Reflectance = 0.15
				p.CastShadow = false
				counts.glass += 1
			elseif look == "neon" then
				-- the forge fire: glows on its own
				p.Material = Enum.Material.Neon
				p.Color = Color3.fromRGB(255, 110, 30)
				p.CastShadow = false
				counts.neon = (counts.neon or 0) + 1
			else
				assert(looks[look], "texture carrier has no Tex set for " .. look)
				looks[look]:Clone().Parent = p
				p.Color = Color3.new(1, 1, 1)
				p.Material = Enum.Material.Wood
				counts[role] = (counts[role] or 0) + 1
			end
			p.Parent = model
		end
	end
	model.Parent = town
	SRC:Destroy()

	-- 4. every doorway and the stairwell must be clear of anything solid
	local params = OverlapParams.new()
	params.RespectCanCollide = true
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { model }
	local blocked = {}
	for _, probe in probes do
		probe.Parent = workspace
		local hits = workspace:GetPartsInPart(probe, params)
		if #hits > 0 then
			local names = {}
			for _, h in hits do
				table.insert(names, h.Name)
			end
			table.insert(blocked, probe.Name .. ": " .. table.concat(names, ", "))
		end
		probe:Destroy()
	end
	report.counts = counts
	report.blockedDoorways = blocked
	return report
end
