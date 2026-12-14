--[[
	sample_terrain: a top-down sample of the whole territory for the map picture
	(draw_map.py), made by running the game's own terrain generator offline.

	  lune run tools/map/sample_terrain.luau -- <tree> <out dir>

	<tree> is a checkout whose tools/terrain/territory.luau built the saved
	place (today the unmerged terrain branch, origin/worktree-terrain-textures;
	"." once it merges). Writes heights.bin, materials.bin and info.json into
	<out dir>. Takes a few minutes.
]]
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local SAMPLES = 1536 -- a side
local ZONE_STEP_DEGREES = 2

local tree, out = process.args[1], process.args[2]
assert(tree and out, "usage: lune run tools/map/sample_terrain.luau -- <tree> <out dir>")

local materials = {}
local Material = setmetatable({}, {
	__index = function(_, name)
		materials[name] = materials[name] or { Name = name }
		return materials[name]
	end,
})

local modules = {}
local function module(name)
	local m = { Name = name }
	function m:Clone()
		return { source = self }
	end
	return m
end
local Shared = {
	Tables = { WorldMap = module("WorldMap"), DemoStations = module("DemoStations") },
	Util = { TownGround = module("TownGround") },
}

local workspaceStub = {
	Terrain = {},
	GetAttribute = function()
		return nil
	end,
	FindFirstChildWhichIsA = function()
		return nil
	end,
}
local env
local function load(path, source)
	return luau.load(source or fs.readFile(path), { debugName = path, environment = env })()
end
env = {
	_G = { TerritoryNoYield = true },
	Enum = { Material = Material },
	Color3 = roblox.Color3,
	Vector3 = roblox.Vector3,
	CFrame = roblox.CFrame,
	Instance = {
		new = function()
			return { Destroy = function() end }
		end,
	},
	workspace = workspaceStub,
	game = {
		GetService = function(_, name)
			return if name == "ReplicatedStorage" then { Shared = Shared } else {}
		end,
	},
	require = function(x)
		local target = x.source or x
		return assert(modules[target.Name], "not loaded: " .. tostring(target.Name))
	end,
}
for _, name in { "math", "table", "string", "os", "assert", "error", "ipairs", "pairs", "pcall", "select", "tonumber", "tostring", "type", "print", "setmetatable", "getmetatable", "next", "unpack", "typeof", "buffer" } do
	env[name] = getfenv()[name]
end

modules.WorldMap = load(`{tree}/src/ReplicatedStorage/Shared/Tables/WorldMap.luau`)
modules.TownGround = load(`{tree}/src/ReplicatedStorage/Shared/Util/TownGround.luau`)
modules.DemoStations = {} -- demo arena pads are not part of the map picture

-- territory.luau is a Studio script: keep its surface rules, drop the steps that build in Studio.
local territory = `{tree}/tools/terrain/territory.luau`
local source = fs.readFile(territory)
local function marker(text)
	return assert(string.find(source, text, 1, true), `{territory}: marker '{text}' moved, update this tool`)
end
local cut = marker("if _G.TerritoryBiomes then")
local props = marker("local CollectionService = game:GetService")
local preview = marker("local B64 = ")
source = string.sub(source, 1, props - 1) .. string.sub(source, preview, cut - 1) .. [[
return function(n)
	local step = SIZE / n
	local heights = buffer.create(n * n * 2)
	local mats = buffer.create(n * n)
	local names, index = {}, {}
	local tile = 32
	for tj = 0, n / tile - 1 do
		for ti = 0, n / tile - 1 do
			local x0, z0 = X0 + ti * tile * step, Z0 + tj * tile * step
			local x1, z1 = x0 + tile * step, z0 + tile * step
			F = cullFor(x0 - 8, z0 - 8, x1 + 8, z1 + 8)
			F.routing = true -- model mesas show raised, as they stand in the game
			local rivers, lakes = chunkRivers(x0, z0, x1, z1), chunkLakes(x0, z0, x1, z1)
			for j = 0, tile - 1 do
				for i = 0, tile - 1 do
					local h, mat, W = surfaceAt(x0 + (i + 0.5) * step, z0 + (j + 0.5) * step, rivers, lakes)
					local y = if W and W > h then W else h
					local k = (tj * tile + j) * n + ti * tile + i
					buffer.writei16(heights, k * 2, math.clamp(math.floor(y * 8 + 0.5), -32768, 32767))
					local id = index[mat.Name]
					if not id then
						table.insert(names, mat.Name)
						id = #names - 1
						index[mat.Name] = id
					end
					buffer.writeu8(mats, k, id)
				end
			end
		end
		print("row", tj + 1, "of", n / tile)
	end
	local rivers = {}
	for _, r in RIVERS do
		table.insert(rivers, { name = r.name, pts = r.pts, hw = r.hw })
	end
	return heights, mats, names, { x0 = X0, z0 = Z0, size = SIZE, n = n, rivers = rivers, roads = ROADS }
end
]]

local heights, mats, names, info = load(territory, source)(SAMPLES)
local WorldMap = modules.WorldMap
info.materials = names
info.peaks = {}
for i, peak in WorldMap.Peaks do
	info.peaks[i] = peak
end
-- the Dead Man's Zone's wandering border, traced outward from its middle
local zone = WorldMap.DeadMansZone
info.zoneEdge = {}
for degrees = 0, 359, ZONE_STEP_DEGREES do
	local dx, dz = math.cos(math.rad(degrees)), math.sin(math.rad(degrees))
	local inside, outside = 0, WorldMap.SIZE / 2
	for _ = 1, 30 do
		local middle = (inside + outside) / 2
		if WorldMap.deadMansDepth(zone.x + dx * middle, zone.z + dz * middle) < 1 then
			inside = middle
		else
			outside = middle
		end
	end
	table.insert(info.zoneEdge, { zone.x + dx * inside, zone.z + dz * inside })
end

fs.writeDir(out)
fs.writeFile(`{out}/heights.bin`, heights)
fs.writeFile(`{out}/materials.bin`, mats)
fs.writeFile(`{out}/info.json`, serde.encode("json", info))
print(`sampled {SAMPLES} x {SAMPLES} into {out}`)
