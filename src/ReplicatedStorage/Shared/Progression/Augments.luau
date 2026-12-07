--!strict
--[[
	Augments: the Player attribute that lists a player's slotted Body augments
	(Tables.SkillTrees, kind "augment"; only open slots count), so code on the
	server and on the player's device can ask whether one is on. Server
	Progression/Skills is its one writer.

	  Augments.ATTRIBUTE         "Augments": the ids, comma separated ("DoubleJump,SteadyAim")
	  Augments.join(ids)         the attribute's value for these ids (Skills)
	  Augments.listed(list, id)  true when `id` is one of the list's ids
	  Augments.has(player, id)   true when the player has `id` slotted; errors on
	                             an id that isn't an augment or an attribute that
	                             isn't a list, so neither can fail quietly. nil (the
	                             save not loaded yet) is nothing slotted. It splits
	                             the list each call: per-frame code keeps the answer
	                             and asks again when the attribute changes
]]

local SkillTrees = require(script.Parent.Parent.Tables.SkillTrees)

local Augments = {}

Augments.ATTRIBUTE = "Augments"

local SEPARATOR = ","

function Augments.join(ids: { string }): string
	return table.concat(ids, SEPARATOR)
end

function Augments.listed(list: string, id: string): boolean
	return id ~= "" and table.find(string.split(list, SEPARATOR), id) ~= nil
end

function Augments.has(player: Player, id: string): boolean
	local node = SkillTrees.nodes[id]
	if node == nil or node.kind ~= "augment" then
		error(`Augments.has: {id} is not an augment`, 2)
	end
	local list = player:GetAttribute(Augments.ATTRIBUTE)
	if list == nil then
		return false
	elseif type(list) ~= "string" then
		error(`Augments.has: the {Augments.ATTRIBUTE} attribute is a {type(list)}, not a list`, 2)
	end
	return Augments.listed(list, id)
end

return Augments
