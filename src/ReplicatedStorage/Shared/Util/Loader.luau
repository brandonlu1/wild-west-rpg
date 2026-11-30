--!strict
--[[
	Loader

	Starts every service (server) or controller (client) in one folder tree.

	A ModuleScript counts when its parent is a Folder. ModuleScripts inside
	another ModuleScript are that module's private parts and are left alone.

	Each module may define:
	  Needs = { "OtherName", ... }   initialised after these
	  init(registry)                  wire up and create state; must not yield
	  start()                         begin work; runs after every init, each in its own thread

	registry maps each module's name to its table, so a module reaches another
	with registry.Entities. Names must be unique across the whole tree.
]]

local Loader = {}

export type Registry = { [string]: any }

local function findModules(root: Instance): { ModuleScript }
	local found = {}
	for _, item in root:GetDescendants() do
		if item:IsA("ModuleScript") and item.Parent and item.Parent:IsA("Folder") then
			table.insert(found, item)
		end
	end
	table.sort(found, function(a, b)
		return a.Name < b.Name
	end)
	return found
end

-- Returns the module names so each comes after everything it Needs.
local function orderByNeeds(registry: Registry, label: string): { string }
	local order: { string } = {}
	local state: { [string]: string } = {} -- "visiting" or "done"

	local function visit(name: string, path: { string })
		if state[name] == "done" then
			return
		end
		if state[name] == "visiting" then
			error(`[{label}] Needs loop: {table.concat(path, " -> ")} -> {name}`, 0)
		end
		local mod = registry[name]
		if mod == nil then
			error(`[{label}] {path[#path]} needs {name}, which does not exist`, 0)
		end
		state[name] = "visiting"
		table.insert(path, name)
		for _, need in mod.Needs or {} do
			visit(need, path)
		end
		table.remove(path)
		state[name] = "done"
		table.insert(order, name)
	end

	local names = {}
	for name in registry do
		table.insert(names, name)
	end
	table.sort(names)
	for _, name in names do
		visit(name, {})
	end
	return order
end

function Loader.run(root: Instance, label: string): Registry
	local registry: Registry = {}

	for _, moduleScript in findModules(root) do
		local name = moduleScript.Name
		if registry[name] ~= nil then
			error(`[{label}] two modules are named {name}`, 0)
		end
		local ok, result = pcall(require, moduleScript)
		if not ok then
			error(`[{label}] {moduleScript:GetFullName()} failed to load: {result}`, 0)
		end
		if type(result) ~= "table" then
			error(`[{label}] {moduleScript:GetFullName()} must return a table`, 0)
		end
		registry[name] = result
	end

	local order = orderByNeeds(registry, label)

	for _, name in order do
		local init = registry[name].init
		if init then
			local ok, err = pcall(init, registry)
			if not ok then
				error(`[{label}] {name}.init failed: {err}`, 0)
			end
		end
	end

	for _, name in order do
		local start = registry[name].start
		if start then
			task.spawn(start)
		end
	end

	return registry
end

return Loader
