--[[
	run_case: runs one dev/Tests/Cases module under Lune, outside Studio, for
	cases that need no running game (plain rules; simple Instances work too).
	`game:GetService` maps ReplicatedStorage and ServerScriptService to src/;
	Players, Workspace and RunService are stand-ins. Same t.test / t.expect as
	dev/Tests/RunUnitTest, so a case passes here and in Studio alike.

	From the repo root, with Lune 0.10.5 (github.com/lune-org/lune releases):
	  lune run tools/tests/run_case.luau Experience_Test
	Exit code 0 when every test passes.
]]
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local task = require("@lune/task")

local caseName = process.args[1]
assert(caseName, "usage: lune run tools/tests/run_case.luau <case name>")
local root = "."

local SERVICES = {
	ReplicatedStorage = root .. "/src/ReplicatedStorage",
	ServerScriptService = root .. "/src/ServerScriptService",
}

local cache = {}
local proxyFor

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

local function childPath(path, name)
	return path .. "/" .. name -- an init.luau module's children sit in its own folder
end

local loadModule

proxyFor = function(path)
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
					local p = childPath(path, child)
					return if exists(p) then proxyFor(p) else nil
				end
			elseif key == "__path" then
				return path
			end
			local p = childPath(path, key)
			if not exists(p) then
				error("no " .. p, 2)
			end
			return proxyFor(p)
		end,
	})
end

local Players = { PlayerRemoving = { Connect = function() end }, PlayerAdded = { Connect = function() end } }
local Workspace = roblox.Instance.new("Folder")
local RunService = { IsStudio = function() return true end, IsServer = function() return true end, IsClient = function() return false end }
local game = {
	GetService = function(_, name)
		if SERVICES[name] then
			return proxyFor(SERVICES[name])
		elseif name == "Players" then
			return Players
		elseif name == "Workspace" then
			return Workspace
		elseif name == "RunService" then
			return RunService
		end
		error("harness has no service " .. name)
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
		CFrame = roblox.CFrame,
		Color3 = roblox.Color3,
		Enum = roblox.Enum,
		task = task,
		warn = function(...) print("[warn]", ...) end,
	}
	local chunk = luau.load(fs.readFile(file), { debugName = file, environment = env })
	local result = chunk()
	cache[path] = result
	return result
end

-- The same t API as dev/Tests/RunUnitTest.
local expect = {}
local function fmt(v) return if type(v) == "string" then string.format("%q", v) else tostring(v) end
function expect.equal(a, e) if a ~= e then error(string.format("expected %s, got %s", fmt(e), fmt(a)), 2) end end
function expect.truthy(v) if not v then error("expected truthy, got " .. fmt(v), 2) end end
function expect.falsy(v) if v then error("expected falsy, got " .. fmt(v), 2) end end
function expect.near(a, e, tol)
	tol = tol or 1e-6
	if type(a) ~= "number" or math.abs(a - e) > tol then error(string.format("expected %s within %s of %s", fmt(a), fmt(tol), fmt(e)), 2) end
end
function expect.throws(fn) local ok, err = pcall(fn) if ok then error("expected the function to throw", 2) end return err end
function expect.deepEqual(a, b)
	local function eq(x, y)
		if x == y then return true end
		if type(x) ~= "table" or type(y) ~= "table" then return false end
		for k, v in pairs(x) do if not eq(v, y[k]) then return false end end
		for k in pairs(y) do if x[k] == nil then return false end end
		return true
	end
	if not eq(a, b) then error("tables are not deeply equal", 2) end
end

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
