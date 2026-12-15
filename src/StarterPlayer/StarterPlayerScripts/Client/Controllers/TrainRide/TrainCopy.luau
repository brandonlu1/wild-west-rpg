--!strict
--[[
	TrainRide.TrainCopy: this device's own copy of the world train
	(Workspace.Dustwater.Train), which runs a ride down the line while the
	world train stays parked. Only its drawn meshes are copied (anchored, not
	colliding, not queried); the world train's meshes stop drawing here until
	the copy goes, so there is only ever one train in view.

	The copy faces the way it runs: the world train's locomotive is at its
	west end, so an eastbound copy is turned round.

	Points inside it are given in the world train's own frame (its pivot,
	locomotive west), so the coach's aisle is the same numbers either way.

	  TrainCopy.new(route) -> TrainCopy?   nil if the world train isn't here
	  copy.place(x)                 its middle at world x on the line
	  copy.at(offset) -> Vector3    a point given in the world train's frame
	  copy.frame() -> CFrame        its pivot now
	  copy.model                    the copy (the conductor goes in it)
	  copy.destroy()                gone; the world train draws again
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Data = require(ReplicatedStorage.Shared.Tables.Railway)
local Railway = require(ReplicatedStorage.Shared.Railway)

export type TrainCopy = {
	model: Model,
	place: (x: number) -> (),
	at: (offset: Vector3) -> Vector3,
	frame: () -> CFrame,
	destroy: () -> (),
}

local TrainCopy = {}

local TRAIN_PATH = { "Dustwater", "Train" }
local TURNED = CFrame.Angles(0, math.pi, 0)

local function worldTrain(): Model?
	local at: Instance? = Workspace
	for _, name in TRAIN_PATH do
		at = at and at:FindFirstChild(name)
	end
	return if at and at:IsA("Model") then at else nil
end

function TrainCopy.new(route: Railway.Route): TrainCopy?
	local original = worldTrain()
	if original == nil then
		warn("[TrainRide] no Workspace.Dustwater.Train here: the ride shows no train")
		return nil
	end
	local fromX = (Railway.station(route.from) :: Railway.Station).trainX
	local toX = (Railway.station(route.to) :: Railway.Station).trainX
	local turn = if toX > fromX then TURNED else CFrame.identity
	local origin = original:GetPivot()

	local model = Instance.new("Model")
	model.Name = "TrainRideCopy"
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	local parts: { BasePart } = {}
	local offsets: { CFrame } = {}
	local hidden: { BasePart } = {}
	for _, child in original:GetChildren() do
		if child:IsA("MeshPart") then
			local copy = child:Clone()
			for _, inner in copy:GetChildren() do
				if not inner:IsA("SurfaceAppearance") then
					inner:Destroy() -- welds and the like: the copy is anchored
				end
			end
			copy.Anchored = true
			copy.CanCollide = false
			copy.CanQuery = false
			copy.CanTouch = false
			copy.Parent = model
			table.insert(parts, copy)
			table.insert(offsets, origin:ToObjectSpace(child.CFrame))
			child.LocalTransparencyModifier = 1
			table.insert(hidden, child)
		end
	end

	local pivot = origin
	local targets: { CFrame } = table.create(#parts)
	local function place(x: number)
		pivot = CFrame.new(x, Data.TRACK.y, Data.TRACK.z) * turn
		for i, offset in offsets do
			targets[i] = pivot * offset
		end
		Workspace:BulkMoveTo(parts, targets, Enum.BulkMoveMode.FireCFrameChanged)
	end
	place(fromX)
	model.Parent = Workspace

	return {
		model = model,
		place = place,
		at = function(offset: Vector3): Vector3
			return pivot * offset
		end,
		frame = function(): CFrame
			return pivot
		end,
		destroy = function()
			model:Destroy()
			for _, part in hidden do
				part.LocalTransparencyModifier = 0
			end
		end,
	}
end

return TrainCopy
