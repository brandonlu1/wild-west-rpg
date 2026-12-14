--[[
	creature_traces: runs the server's creature services on a fake engine
	(FakeWorld) through scripted fights (CreatureScenarios) and compares what
	each creature did, frame by frame, with the trace saved in
	tools/tests/golden/<scenario>.trace. A refactor that changes no behaviour
	leaves every trace the same.

	From the repo root, with Lune 0.10.5:
	  lune run tools/tests/creature_traces.luau             every scenario
	  lune run tools/tests/creature_traces.luau canines     one scenario
	  lune run tools/tests/creature_traces.luau --update    rewrite the saved traces
	Exit code 0 when every trace matches. Only `--update` when the behaviour
	change is meant (a mismatch shows the first differing frame).

	Real modules: the creature services, the shared creature system, Scheduler and
	Entities. Stand-ins (each call goes in the trace): DamageChain,
	StatusEffects, PlayerHitboxes and Shared/Net. Any other service a creature
	needs fails loudly here: add a stand-in or load it real.
]]
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local FakeWorld = require("./FakeWorld")
local RobloxCFrame = require("./RobloxCFrame")
local Scenarios = require("./CreatureScenarios")
local SourceTree = require("./SourceTree")

local ROOT = "."
local GOLDEN = ROOT .. "/tools/tests/golden"
local SERVICES_DIR = ROOT .. "/src/ServerScriptService/Server/Services"
local NET = ROOT .. "/src/ReplicatedStorage/Shared/Net"
-- Services loaded for real (where to find each); every other one is a stand-in.
local REAL_FOLDERS = { "Npc", "Groups" }
local REAL_EXTRA = { Entities = "Core/Entities", Scheduler = "Core/Scheduler" }

local update = table.find(process.args, "--update") ~= nil
local only = nil
for _, arg in process.args do
	if string.sub(arg, 1, 2) ~= "--" then
		only = arg
	end
end

local tree = SourceTree.index(ROOT, { "src" })
local Enum = SourceTree.stableEnum(roblox.Enum)

local function servicePath(name: string): string?
	if REAL_EXTRA[name] then
		return SERVICES_DIR .. "/" .. REAL_EXTRA[name]
	end
	for _, folder in REAL_FOLDERS do
		local path = `{SERVICES_DIR}/{folder}/{name}`
		if tree.fileOf(path) then
			return path
		end
	end
	return nil
end

-- A stand-in whose every call goes in the trace as `<name>.<fn> args`;
-- `answers` gives a function's return value where the caller needs one.
local function recorder(world, name: string, answers: { [string]: (...any) -> ...any }?)
	return setmetatable({}, {
		__index = function(_, fn)
			return function(...)
				local parts = {}
				for i = 1, select("#", ...) do
					table.insert(parts, world.format((select(i, ...))))
				end
				world.event(`{name}.{fn} {table.concat(parts, " ")}`)
				local answer = answers and answers[fn]
				if answer then
					return answer(...)
				end
				return nil
			end
		end,
	})
end

local function standIns(world)
	return {
		DamageChain = recorder(world, "DamageChain"),
		StatusEffects = recorder(world, "StatusEffects"),
		PlayerHitboxes = setmetatable({
			characters = function()
				return {}
			end,
		}, {
			__index = function(_, key)
				error("creature_traces: PlayerHitboxes." .. tostring(key) .. " has no stand-in", 2)
			end,
		}),
	}
end

local function boot(world, wanted: { string })
	local game
	local load = SourceTree.loader(tree, function(path, require)
		return {
			script = tree.proxyFor(path),
			require = require,
			game = game,
			workspace = world.Workspace,
			Instance = world.Instance,
			Vector3 = roblox.Vector3,
			Vector2 = roblox.Vector2,
			CFrame = RobloxCFrame,
			Color3 = roblox.Color3,
			BrickColor = roblox.BrickColor,
			NumberRange = roblox.NumberRange,
			NumberSequence = roblox.NumberSequence,
			ColorSequence = roblox.ColorSequence,
			Enum = Enum,
			RaycastParams = world.globals.RaycastParams,
			Random = world.globals.Random,
			task = world.globals.task,
			time = world.globals.time,
			tick = world.globals.tick,
			warn = function(...)
				world.event("warn " .. table.concat(table.pack(...) :: any, " "))
			end,
		}
	end, { [NET] = recorder(world, "Net") })

	game = {
		GetService = function(_, name)
			if name == "ReplicatedStorage" then
				return tree.proxyFor(ROOT .. "/src/ReplicatedStorage")
			elseif name == "ServerScriptService" then
				return tree.proxyFor(ROOT .. "/src/ServerScriptService")
			end
			return world.services[name] or error("creature_traces: no stand-in for service " .. name, 2)
		end,
	}

	-- As Shared/Util/Loader: every Needs first, init in that order, then start.
	local registry = standIns(world)
	local order = {}
	local function add(name: string)
		if registry[name] ~= nil then
			return
		end
		local path = servicePath(name) or error("creature_traces: no stand-in for service " .. name)
		local mod = load(path)
		registry[name] = mod
		for _, need in mod.Needs or {} do
			add(need)
		end
		table.insert(order, name)
	end
	for _, name in wanted do
		add(name)
	end
	for _, name in order do
		if registry[name].init then
			registry[name].init(registry)
		end
	end
	for _, name in order do
		if registry[name].start then
			world.globals.task.spawn(registry[name].start)
		end
	end
	return registry, load
end

local function run(scenario): string
	local world = FakeWorld.new(Enum)
	local registry, load = boot(world, scenario.services)
	world.settle()
	scenario.run(world, registry, load)
	return world.trace()
end

-- The first line that differs, with its neighbours.
local function firstDifference(want: string, got: string): string
	local a, b = string.split(want, "\n"), string.split(got, "\n")
	for i = 1, math.max(#a, #b) do
		if a[i] ~= b[i] then
			local lines = { `line {i}:` }
			for j = math.max(1, i - 3), i - 1 do
				table.insert(lines, "    " .. (a[j] or ""))
			end
			table.insert(lines, "  - " .. (a[i] or "<end>"))
			table.insert(lines, "  + " .. (b[i] or "<end>"))
			return table.concat(lines, "\n")
		end
	end
	return "(same)"
end

if not fs.isDir(GOLDEN) then
	fs.writeDir(GOLDEN)
end

local failed = 0
local ran = 0
for _, scenario in Scenarios do
	if only and scenario.name ~= only then
		continue
	end
	ran += 1
	local file = `{GOLDEN}/{scenario.name}.trace`
	local ok, result = pcall(run, scenario)
	if not ok then
		failed += 1
		print(`[FAIL] {scenario.name} | {result}`)
	elseif update then
		fs.writeFile(file, result)
		print(`[SAVED] {scenario.name} ({#string.split(result, "\n") - 1} lines)`)
	elseif not fs.isFile(file) then
		failed += 1
		print(`[FAIL] {scenario.name} | no saved trace: run with --update on behaviour you trust`)
	else
		local want = fs.readFile(file)
		if want == result then
			print(`[PASS] {scenario.name}`)
		else
			failed += 1
			fs.writeFile(file .. ".got", result)
			print(`[FAIL] {scenario.name} | trace changed (written to {file}.got)\n{firstDifference(want, result)}`)
		end
	end
end
assert(ran > 0, "creature_traces: no scenario named " .. tostring(only))
print(string.format("creature_traces: %d run, %d failed", ran, failed))
process.exit(if failed == 0 then 0 else 1)
