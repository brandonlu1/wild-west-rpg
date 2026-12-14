--[[
	SourceTree: loads the game's modules from the repo under Lune, for the
	test runners (run_case, creature_traces).

	  SourceTree.index(root, { "src", "dev" })  every file and folder under them
	  tree:proxyFor(path)        a stand-in for the Instance at `path`: script,
	                             script.Parent.X, FindFirstChild / WaitForChild
	  SourceTree.loader(tree, makeEnv, preloaded?)
	                             a module loader with its own cache: makeEnv(path,
	                             require) gives each module's globals; preloaded
	                             [path] = value stands in for that module
	  SourceTree.stableEnum(roblox.Enum)
	                             Enum with one EnumItem per item, as in Roblox
]]
local fs = require("@lune/fs")
local luau = require("@lune/luau")

local SourceTree = {}

export type Tree = {
	fileOf: (path: string) -> string?,
	exists: (path: string) -> boolean,
	proxyFor: (path: string) -> any,
}

local function parentOf(path: string): string?
	return string.match(path, "^(.*)/[^/]+$")
end

-- fs yields, and metamethods can't: index every file and folder up front.
function SourceTree.index(root: string, top: { string }): Tree
	local files, dirs = {}, {}
	local function walk(dir: string)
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
	for _, name in top do
		walk(root .. "/" .. name)
	end

	local function fileOf(path: string): string?
		if files[path .. ".luau"] then
			return path .. ".luau"
		elseif files[path .. "/init.luau"] then
			return path .. "/init.luau"
		end
		return nil
	end

	local function exists(path: string): boolean
		return dirs[path] or fileOf(path) ~= nil
	end

	local function proxyFor(path: string): any
		local name = string.match(path, "([^/]+)$")
		return setmetatable({}, {
			__index = function(_, key)
				if key == "Parent" then
					return proxyFor(parentOf(path) :: string)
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

	return { fileOf = fileOf, exists = exists, proxyFor = proxyFor }
end

function SourceTree.loader(tree: Tree, makeEnv: (path: string, require: (any) -> any) -> { [string]: any }, preloaded: { [string]: any }?)
	local cache = table.clone(preloaded or {})
	local load

	local function req(target: any): any
		if type(target) == "table" and target.__path then
			return load(target.__path)
		end
		error("harness require: not a module proxy: " .. tostring(target))
	end

	function load(path: string): any
		if cache[path] ~= nil then
			return cache[path]
		end
		local file = tree.fileOf(path) or error("no module at " .. path)
		local env = makeEnv(path, req)
		local chunk = luau.load(fs.readFile(file), { debugName = file, environment = env })
		local result = chunk()
		cache[path] = result
		return result
	end

	return load
end

-- Lune makes a new EnumItem on every lookup, but Roblox has one of each and
-- code keys tables by them (Movement's state sets): hand out one per item.
function SourceTree.stableEnum(realEnum: any): any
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
	return setmetatable({}, {
		__index = function(_, name)
			enumTypes[name] = enumTypes[name] or stableEnumType(realEnum[name])
			return enumTypes[name]
		end,
	})
end

return SourceTree
