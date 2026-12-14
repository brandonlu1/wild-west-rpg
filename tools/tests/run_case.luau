--[[
	run_case: runs one dev/Tests/Cases module under Lune, outside Studio, for
	cases that need no running game (plain rules; simple Instances work too).
	`game:GetService` maps ReplicatedStorage and ServerScriptService to src/;
	Players, Workspace, RunService, ProximityPromptService, PolicyService (empty:
	a case gives it its method) and CollectionService (AddTag, HasTag, GetTagged)
	are stand-ins. Same t.test / t.expect as
	dev/Tests/RunUnitTest (both use dev/Tests/Expect), so a case passes here
	and in Studio alike.

	From the repo root, with Lune 0.10.5 (github.com/lune-org/lune releases):
	  lune run tools/tests/run_case.luau Experience_Test
	Exit code 0 when every test passes.
]]
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local RobloxCFrame = require("./RobloxCFrame") -- Lune mirrors lookAt; this is Roblox's
local task = require("@lune/task")

local caseName = process.args[1]
assert(caseName, "usage: lune run tools/tests/run_case.luau <case name>")
local root = "."

local SERVICES = {
	ReplicatedStorage = root .. "/src/ReplicatedStorage",
	ServerScriptService = root .. "/src/ServerScriptService",
}

local cache = {}

-- fs yields, and metamethods can't: index every file and folder up front.
local files, dirs = {}, {}
local function walk(dir)
	dirs[dir] = true
	for _, name in fs.readDir(dir) do
		local full = dir .. "/" .. name
		if fs.isDir(full) then
			walk(full)
		else
			files[full] = true
		end
	end
end
walk(root .. "/src")
walk(root .. "/dev")

local function fileOf(path)
	if files[path .. ".luau"] then
		return path .. ".luau"
	elseif files[path .. "/init.luau"] then
		return path .. "/init.luau"
	end
	return nil
end

local function exists(path)
	return dirs[path] or fileOf(path) ~= nil
end

local function parentOf(path)
	return string.match(path, "^(.*)/[^/]+$")
end

local loadModule

local function proxyFor(path)
	local proxy = {}
	local name = string.match(path, "([^/]+)$")
	return setmetatable(proxy, {
		__index = function(_, key)
			if key == "Parent" then
				return proxyFor(parentOf(path))
			elseif key == "Name" then
				return name
			elseif key == "FindFirstChild" or key == "WaitForChild" then
				return function(_, child)
					local p = path .. "/" .. child
					return if exists(p) then proxyFor(p) else nil
				end
			elseif key == "__path" then
				return path
			end
			local p = path .. "/" .. key
			if not exists(p) then
				error("no " .. p, 2)
			end
			return proxyFor(p)
		end,
	})
end

local Players = { PlayerRemoving = { Connect = function() end } }
local Workspace = roblox.Instance.new("Folder")
-- Tags live here only; a case adds them with AddTag and code reads them with GetTagged.
local tagged = {}
local CollectionService = {
	AddTag = function(_, instance, tag)
		tagged[tag] = tagged[tag] or {}
		table.insert(tagged[tag], instance)
	end,
	GetTagged = function(_, tag)
		return table.clone(tagged[tag] or {})
	end,
	HasTag = function(_, instance, tag)
		return table.find(tagged[tag] or {}, instance) ~= nil
	end,
}
local ProximityPromptService = { PromptTriggered = { Connect = function() end } }
local PolicyService = {}
local guids = 0
local HttpService = {
	GenerateGUID = function()
		guids += 1
		return `guid-{guids}`
	end,
}
local RunService = { IsStudio = function() return true end, IsServer = function() return true end, IsClient = function() return false end }
local game = {
	GetService = function(_, name)
		if SERVICES[name] then
			return proxyFor(SERVICES[name])
		elseif name == "Players" then
			return Players
		elseif name == "Workspace" then
			return Workspace
		elseif name == "CollectionService" then
			return CollectionService
		elseif name == "ProximityPromptService" then
			return ProximityPromptService
		elseif name == "PolicyService" then
			return PolicyService
		elseif name == "HttpService" then
			return HttpService
		elseif name == "RunService" then
			return RunService -- Shared/Movement reads it at load
		end
		error("harness has no service " .. name)
	end,
}

-- Lune makes a new EnumItem on every lookup, but Roblox has one of each and
-- code keys tables by them (Movement's state sets): hand out one per item.
local function stableEnumType(real)
	local items = {}
	return setmetatable({}, {
		__index = function(_, key)
			local item = items[key]
			if item ~= nil then
				return item
			end
			item = real[key]
			if type(item) == "function" then
				return function(_, ...)
					return item(real, ...)
				end
			end
			items[key] = item
			return item
		end,
	})
end
local enumTypes = {}
local Enum = setmetatable({}, {
	__index = function(_, name)
		enumTypes[name] = enumTypes[name] or stableEnumType(roblox.Enum[name])
		return enumTypes[name]
	end,
})

-- Lune has no Random. Unseeded only: a seeded caller mustn't quietly get other numbers.
local Random = {
	new = function(seed)
		assert(seed == nil, "harness Random: seeded generators aren't stood in for")
		return {
			NextNumber = function(_, low, high)
				low, high = low or 0, high or 1
				return low + math.random() * (high - low)
			end,
			NextInteger = function(_, low, high)
				return math.random(low, high)
			end,
		}
	end,
}

local function req(target)
	if type(target) == "table" and target.__path then
		return loadModule(target.__path)
	end
	error("harness require: not a module proxy: " .. tostring(target))
end

loadModule = function(path)
	if cache[path] ~= nil then
		return cache[path]
	end
	local file = fileOf(path) or error("no module at " .. path)
	local env = {
		script = proxyFor(path),
		require = req,
		game = game,
		workspace = Workspace,
		Instance = roblox.Instance,
		Vector3 = roblox.Vector3,
		Vector2 = roblox.Vector2,
		UDim2 = roblox.UDim2,
		UDim = roblox.UDim,
		Rect = roblox.Rect,
		CFrame = RobloxCFrame,
		Color3 = roblox.Color3,
		Enum = Enum,
		task = task,
		Random = Random,
		warn = function(...) print("[warn]", ...) end,
	}
	local chunk = luau.load(fs.readFile(file), { debugName = file, environment = env })
	local result = chunk()
	cache[path] = result
	return result
end

local expect = loadModule(root .. "/dev/Tests/Expect")

local passed, failed = 0, 0
local t = { expect = expect }
function t.test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed += 1
		print("[PASS] " .. caseName .. " > " .. name)
	else
		failed += 1
		print("[FAIL] " .. caseName .. " > " .. name .. " | " .. tostring(err))
	end
end

local caseFn = loadModule(root .. "/dev/Tests/Cases/" .. caseName)
caseFn(t)
print(string.format("%s: %d passed, %d failed", caseName, passed, failed))
process.exit(if failed == 0 then 0 else 1)
