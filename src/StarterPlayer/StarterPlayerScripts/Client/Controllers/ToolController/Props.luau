--!strict
--[[
	Props: the tool props in every character's hands, drawn on this device.
	The review reel's box props (Tables.TestKit.props, built by Util.BoxProp),
	placeholders until each tool's own model is made (ART). Anchored, no
	collision, never hit by a ray, in the Workspace folder "ToolProps", and
	placed every frame at their spot (Util.PropSpot) as the hands move, as
	LongGunProp places the long guns. Built the first time shown, kept
	hidden between uses until dropped.

	  Props.show(character, placements)  each listed prop at its spot; the
	                                     character's other tool props hidden
	  Props.model(character, prop)       the prop's model while it shows, else nil
	  Props.drop(character)              destroys the character's props
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local BoxProp = require(ReplicatedStorage.Shared.Util.BoxProp)
local PropSpot = require(ReplicatedStorage.Shared.Util.PropSpot)
local Rules = require(ReplicatedStorage.Shared.Tools.Rules)
local TestKit = require(ReplicatedStorage.Shared.Tables.TestKit)

local Props = {}

local SHAPES: { [string]: any } = (TestKit :: any).props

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

local function placementOf(placements: { Rules.Placement }, name: string): string?
	for _, placed in placements do
		if placed.prop == name then
			return placed.where
		end
	end
	return nil
end

function Props.show(character: Model, placements: { Rules.Placement })
	local own = models[character]
	if own == nil then
		if #placements == 0 then
			return
		end
		own = {}
		models[character] = own
	end
	for _, placed in placements do
		if own[placed.prop] == nil and placed.where ~= "hide" then
			local shape = SHAPES[placed.prop]
			if shape == nil then
				error(`ToolController.Props: no TestKit prop {placed.prop}`)
			end
			own[placed.prop] = BoxProp.build(placed.prop, shape)
		end
	end
	for name, model in own do
		local where = placementOf(placements, name)
		local frame = if where and where ~= "hide" then PropSpot.onBody(character, name, where) else nil
		if frame then
			model:PivotTo(frame)
			if model.Parent == nil then
				model.Parent = propsFolder()
			end
		elseif model.Parent ~= nil then
			model.Parent = nil
		end
	end
end

function Props.drop(character: Model)
	for _, model in models[character] or {} do
		model:Destroy()
	end
	models[character] = nil
end

function Props.model(character: Model, prop: string): Model?
	local own = models[character]
	local model = own and own[prop]
	return if model and model.Parent ~= nil then model else nil
end

return Props
