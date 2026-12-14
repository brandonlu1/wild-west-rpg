--[[
	FakeWorld: a small, deterministic stand-in for the Roblox engine, so the
	server's creature services run under Lune (creature_traces boots them on
	one per scenario).

	What it fakes, and how simply:
	  - Instances: plain tables with properties, attributes, children, IsA and
	    the methods the creature services call. Constraints do nothing but an
	    enabled AlignOrientation sets its root's heading and an enabled
	    LinearVelocity pushes its root.
	  - Humanoids walk straight at WalkSpeed to their MoveTo point (or along
	    Move), on flat ground at height 0. Nothing falls, nothing collides.
	  - A virtual clock (GetServerTimeNow and time()), a task library on that
	    clock, and a Random per module seeded from the module's path, so a
	    module's draws don't shift when another module draws more.

	The trace: per frame, sorted, the events the stand-ins report (damage,
	status effects, remotes), each MoveTo to a new point, every attribute and
	watched property whose value changed since it was last written to the
	trace, and every SAMPLE_EVERY frames each creature's position and heading. Two runs of
	the same scenario give the same text exactly when the AI behaved alike.
]]
local roblox = require("@lune/roblox")
local CFrame = require("./RobloxCFrame")

local Vector3 = roblox.Vector3

local FakeWorld = {}

local START = 1000 -- the clock's first reading (a creature's timers start from it)
local SAMPLE_EVERY = 15 -- frames between position samples (4 a second)
local PLAYER_ROOT_Y = 3 -- a player's root above the ground
local ARRIVE = 0.05 -- studs from its MoveTo point a walker stops

-- Each class's parent class, for IsA.
local BASES = {
	Instance = nil,
	PVInstance = "Instance",
	Model = "PVInstance",
	Workspace = "Model",
	BasePart = "PVInstance",
	Part = "BasePart",
	MeshPart = "BasePart",
	Terrain = "BasePart",
	Constraint = "Instance",
	LinearVelocity = "Constraint",
	AlignOrientation = "Constraint",
	WeldConstraint = "Instance",
	Weld = "Instance",
	Motor6D = "Instance",
	Folder = "Instance",
	Humanoid = "Instance",
	Animator = "Instance",
	Attachment = "Instance",
	Players = "Instance",
	Player = "Instance",
	HumanoidDescription = "Instance",
	ObjectValue = "Instance",
	Decal = "Instance",
	Accessory = "Instance",
	SpecialMesh = "Instance",
	SurfaceAppearance = "Instance",
}

-- Properties whose changes go into the trace (attributes always do).
local WATCHED = {
	WalkSpeed = true,
	Anchored = true,
	CanCollide = true,
	CanQuery = true,
	Transparency = true,
	Enabled = true,
	AutoRotate = true,
	VectorVelocity = true,
	CFrame = true,
	Jump = true,
}

local EVENTS = {
	AncestryChanged = true,
	Destroying = true,
	ChildAdded = true,
	ChildRemoved = true,
	Died = true,
	PlayerAdded = true,
	PlayerRemoving = true,
	CharacterAdded = true,
	Heartbeat = true,
	Stepped = true,
	Touched = true,
}

local function isA(class: string?, want: string): boolean
	while class do
		if class == want then
			return true
		end
		class = BASES[class]
	end
	return false
end

local function newSignal()
	local handlers = {}
	local signal = {}
	function signal.Connect(_, fn)
		local entry = { fn = fn }
		table.insert(handlers, entry)
		return {
			Connected = true,
			Disconnect = function(connection)
				connection.Connected = false
				local index = table.find(handlers, entry)
				if index then
					table.remove(handlers, index)
				end
			end,
		}
	end
	signal.Once = signal.Connect
	function signal.Fire(_, ...)
		for _, entry in table.clone(handlers) do
			entry.fn(...)
		end
	end
	function signal.Wait()
		error("FakeWorld: signal:Wait isn't stood in for")
	end
	return signal
end

local function yawOf(cf): number
	local look = cf.LookVector
	return math.atan2(-look.X, -look.Z)
end

local function hashString(text: string): number
	local h = 2166136261
	for i = 1, #text do
		h = bit32.bxor(h, string.byte(text, i))
		h = (h * 16777619) % 4294967296
	end
	return h
end

function FakeWorld.new(Enum: any)
	local world = {}
	world.now = START
	world.frame = 0

	local data = setmetatable({}, { __mode = "k" }) -- [instance] = its state
	local made = {} -- every instance, in the order made
	local humanoids = {} -- every Humanoid, in the order made
	local dirty = {} -- [instance] = true: written since the last flush
	local written = {} -- [instance] = { [key] = text last put in the trace }
	local labels = {} -- [instance] = its name in the trace
	local events = {} -- this frame's event lines
	local lines = {} -- the whole trace
	local flushHooks = {} -- run at each flush (stubs that trace their own state)
	local actions = {} -- scenario steps: { at, seq, fn }
	local scheduled = {} -- waiting threads: { at, seq, thread, args }
	local seq = 0
	local players = {} -- fake Player objects, in order
	local Instance -- the constructor (set below)

	local function nextSeq(): number
		seq += 1
		return seq
	end

	-- Values in the trace ----------------------------------------------------

	local function number(v: number): string
		if v == math.huge then
			return "inf"
		elseif v == -math.huge then
			return "-inf"
		elseif v ~= v then
			return "nan"
		end
		local text = string.format("%.2f", v)
		return if text == "-0.00" then "0.00" else text
	end

	local labelOf

	local function format(v: any): string
		local kind = typeof(v)
		if kind == "number" then
			return number(v)
		elseif kind == "Vector3" then
			return `({number(v.X)},{number(v.Y)},{number(v.Z)})`
		elseif kind == "CFrame" then
			local p = v.Position
			return `({number(p.X)},{number(p.Y)},{number(p.Z)})@{number(yawOf(v))}`
		elseif kind == "table" and data[v] then
			return labelOf(v)
		elseif kind == "table" then
			local parts = {}
			for key, value in v do
				table.insert(parts, tostring(key) .. "=" .. format(value))
			end
			table.sort(parts)
			return "{" .. table.concat(parts, " ") .. "}"
		end
		return tostring(v)
	end
	world.format = format

	-- "Parent/Name", and "#n" for the nth made of that path: the same in
	-- every run however the frame's writes are ordered.
	local function pathOf(instance): string
		local s = data[instance]
		local parent = s.Parent
		if parent == nil or parent == world.Workspace then
			return s.Name
		end
		return data[parent].Name .. "/" .. s.Name
	end

	function labelOf(instance): string
		local label = labels[instance]
		if label == nil then
			local path = pathOf(instance)
			local rank = 0
			for _, other in made do
				if pathOf(other) == path then
					rank += 1
				end
				if other == instance then
					break
				end
			end
			label = if rank == 1 then path else `{path}#{rank}`
			labels[instance] = label
		end
		return label
	end

	function world.event(text: string)
		table.insert(events, text)
	end

	-- Instances ----------------------------------------------------------------

	local Meta = {}
	local methods = {} -- [class] = { [name] = fn }

	local function state(self)
		return data[self] or error("FakeWorld: not a fake instance", 3)
	end

	local function markDirty(self)
		dirty[self] = true
	end

	local function isDescendantOf(self, ancestor): boolean
		local parent = state(self).Parent
		while parent do
			if parent == ancestor then
				return true
			end
			parent = data[parent].Parent
		end
		return false
	end

	local function setParent(self, parent)
		local s = state(self)
		if s.destroyed and parent ~= nil then
			error("FakeWorld: the Parent of a destroyed " .. s.Name .. " is locked", 3)
		end
		if s.Parent == parent then
			return
		end
		if s.Parent then
			local siblings = data[s.Parent].children
			local index = table.find(siblings, self)
			if index then
				table.remove(siblings, index)
			end
		end
		s.Parent = parent
		if parent then
			table.insert(state(parent).children, self)
		end
		markDirty(self)
	end

	local function descendants(self, list)
		for _, child in state(self).children do
			table.insert(list, child)
			descendants(child, list)
		end
		return list
	end

	local function find(self, test, recursive: boolean?)
		for _, child in state(self).children do
			if test(child) then
				return child
			end
		end
		if recursive then
			for _, child in state(self).children do
				local found = find(child, test, true)
				if found then
					return found
				end
			end
		end
		return nil
	end

	methods.Instance = {
		SetAttribute = function(self, name: string, value: any)
			state(self).attributes[name] = value
			markDirty(self)
		end,
		GetAttribute = function(self, name: string)
			return state(self).attributes[name]
		end,
		GetAttributes = function(self)
			return table.clone(state(self).attributes)
		end,
		FindFirstChild = function(self, name: string, recursive: boolean?)
			return find(self, function(child)
				return data[child].Name == name
			end, recursive)
		end,
		FindFirstChildOfClass = function(self, class: string)
			return find(self, function(child)
				return data[child].ClassName == class
			end)
		end,
		FindFirstChildWhichIsA = function(self, class: string, recursive: boolean?)
			return find(self, function(child)
				return isA(data[child].ClassName, class)
			end, recursive)
		end,
		FindFirstAncestorOfClass = function(self, class: string)
			local parent = state(self).Parent
			while parent and data[parent].ClassName ~= class do
				parent = data[parent].Parent
			end
			return parent
		end,
		WaitForChild = function(self, name: string)
			return (self :: any):FindFirstChild(name)
		end,
		GetChildren = function(self)
			return table.clone(state(self).children)
		end,
		GetDescendants = function(self)
			return descendants(self, {})
		end,
		IsA = function(self, class: string)
			return isA(state(self).ClassName, class)
		end,
		IsDescendantOf = isDescendantOf,
		Destroy = function(self)
			for _, child in table.clone(state(self).children) do
				(child :: any):Destroy()
			end
			setParent(self, nil)
			state(self).destroyed = true
		end,
		ClearAllChildren = function(self)
			for _, child in table.clone(state(self).children) do
				(child :: any):Destroy()
			end
		end,
		GetAttributeChangedSignal = function()
			return newSignal()
		end,
		GetPropertyChangedSignal = function()
			return newSignal()
		end,
	}

	local function pivotOf(self)
		local s = state(self)
		if isA(s.ClassName, "BasePart") then
			return (self :: any).CFrame
		end
		local primary = s.props.PrimaryPart
		if primary then
			return primary.CFrame
		end
		return s.props.WorldPivot or CFrame.new()
	end

	methods.PVInstance = {
		GetPivot = pivotOf,
		PivotTo = function(self, target)
			local s = state(self)
			if isA(s.ClassName, "BasePart") then
				(self :: any).CFrame = target
				return
			end
			local move = target * pivotOf(self):Inverse()
			for _, item in descendants(self, {}) do
				if isA(data[item].ClassName, "BasePart") then
					(item :: any).CFrame = move * (item :: any).CFrame
				end
			end
			if s.props.PrimaryPart == nil then
				s.props.WorldPivot = target
			end
		end,
	}

	methods.BasePart = {
		SetNetworkOwner = function() end,
		GetNetworkOwner = function()
			return nil
		end,
	}

	methods.Humanoid = {
		MoveTo = function(self, point: Vector3)
			local s = state(self)
			s.props.WalkToPoint = point
			s.walking = true
			s.moveDirection = nil
			-- (told the same point again: the walk goes on as it was)
			local text = format(point)
			if text ~= s.lastMoveTo then
				s.lastMoveTo = text
				world.event(`moveTo {labelOf(s.Parent or self)} {text}`)
			end
		end,
		Move = function(self, direction: Vector3)
			local s = state(self)
			s.walking = false
			s.moveDirection = direction
			s.lastMoveTo = nil
			world.event(`move {labelOf(s.Parent or self)} {format(direction)}`)
		end,
		ChangeState = function(self, humanoidState)
			world.event(`changeState {labelOf(state(self).Parent or self)} {tostring(humanoidState)}`)
		end,
		SetStateEnabled = function() end,
		GetStateEnabled = function()
			return true
		end,
		GetState = function()
			return Enum.HumanoidStateType.Running
		end,
		ApplyDescription = function() end,
	}

	methods.Animator = {
		LoadAnimation = function()
			local track = { Length = 1, IsPlaying = false, TimePosition = 0, Speed = 1, Looped = false }
			function track.Play(t)
				t.IsPlaying = true
			end
			function track.Stop(t)
				t.IsPlaying = false
			end
			function track.AdjustSpeed(t, speed)
				t.Speed = speed
			end
			function track.AdjustWeight() end
			function track.GetMarkerReachedSignal()
				return newSignal()
			end
			track.Stopped = newSignal()
			return track
		end,
		GetPlayingAnimationTracks = function()
			return {}
		end,
	}

	local DEFAULTS = {
		BasePart = {
			CFrame = CFrame.new(),
			Size = Vector3.new(4, 1, 2),
			Anchored = false,
			CanCollide = true,
			CanQuery = true,
			CanTouch = true,
			Transparency = 0,
			Massless = false,
			AssemblyLinearVelocity = Vector3.zero,
			AssemblyAngularVelocity = Vector3.zero,
		},
		Humanoid = {
			WalkSpeed = 16,
			HipHeight = 0,
			Health = 100,
			MaxHealth = 100,
			WalkToPoint = Vector3.zero,
			AutoRotate = true,
			Jump = false,
			FloorMaterial = Enum.Material.Sand,
			MoveDirection = Vector3.zero,
		},
		Constraint = { Enabled = true },
		LinearVelocity = { VectorVelocity = Vector3.zero, MaxAxesForce = Vector3.zero },
		AlignOrientation = { CFrame = CFrame.new() },
		Decal = { Transparency = 0 },
		Model = { WorldPivot = CFrame.new() },
		Instance = {},
	}

	local function lookup(tableByClass, class: string?, key: string)
		while class do
			local entries = tableByClass[class]
			if entries and entries[key] ~= nil then
				return entries[key]
			end
			class = BASES[class]
		end
		return nil
	end

	Meta.__index = function(self, key)
		local s = data[self]
		local method = lookup(methods, s.ClassName, key)
		if method ~= nil then
			return method
		end
		if key == "Parent" then
			return s.Parent
		elseif key == "Name" then
			return s.Name
		elseif key == "ClassName" then
			return s.ClassName
		elseif key == "Position" and isA(s.ClassName, "BasePart") then
			return (self :: any).CFrame.Position
		elseif key == "RootPart" and s.ClassName == "Humanoid" then
			return s.Parent and (s.Parent :: any):FindFirstChild("HumanoidRootPart")
		end
		local value = s.props[key]
		if value ~= nil then
			return value
		end
		if EVENTS[key] then
			s.signals[key] = s.signals[key] or newSignal()
			return s.signals[key]
		end
		local default = lookup(DEFAULTS, s.ClassName, key)
		if default ~= nil then
			return default
		end
		return (self :: any):FindFirstChild(key)
	end

	Meta.__newindex = function(self, key, value)
		local s = data[self]
		if key == "Parent" then
			setParent(self, value)
			return
		elseif key == "Name" then
			s.Name = value
			return
		elseif key == "Position" and isA(s.ClassName, "BasePart") then
			local cf = (self :: any).CFrame
			s.props.CFrame = CFrame.new(value) * cf.Rotation
		else
			s.props[key] = value
		end
		if WATCHED[key] or key == "Position" then
			markDirty(self)
		end
	end

	Meta.__tostring = function(self)
		return data[self].Name
	end

	local function new(class: string, parent: any?)
		if not BASES[class] and class ~= "Instance" then
			error("FakeWorld: no stand-in for class " .. tostring(class), 2)
		end
		local self = setmetatable({}, Meta)
		data[self] = {
			ClassName = class,
			Name = class,
			Parent = nil,
			children = {},
			props = {},
			attributes = {},
			signals = {},
		}
		table.insert(made, self)
		if class == "Humanoid" then
			table.insert(humanoids, self)
		end
		if parent then
			setParent(self, parent)
		end
		return self
	end
	Instance = { new = new }
	world.Instance = Instance

	-- Services -------------------------------------------------------------------

	local Workspace = new("Workspace")
	data[Workspace].Name = "Workspace"
	local Terrain = new("Terrain", Workspace)
	data[Terrain].Name = "Terrain"
	data[Workspace].props.Gravity = 196.2
	data[Workspace].props.AuthorityMode = Enum.AuthorityMode.Server
	methods.Workspace = {
		GetServerTimeNow = function()
			return world.now
		end,
		-- Flat ground at height 0, nothing else in the way.
		Raycast = function(_, origin: Vector3, direction: Vector3)
			if direction.Y >= 0 or origin.Y < 0 then
				return nil
			end
			local share = -origin.Y / direction.Y
			if share > 1 then
				return nil
			end
			local position = origin + direction * share
			return {
				Position = position,
				Normal = Vector3.yAxis,
				Instance = Terrain,
				Material = Enum.Material.Sand,
				Distance = direction.Magnitude * share,
			}
		end,
	}
	world.Workspace = Workspace

	local PlayersService = new("Players")
	data[PlayersService].Name = "Players"
	methods.Players = {
		GetPlayers = function()
			local list = {}
			for _, player in players do
				if data[player].Parent == PlayersService then
					table.insert(list, player)
				end
			end
			return list
		end,
		GetPlayerFromCharacter = function(_, character)
			for _, player in players do
				if data[player].props.Character == character then
					return player
				end
			end
			return nil
		end,
		-- An R15-ish body: root, head, torso and limbs, a Humanoid and an Animator.
		CreateHumanoidModelFromDescription = function()
			local model = new("Model")
			local root = new("Part", model)
			root.Name = "HumanoidRootPart"
			root.Size = Vector3.new(2, 2, 1)
			root.Transparency = 1
			model.PrimaryPart = root
			for _, name in { "Head", "UpperTorso", "LowerTorso", "LeftUpperArm", "RightUpperArm", "LeftUpperLeg", "RightUpperLeg" } do
				local part = new("Part", model)
				part.Name = name
			end
			local humanoid = new("Humanoid", model)
			humanoid.HipHeight = 2
			new("Animator", humanoid)
			return model
		end,
	}
	world.Players = PlayersService

	local heartbeat = newSignal()
	local RunService = {
		Heartbeat = heartbeat,
		Stepped = newSignal(),
		RenderStepped = newSignal(),
		IsStudio = function()
			return true
		end,
		IsServer = function()
			return true
		end,
		IsClient = function()
			return false
		end,
		IsRunning = function()
			return true
		end,
	}

	local tagged = {}
	local CollectionService = {
		AddTag = function(_, instance, tag: string)
			tagged[tag] = tagged[tag] or {}
			if not table.find(tagged[tag], instance) then
				table.insert(tagged[tag], instance)
				world.event(`tag {labelOf(instance)} {tag}`)
			end
		end,
		RemoveTag = function(_, instance, tag: string)
			local list = tagged[tag]
			local index = list and table.find(list, instance)
			if index then
				table.remove(list, index)
				world.event(`untag {labelOf(instance)} {tag}`)
			end
		end,
		HasTag = function(_, instance, tag: string)
			return tagged[tag] ~= nil and table.find(tagged[tag], instance) ~= nil
		end,
		GetTagged = function(_, tag: string)
			return table.clone(tagged[tag] or {})
		end,
		GetInstanceAddedSignal = function()
			return newSignal()
		end,
		GetInstanceRemovedSignal = function()
			return newSignal()
		end,
	}

	world.services = {
		Workspace = Workspace,
		Players = PlayersService,
		RunService = RunService,
		CollectionService = CollectionService,
	}

	-- Globals ------------------------------------------------------------------

	local RaycastParams = {
		new = function()
			return { FilterType = Enum.RaycastFilterType.Exclude, FilterDescendantsInstances = {}, IgnoreWater = false, CollisionGroup = "Default" }
		end,
	}

	-- A Random per call site: seeded from the calling module's path and how
	-- many that module has made, unless given a seed.
	local perSource = {}
	local Random = {
		new = function(seed: number?)
			local state
			if seed ~= nil then
				state = math.floor(seed) % 4294967296
			else
				local source = string.gsub(debug.info(2, "s"), "\\", "/")
				source = string.match(source, "src/.*$") or source
				perSource[source] = (perSource[source] or 0) + 1
				state = (hashString(source) + perSource[source] * 7919) % 4294967296
			end
			local function nextUnit(): number
				state = (state * 1664525 + 1013904223) % 4294967296
				return state / 4294967296
			end
			return {
				NextNumber = function(_, low: number?, high: number?)
					local a, b = low or 0, high or 1
					return a + nextUnit() * (b - a)
				end,
				NextInteger = function(_, low: number, high: number)
					return low + math.floor(nextUnit() * (high - low + 1))
				end,
			}
		end,
	}

	local function resume(thread, ...)
		local ok, problem = coroutine.resume(thread, ...)
		if not ok then
			error(debug.traceback(thread, tostring(problem)), 0)
		end
	end

	local function schedule(at: number, thread, ...)
		table.insert(scheduled, { at = at, seq = nextSeq(), thread = thread, args = table.pack(...) })
	end

	local task = {
		spawn = function(target, ...)
			local thread = if type(target) == "thread" then target else coroutine.create(target)
			resume(thread, ...)
			return thread
		end,
		defer = function(target, ...)
			local thread = if type(target) == "thread" then target else coroutine.create(target)
			schedule(world.now, thread, ...)
			return thread
		end,
		delay = function(seconds: number?, target, ...)
			local thread = if type(target) == "thread" then target else coroutine.create(target)
			schedule(world.now + (seconds or 0), thread, ...)
			return thread
		end,
		wait = function(seconds: number?)
			local thread = coroutine.running()
			assert(coroutine.isyieldable(), "FakeWorld: task.wait outside a task thread")
			local from = world.now
			schedule(world.now + (seconds or 0), thread)
			coroutine.yield()
			return world.now - from
		end,
		cancel = function(thread)
			for index, entry in scheduled do
				if entry.thread == thread then
					table.remove(scheduled, index)
					return
				end
			end
		end,
	}

	world.globals = {
		Instance = Instance,
		RaycastParams = RaycastParams,
		Random = Random,
		task = task,
		time = function()
			return world.now
		end,
		tick = function()
			return world.now
		end,
	}

	-- Players ---------------------------------------------------------------------

	-- A player whose root follows `path` ({ { seconds, Vector3 } }, times from
	-- the start; its height is set to stand on the ground).
	function world.addPlayer(name: string, path: { { any } })
		local player = new("Player")
		player.Name = name
		player.UserId = #players + 1
		local character = new("Model")
		character.Name = name
		local root = new("Part", character)
		root.Name = "HumanoidRootPart"
		root.Size = Vector3.new(2, 2, 1)
		character.PrimaryPart = root
		local humanoid = new("Humanoid", character)
		humanoid.HipHeight = 2
		character.Parent = Workspace
		player.Character = character
		player.Parent = PlayersService
		data[player].path = path
		table.insert(players, player)
		labelOf(player)
		world.placePlayers()
		return player
	end

	function world.removePlayer(player)
		player.Parent = nil
		local character = player.Character
		if character then
			character:Destroy()
		end
		player.Character = nil
	end

	local function pathAt(path, t: number): (Vector3, Vector3)
		local first = path[1]
		if t <= first[1] then
			return first[2], Vector3.zero
		end
		for i = 2, #path do
			local a, b = path[i - 1], path[i]
			if t <= b[1] then
				local span = b[1] - a[1]
				local u = if span > 0 then (t - a[1]) / span else 1
				local velocity = if span > 0 then (b[2] - a[2]) / span else Vector3.zero
				return a[2]:Lerp(b[2], u), velocity
			end
		end
		return path[#path][2], Vector3.zero
	end

	-- Players stand where their paths say now (no trace: their own moves).
	function world.placePlayers()
		for _, player in players do
			local character = data[player].props.Character
			local root = character and (character :: any):FindFirstChild("HumanoidRootPart")
			if root then
				local position, velocity = pathAt(data[player].path, world.now - START)
				local spot = Vector3.new(position.X, PLAYER_ROOT_Y, position.Z)
				local flatVelocity = Vector3.new(velocity.X, 0, velocity.Z)
				local look = if flatVelocity.Magnitude > 1e-3 then flatVelocity.Unit else data[root].props.CFrame and (root :: any).CFrame.LookVector or Vector3.new(0, 0, -1)
				data[root].props.CFrame = CFrame.lookAt(spot, spot + Vector3.new(look.X, 0, look.Z))
				data[root].props.AssemblyLinearVelocity = flatVelocity
			end
		end
	end

	-- The clock and the frame ------------------------------------------------

	-- `fn` runs once the clock reaches `seconds` from the start.
	function world.at(seconds: number, fn: () -> ())
		table.insert(actions, { at = START + seconds, seq = nextSeq(), fn = fn })
	end

	function world.onFlush(fn: () -> ())
		table.insert(flushHooks, fn)
	end

	local function inWorld(instance): boolean
		return isDescendantOf(instance, Workspace)
	end

	local function rootOf(humanoid)
		local model = data[humanoid].Parent
		if model == nil then
			return nil
		end
		return data[model].props.PrimaryPart or (model :: any):FindFirstChild("HumanoidRootPart")
	end

	local function constraint(root, class: string)
		for _, child in data[root].children do
			if data[child].ClassName == class and (child :: any).Enabled then
				return child
			end
		end
		return nil
	end

	local function isPlayerCharacter(model): boolean
		for _, player in players do
			if data[player].props.Character == model then
				return true
			end
		end
		return false
	end

	-- Humanoids walk, pushes push, turn constraints turn.
	local function physics(dt: number)
		for _, humanoid in humanoids do
			local s = data[humanoid]
			local model = s.Parent
			local root = rootOf(humanoid)
			if model == nil or root == nil or data[root].destroyed or not inWorld(model) or isPlayerCharacter(model) then
				continue
			end
			local rs = data[root]
			local cf = (root :: any).CFrame
			if (root :: any).Anchored then
				continue
			end
			local position = cf.Position
			local velocity = Vector3.zero
			local push = constraint(root, "LinearVelocity")
			if push then
				local v = (push :: any).VectorVelocity
				velocity = Vector3.new(v.X, 0, v.Z)
				position += velocity * dt
			elseif s.walking then
				local goal = (humanoid :: any).WalkToPoint
				local offset = Vector3.new(goal.X - position.X, 0, goal.Z - position.Z)
				local distance = offset.Magnitude
				local speed = (humanoid :: any).WalkSpeed
				if distance <= ARRIVE then
					s.walking = false
				elseif speed > 0 then
					local step = math.min(distance, speed * dt)
					velocity = offset.Unit * speed
					position += offset.Unit * step
				end
			elseif s.moveDirection and s.moveDirection.Magnitude > 1e-3 then
				local direction = Vector3.new(s.moveDirection.X, 0, s.moveDirection.Z).Unit
				velocity = direction * (humanoid :: any).WalkSpeed
				position += velocity * dt
			end
			local yaw = yawOf(cf)
			local turn = constraint(root, "AlignOrientation")
			if turn then
				yaw = yawOf((turn :: any).CFrame)
			elseif (humanoid :: any).AutoRotate and velocity.Magnitude > 1e-3 then
				yaw = math.atan2(-velocity.X, -velocity.Z)
			end
			local moved = CFrame.new(position) * CFrame.Angles(0, yaw, 0)
			-- the rest of the body (welded parts) comes along
			local delta = moved * cf:Inverse()
			for _, item in descendants(model, {}) do
				if item ~= root and isA(data[item].ClassName, "BasePart") then
					data[item].props.CFrame = delta * (item :: any).CFrame
				end
			end
			rs.props.CFrame = moved
			rs.props.AssemblyLinearVelocity = velocity
			if (humanoid :: any).Jump then
				s.props.Jump = false
			end
		end
	end

	-- `key` is "@Name" for an attribute, "Name" for a property.
	local function emit(instance, key: string, value: any)
		local text = format(value)
		local seen = written[instance]
		if seen == nil then
			seen = {}
			written[instance] = seen
		end
		if seen[key] ~= text then
			seen[key] = text
			table.insert(events, `{labelOf(instance)}.{key}={text}`)
		end
	end

	local function flush()
		for instance in dirty do
			local s = data[instance]
			for name, value in s.attributes do
				emit(instance, "@" .. name, value)
			end
			for key in table.clone(written[instance] or {}) do
				if string.sub(key, 1, 1) == "@" and s.attributes[string.sub(key, 2)] == nil then
					emit(instance, key, nil)
				end
			end
			for name in WATCHED do
				local value = s.props[name]
				if value ~= nil and (name ~= "CFrame" or isA(s.ClassName, "BasePart")) then
					emit(instance, name, value)
				end
			end
			emit(instance, "inWorld", inWorld(instance))
		end
		table.clear(dirty)
		for _, hook in flushHooks do
			hook()
		end
		if world.frame % SAMPLE_EVERY == 0 then
			for _, humanoid in humanoids do
				local model = data[humanoid].Parent
				local root = rootOf(humanoid)
				if model and root and inWorld(model) and not isPlayerCharacter(model) then
					table.insert(events, `pos {labelOf(model)} {format((root :: any).CFrame)}`)
				end
			end
		end
		if #events > 0 then
			table.sort(events)
			for _, text in events do
				table.insert(lines, `[{world.frame}] {text}`)
			end
			table.clear(events)
		end
	end

	local function runDue()
		while true do
			local best, bestIndex = nil, nil
			for index, entry in actions do
				if entry.at <= world.now + 1e-9 and (best == nil or entry.at < best.at or (entry.at == best.at and entry.seq < best.seq)) then
					best, bestIndex = entry, index
				end
			end
			if best then
				table.remove(actions, bestIndex)
				best.fn()
				continue
			end
			for index, entry in scheduled do
				if entry.at <= world.now + 1e-9 and (best == nil or entry.at < best.at or (entry.at == best.at and entry.seq < best.seq)) then
					best, bestIndex = entry, index
				end
			end
			if best == nil then
				return
			end
			table.remove(scheduled, bestIndex)
			resume(best.thread, table.unpack(best.args, 1, best.args.n))
		end
	end

	-- Whatever setup did before the first frame goes in the trace as frame 0.
	function world.settle()
		flush()
	end

	function world.step(dt: number)
		world.now += dt
		world.frame += 1
		world.placePlayers()
		runDue()
		physics(dt)
		heartbeat:Fire(dt)
		flush()
	end

	-- Steps frames of `dt` (default 1/60) until `seconds` from the start.
	function world.runUntil(seconds: number, dt: number?)
		local frame = dt or 1 / 60
		while world.now - START < seconds - 1e-9 do
			world.step(frame)
		end
	end

	function world.elapsed(): number
		return world.now - START
	end

	function world.trace(): string
		return table.concat(lines, "\n") .. "\n"
	end

	-- The first made instance with this name (and class, if given).
	function world.named(name: string, class: string?)
		for _, instance in made do
			local s = data[instance]
			if s.Name == name and not s.destroyed and (class == nil or isA(s.ClassName, class)) then
				return instance
			end
		end
		return nil
	end

	world.labelOf = labelOf
	world.START = START
	return world
end

return FakeWorld
