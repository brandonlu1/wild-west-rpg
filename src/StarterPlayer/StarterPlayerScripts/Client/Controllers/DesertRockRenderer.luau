--!strict
--[[
	DesertRockRenderer (client)
	Draws the desert Boulders breaking and growing back (Server
	World/DesertBoulders). When a Boulder in Workspace.DesertRocks gets a
	fresh BrokeAt attribute it bursts into the pieces it was cut into along
	its painted cracks (ScorpionRenderer.RockArt.boulderBreak); when it gets
	RiseAt it pushes back up out of the sand (RockArt.rising). The server
	hides and shows the rock itself, so a rock that streams in already
	broken just stays hidden, and only changes newer than FRESH play.

	Architecture: the world (device side), next to ScorpionRenderer, whose
	frame loop steps RockArt.
]]

local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")

local RockArt = require(script.Parent.ScorpionRenderer.RockArt)

local DesertRockRenderer = {}

DesertRockRenderer.Needs = { "ScorpionRenderer" }

local TAG = "DesertRock"
local FRESH = 1 -- seconds: an older break or regrowth is not drawn

local watched: { [Instance]: boolean } = {}

local function watch(model: Instance)
	if watched[model] or not model:IsA("Model") or model:GetAttribute("Kind") ~= "Boulder" then
		return
	end
	watched[model] = true
	model:GetAttributeChangedSignal("BrokeAt"):Connect(function()
		local at = model:GetAttribute("BrokeAt")
		local from = model:GetAttribute("BrokeFrom")
		if type(at) == "number" and typeof(from) == "Vector3" and Workspace:GetServerTimeNow() - at < FRESH then
			RockArt.boulderBreak(model, from)
		end
	end)
	model:GetAttributeChangedSignal("RiseAt"):Connect(function()
		if model:GetAttribute("RiseAt") ~= nil then
			local _, size = model:GetBoundingBox()
			RockArt.rising(model, math.max(size.X, size.Z) / 2, 0)
		end
	end)
	model.Destroying:Connect(function()
		watched[model] = nil
	end)
end

function DesertRockRenderer.init(_registry) end

function DesertRockRenderer.start()
	CollectionService:GetInstanceAddedSignal(TAG):Connect(watch)
	for _, model in CollectionService:GetTagged(TAG) do
		watch(model)
	end
end

return DesertRockRenderer
