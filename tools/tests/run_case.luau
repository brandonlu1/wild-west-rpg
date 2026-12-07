--[[
	run_case: runs one dev/Tests/Cases module under Lune, outside Studio, for
	cases that need no running game (plain rules; simple Instances work too).
	`game:GetService` maps ReplicatedStorage and ServerScriptService to src/;
	Players, Workspace and RunService are stand-ins. Same t.test / t.expect as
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
			return RunService -- Shared/Movement reads it at load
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

-- Lune 0.10.5's CFrame.lookAt and CFrame.new(eye, target) flip the look's z
-- off the axes (toward -z they face +z), so shared code that builds frames
-- with them would be tested mirrored. This CFrame builds them from axes,
-- the way Roblox does; everything else is Lune's.
local function lookAt(at: any, target: any, up: any?): any
	local look = (target - at).Unit
	local right = look:Cross(up or roblox.Vector3.yAxis)
	if right.Magnitude < 1e-6 then -- looking straight along `up`: any right angle will do
		right = look:Cross(roblox.Vector3.zAxis)
	end
	right = right.Unit
	return roblox.CFrame.fromMatrix(at, right, right:Cross(look))
end
local HarnessCFrame = setmetatable({
	lookAt = lookAt,
	new = function(...)
		local a, b = ...
		if select("#", ...) == 2 and typeof(a) == "Vector3" and typeof(b) == "Vector3" then
			return lookAt(a, b)
		end
		return roblox.CFrame.new(...)
	end,
}, { __index = roblox.CFrame })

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
		CFrame = HarnessCFrame,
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
