--!strict
--[[
	NpcLooks: one drawn look per tagged creature model on this device, for the
	creature renderers. A model counts once its HumanoidRootPart arrives (it may
	stream in late); forgetting it destroys its look and drops its RenderLod gate.

	  local tracker = NpcLooks.new(tag, Look, onForget?)
	      Look has new(model, root) -> look and destroy(look); onForget(model)
	      runs after a model's look and gate are dropped
	  tracker.looks                       { [Model]: look }, posed by the renderer each frame
	  NpcLooks.listen(tracker)            follow the tag: track what has it now and what
	                                      gets it later, forget what loses it
	  NpcLooks.forget(tracker, model)
	  NpcLooks.gate(tracker, model)       the model's RenderLod gate, made the first time
	  NpcLooks.rebuild(tracker, model, root) -> look
	                                      a fresh look in place of the current one (e.g.
	                                      once the Blender pieces have arrived)
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RenderLod = require(ReplicatedStorage.Shared.Util.RenderLod)

local NpcLooks = {}

local ROOT_WAIT = 10 -- seconds to wait for a streamed-in model's root before giving up on it

export type Drawer = {
	new: (model: Model, root: BasePart) -> any,
	destroy: (look: any) -> (),
}

export type Tracker = {
	tag: string,
	drawer: Drawer,
	onForget: ((model: Model) -> ())?,
	looks: { [Model]: any },
	waiting: { [Model]: boolean },
	gates: { [Model]: RenderLod.Gate },
}

function NpcLooks.new(tag: string, drawer: Drawer, onForget: ((model: Model) -> ())?): Tracker
	return {
		tag = tag,
		drawer = drawer,
		onForget = onForget,
		looks = {},
		waiting = {},
		gates = {},
	}
end

local function track(tracker: Tracker, model: Instance)
	if not model:IsA("Model") or tracker.looks[model] or tracker.waiting[model] then
		return
	end
	tracker.waiting[model] = true
	task.spawn(function()
		local root = model:WaitForChild("HumanoidRootPart", ROOT_WAIT)
		tracker.waiting[model] = nil
		if root and root:IsA("BasePart") and model.Parent and tracker.looks[model] == nil then
			tracker.looks[model] = tracker.drawer.new(model, root)
		end
	end)
end

function NpcLooks.forget(tracker: Tracker, instance: Instance)
	local model = instance :: Model
	local look = tracker.looks[model]
	if look then
		tracker.drawer.destroy(look)
		tracker.looks[model] = nil
	end
	tracker.gates[model] = nil
	if tracker.onForget then
		tracker.onForget(model)
	end
end

function NpcLooks.listen(tracker: Tracker)
	CollectionService:GetInstanceAddedSignal(tracker.tag):Connect(function(model)
		track(tracker, model)
	end)
	CollectionService:GetInstanceRemovedSignal(tracker.tag):Connect(function(model)
		NpcLooks.forget(tracker, model)
	end)
	for _, model in CollectionService:GetTagged(tracker.tag) do
		track(tracker, model)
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
	return look
end

return NpcLooks
