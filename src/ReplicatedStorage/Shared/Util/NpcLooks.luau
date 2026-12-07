--!strict
--[[
	NpcLooks: one drawn look per tagged creature model on this device, for the
	creature renderers. A model counts once its HumanoidRootPart arrives (it may
	stream in late); forgetting it destroys its look and drops its RenderLod gate.

	  local tracker = NpcLooks.new(tag, Look, onForget?)
	      Look has new(model, root) -> look and destroy(look); onForget(model)
	      runs after a model's look is dropped
	  tracker.looks              { [Model]: look }, posed by the renderer each frame
	  tracker.gates              { [Model]: RenderLod.Gate }, filled by the renderer
	  NpcLooks.listen(tracker)   follow the tag: track what has it now and what
	                             gets it later, forget what loses it
	  NpcLooks.forget(tracker, model)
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

function NpcLooks.track(tracker: Tracker, model: Instance)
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

function NpcLooks.forget(tracker: Tracker, model: Instance)
	local look = tracker.looks[model :: Model]
	if look then
		tracker.drawer.destroy(look)
		tracker.looks[model :: Model] = nil
	end
	tracker.gates[model :: Model] = nil
	if tracker.onForget then
		tracker.onForget(model :: Model)
	end
end

function NpcLooks.listen(tracker: Tracker)
	CollectionService:GetInstanceAddedSignal(tracker.tag):Connect(function(model)
		NpcLooks.track(tracker, model)
	end)
	CollectionService:GetInstanceRemovedSignal(tracker.tag):Connect(function(model)
		NpcLooks.forget(tracker, model)
	end)
	for _, model in CollectionService:GetTagged(tracker.tag) do
		NpcLooks.track(tracker, model)
	end
end

return NpcLooks
