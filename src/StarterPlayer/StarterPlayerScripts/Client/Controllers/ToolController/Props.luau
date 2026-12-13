--!strict
--[[
	Props: the tool props in every character's hands, drawn on this device.
	The review reel's box props (Tables.TestKit.props, built by Util.BoxProp),
	placeholders until each tool's own model is made (ART). Anchored, no
	collision, never hit by a ray, in the Workspace folder "ToolProps", and
	placed every frame at their spot (Util.PropSpot) as the hands move, as
	LongGunProp places the long guns.

	  Props.show(character, placements)  each listed prop at its spot; the
	                                     character's other tool props hidden
	  Props.model(character, prop)       the prop's model while it shows, else nil
	  Props.sweep(keep)                  drops the props of every character not in `keep`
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

local function clear(character: Model)
	for _, model in models[character] or {} do
		model:Destroy()
	end
	models[character] = nil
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
	local wanted: { [string]: string } = {}
	for _, placed in placements do
		wanted[placed.prop] = placed.where
	end
	for name, where in wanted do
		local frame = if where == "hide" then nil else PropSpot.onBody(character, name, where)
		local model = own[name]
		if frame and model == nil then
			local shape = SHAPES[name]
			if shape == nil then
				error(`ToolController.Props: no TestKit prop {name}`)
			end
			model = BoxProp.build(name, shape)
			own[name] = model
		end
		if model then
			if frame then
				model:PivotTo(frame)
				model.Parent = propsFolder()
			else
				model.Parent = nil
			end
		end
	end
	for name, model in own do
		if wanted[name] == nil then
			model.Parent = nil
		end
	end
end

function Props.model(character: Model, prop: string): Model?
	local own = models[character]
	local model = own and own[prop]
	return if model and model.Parent ~= nil then model else nil
end

function Props.sweep(keep: { [Model]: boolean })
	for character in models do
		if not keep[character] then
			clear(character)
		end
	end
end

return Props
