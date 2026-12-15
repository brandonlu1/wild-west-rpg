--!strict
--[[
	NpcLooks: one drawn look per tagged creature model on this device, for the
	creature renderers. A model is drawn while its HumanoidRootPart is in it.
	With streaming on, a far model arrives without its root, and a root
	streams out and back in (as a new part) as players come and go; so a look
	is built whenever a root arrives, however late, and dropped when it leaves.

	  local tracker = NpcLooks.new(tag, Look, onForget?)
	      Look has new(model, root) -> look and destroy(look); onForget(model)
	      runs after a model's look and gate are dropped
	  tracker.looks                       { [Model]: look }, posed by the renderer each frame
	  NpcLooks.listen(tracker)            follow the tag: track what has it now and what
	                                      gets it later, untrack what loses it
	  NpcLooks.track(tracker, model)      draw a model whenever its root is in it
	  NpcLooks.untrack(tracker, model)    forget it and stop watching for its root
	  NpcLooks.forget(tracker, model)     drop its look until a new root arrives
	  NpcLooks.gate(tracker, model)       the model's RenderLod gate, made the first time
	  NpcLooks.rebuild(tracker, model, root) -> look
	                                      a fresh look in place of the current one (e.g.
	                                      once the Blender pieces have arrived)
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RenderLod = require(ReplicatedStorage.Shared.Util.RenderLod)

local NpcLooks = {}

local ROOT = "HumanoidRootPart"

export type Drawer = {
	new: (model: Model, root: BasePart) -> any,
	destroy: (look: any) -> (),
}

type Watch = { added: RBXScriptConnection, removed: RBXScriptConnection }

export type Tracker = {
	tag: string,
	drawer: Drawer,
	onForget: ((model: Model) -> ())?,
	looks: { [Model]: any },
	roots: { [Model]: BasePart }, -- the root each model's look was built on
	watches: { [Model]: Watch },
	gates: { [Model]: RenderLod.Gate },
}

function NpcLooks.new(tag: string, drawer: Drawer, onForget: ((model: Model) -> ())?): Tracker
	return {
		tag = tag,
		drawer = drawer,
		onForget = onForget,
		looks = {},
		roots = {},
		watches = {},
		gates = {},
	}
end

local function isRoot(child: Instance): boolean
	return child.Name == ROOT and child:IsA("BasePart")
end

function NpcLooks.forget(tracker: Tracker, instance: Instance)
	local model = instance :: Model
	local look = tracker.looks[model]
	-- untracked first: if destroy() throws, nothing poses a half-destroyed look
	tracker.looks[model] = nil
	tracker.roots[model] = nil
	tracker.gates[model] = nil
	if look then
		tracker.drawer.destroy(look)
	end
	if tracker.onForget then
		tracker.onForget(model)
	end
end

-- A root arrived: draw the model on it. Once per root, so a look that fails
-- to build isn't retried until a new root streams in.
local function draw(tracker: Tracker, model: Model, root: BasePart)
	local current = tracker.roots[model]
	if current == root then
		return
	elseif current then
		NpcLooks.forget(tracker, model)
	end
	tracker.roots[model] = root
	tracker.looks[model] = tracker.drawer.new(model, root)
end

function NpcLooks.track(tracker: Tracker, instance: Instance)
	if not instance:IsA("Model") or tracker.watches[instance :: Model] then
		return
	end
	local model = instance :: Model
	tracker.watches[model] = {
		added = model.ChildAdded:Connect(function(child: Instance)
			if isRoot(child) then
				draw(tracker, model, child :: BasePart)
			end
		end),
		removed = model.ChildRemoved:Connect(function(child: Instance)
			if child == tracker.roots[model] then
				NpcLooks.forget(tracker, model)
			end
		end),
	}
	local root = model:FindFirstChild(ROOT)
	if root and isRoot(root) then
		draw(tracker, model, root :: BasePart)
	end
end

function NpcLooks.untrack(tracker: Tracker, instance: Instance)
	local model = instance :: Model
	local watch = tracker.watches[model]
	if watch then
		watch.added:Disconnect()
		watch.removed:Disconnect()
		tracker.watches[model] = nil
	end
	NpcLooks.forget(tracker, model)
end

function NpcLooks.listen(tracker: Tracker)
	CollectionService:GetInstanceAddedSignal(tracker.tag):Connect(function(model)
		NpcLooks.track(tracker, model)
	end)
	CollectionService:GetInstanceRemovedSignal(tracker.tag):Connect(function(model)
		NpcLooks.untrack(tracker, model)
	end)
	for _, model in CollectionService:GetTagged(tracker.tag) do
		NpcLooks.track(tracker, model)
	end
end

function NpcLooks.gate(tracker: Tracker, model: Model): RenderLod.Gate
	local gate = tracker.gates[model]
	if gate == nil then
		gate = RenderLod.gate()
		tracker.gates[model] = gate
	end
	return gate
end

function NpcLooks.rebuild(tracker: Tracker, model: Model, root: BasePart): any
	local old = tracker.looks[model]
	assert(old, "NpcLooks.rebuild: no look to replace")
	-- untracked first: if new() throws, the renderer errors once instead of every frame
	tracker.looks[model] = nil
	tracker.drawer.destroy(old)
	local look = tracker.drawer.new(model, root)
	tracker.looks[model] = look
	tracker.roots[model] = root
	return look
end

return NpcLooks
