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
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local RobloxCFrame = require("./RobloxCFrame") -- Lune mirrors lookAt; this is Roblox's
local SourceTree = require("./SourceTree")
local task = require("@lune/task")

local caseName = process.args[1]
assert(caseName, "usage: lune run tools/tests/run_case.luau <case name>")
local root = "."

local SERVICES = {
	ReplicatedStorage = root .. "/src/ReplicatedStorage",
	ServerScriptService = root .. "/src/ServerScriptService",
}

local tree = SourceTree.index(root, { "src", "dev" })
local proxyFor = tree.proxyFor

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
-- Cases run without frames: Heartbeat takes connections and never fires.
local silentSignal = {
	Connect = function()
		return { Connected = true, Disconnect = function() end }
	end,
}
local RunService = {
	IsStudio = function() return true end,
	IsServer = function() return true end,
	IsClient = function() return false end,
	Heartbeat = silentSignal,
}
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

local Enum = SourceTree.stableEnum(roblox.Enum)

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

local loadModule = SourceTree.loader(tree, function(path, require)
	return {
		script = proxyFor(path),
		require = require,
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
end)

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
