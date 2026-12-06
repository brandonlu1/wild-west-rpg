--[[
	check_landform_ground.luau: checks every placed kit piece (Workspace.Landforms: mesas, cliffs,
	peaks) against the terrain (Studio, Edit). Reads every tile's mesh and, for each vertex built to
	sit at or under the piece's ground
	line, how far it is above the terrain at its spot. Anything above shows as a flat underside in
	the air (user, 2026-12-06: "rocks with flat bottoms but the bottom isn't the ground").

	Independent of place_landforms.luau's placement maths: it reads the placed parts, not the plan.
	Returns "OK" or "FLOATING", a line per kind, and a line per piece that floats.
]]

local AssetService = game:GetService("AssetService")

local terrainOnly = RaycastParams.new()
terrainOnly.FilterType = Enum.RaycastFilterType.Include
terrainOnly.FilterDescendantsInstances = { workspace.Terrain }

local meshes = {}
local function meshOf(meshId: string)
	if not meshes[meshId] then
		local mesh = AssetService:CreateEditableMeshAsync(Content.fromUri(meshId))
		local positions, lo, hi = {}, Vector3.one * math.huge, -Vector3.one * math.huge
		for _, id in mesh:GetVertices() do
			local p = mesh:GetPosition(id)
			table.insert(positions, p)
			lo, hi = lo:Min(p), hi:Max(p)
		end
		mesh:Destroy()
		meshes[meshId] = { positions = positions, centre = (lo + hi) / 2, span = hi - lo }
	end
	return meshes[meshId]
end

local root = workspace:FindFirstChild("Landforms")
assert(root, "no Workspace.Landforms: run place_landforms.luau first")
local lines, floating = {}, 0
for _, folder in root:GetChildren() do
local pieces, worstOfKind = 0, -math.huge
for _, model in folder:GetChildren() do
	local groundLine = model:GetPivot().Position.Y
	local buried, above, worst, misses = 0, 0, -math.huge, 0
	for _, part in model:GetChildren() do
		local m = meshOf(part.MeshId)
		local toPart = part.Size / m.span
		for _, p in m.positions do
			local world = part.CFrame:PointToWorldSpace((p - m.centre) * toPart)
			if world.Y <= groundLine then
				buried += 1
				local hit = workspace:Raycast(Vector3.new(world.X, 2000, world.Z), Vector3.new(0, -4000, 0), terrainOnly)
				if hit then
					local over = world.Y - hit.Position.Y
					worst = math.max(worst, over)
					if over > 0 then
						above += 1
					end
				else
					misses += 1
				end
			end
		end
		task.wait()
	end
	floating += above + misses
	pieces += 1
	worstOfKind = math.max(worstOfKind, worst)
	if above + misses > 0 then
		table.insert(lines, string.format("  %s: %d of %d buried verts above the terrain, %d over none, highest %.1f studs", model.Name,
			above, buried, misses, worst))
	end
end
table.insert(lines, string.format("%s: %d pieces, highest buried vertex %.1f studs from the terrain", folder.Name, pieces, worstOfKind))
end
table.sort(lines)
local NL = string.char(10)
return (if floating == 0 then "OK" else "FLOATING") .. NL .. table.concat(lines, NL)
