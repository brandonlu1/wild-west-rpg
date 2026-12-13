--!strict
--[[
	Props: the tool props in every character's hands, drawn on this device.
	The review reel's box props (Tables.TestKit.props, built by Util.BoxProp),
	placeholders until each tool's own model is made (ART). Anchored, no
	collision, never hit by a ray, in the Workspace folder "ToolProps", and
	placed every frame at their spot (Util.PropSpot.place) as the hands move,
	as LongGunProp places the long guns. Built the first time shown, kept
	hidden between uses, destroyed when the character goes.

	  Props.show(character, spots)  each prop in `spots` (name -> spot) at its
	                                spot; the character's other tool props hidden
	  Props.hide(character)         all of the character's tool props hidden
	  Props.model(character, prop)  the prop's model while it shows, else nil
	  Props.drop(character)         destroys the character's props
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local PropSpot = require(ReplicatedStorage.Shared.Util.PropSpot)
local Rules = require(ReplicatedStorage.Shared.Tools.Rules)

local Props = {}

local NOWHERE: Rules.Spots = {}

local models: { [Model]: { [string]: Model } } = {}
local folder: Folder? = nil

local function propsFolder(): Folder
	if folder == nil or folder.Parent == nil then
		local f = Instance.new("Folder")
		f.Name = "ToolProps"
		f.Parent = Workspace
		folder = f
	end
	return folder :: Folder
end

function Props.show(character: Model, spots: Rules.Spots)
	local own = models[character]
	if own == nil then
		if next(spots) == nil then
			return
		end
		own = {}
		models[character] = own
	end
	PropSpot.place(character, own, spots, propsFolder())
end

function Props.hide(character: Model)
	Props.show(character, NOWHERE)
end

function Props.model(character: Model, prop: string): Model?
	local own = models[character]
	local model = own and own[prop]
	return if model and model.Parent ~= nil then model else nil
end

function Props.drop(character: Model)
	for _, model in models[character] or {} do
		model:Destroy()
	end
	models[character] = nil
end

return Props
