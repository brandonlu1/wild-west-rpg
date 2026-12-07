--[[
	TownsfolkLod (client)
	Far townsfolk drop their 3D pieces on this device and keep the drawn body;
	up close they come back (the rule: Shared.Avatar.NpcLod).

	Each town NPC (tag TownNpc.TAG) is watched while this device has it:
	models stream in and out whole (Atomic), and the tag's added and removed
	signals follow them, so nothing outlives a model. Pieces dressed on after
	it streamed in are picked up as they arrive. Every NpcLod.TICK seconds the
	camera's distance to each decides. A piece is hidden with
	LocalTransparencyModifier and its shadow off (the modifier alone leaves
	the shadow drawn), changes only this device sees, so nothing is made or
	destroyed. This controller owns those two properties on the pieces.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local NpcLod = require(ReplicatedStorage.Shared.Avatar.NpcLod)
local TownNpc = require(ReplicatedStorage.Shared.Avatar.TownNpc)

local TownsfolkLod = {}

TownsfolkLod.Needs = {}

local HIDDEN = 1 -- LocalTransparencyModifier: not drawn

type Watched = {
	pieces: { BasePart },
	shown: boolean,
	connections: { RBXScriptConnection },
}

local watched: { [Model]: Watched } = {}

local function show(piece: BasePart, shown: boolean)
	piece.LocalTransparencyModifier = if shown then 0 else HIDDEN
	piece.CastShadow = shown -- NpcBody wears every piece with a shadow
end

local function setShown(entry: Watched, shown: boolean)
	entry.shown = shown
	for _, piece in entry.pieces do
		show(piece, shown)
	end
end

local function decide(model: Model, entry: Watched)
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return
	end
	local distance = (model:GetPivot().Position - camera.CFrame.Position).Magnitude
	local shown = NpcLod.showPieces(entry.shown, distance)
	if shown ~= entry.shown then
		setShown(entry, shown)
	end
end

local function addPiece(entry: Watched, child: Instance)
	if TownNpc.isPiece(child) then
		local piece = child :: BasePart
		table.insert(entry.pieces, piece)
		show(piece, entry.shown)
	end
end

local function removePiece(entry: Watched, child: Instance)
	local index = table.find(entry.pieces, child :: any)
	if index then
		table.remove(entry.pieces, index)
	end
end

local function watch(instance: Instance)
	if not instance:IsA("Model") or watched[instance] then
		return
	end
	local model = instance :: Model
	local entry: Watched = { pieces = {}, shown = true, connections = {} }
	for _, child in model:GetChildren() do
		addPiece(entry, child)
	end
	table.insert(entry.connections, model.ChildAdded:Connect(function(child)
		addPiece(entry, child)
	end))
	table.insert(entry.connections, model.ChildRemoved:Connect(function(child)
		removePiece(entry, child)
	end))
	watched[model] = entry
	decide(model, entry) -- streamed in far: hidden at once, not a tick later
end

local function unwatch(instance: Instance)
	local entry = watched[instance :: Model]
	if entry then
		for _, connection in entry.connections do
			connection:Disconnect()
		end
		setShown(entry, true) -- untagged but still here: not left hidden for good
		watched[instance :: Model] = nil
	end
end

function TownsfolkLod.init(_registry) end

function TownsfolkLod.start()
	CollectionService:GetInstanceAddedSignal(TownNpc.TAG):Connect(watch)
	CollectionService:GetInstanceRemovedSignal(TownNpc.TAG):Connect(unwatch)
	for _, model in CollectionService:GetTagged(TownNpc.TAG) do
		watch(model)
	end
	task.spawn(function()
		while true do
			task.wait(NpcLod.TICK)
			for model, entry in watched do
				decide(model, entry)
			end
		end
	end)
end

return TownsfolkLod
