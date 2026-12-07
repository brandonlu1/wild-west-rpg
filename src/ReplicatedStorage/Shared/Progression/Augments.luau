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
	                             save not loaded yet) is nothing slotted. Allocates
	                             nothing, so it may run every frame
]]

local SkillTrees = require(script.Parent.Parent.Tables.SkillTrees)

local Augments = {}

Augments.ATTRIBUTE = "Augments"

local SEPARATOR = ","
local SEPARATOR_BYTE = string.byte(SEPARATOR)

function Augments.join(ids: { string }): string
	return table.concat(ids, SEPARATOR)
end

-- True when `at` is just outside the list or on a separator: an id found there is whole.
local function edgeAt(list: string, at: number): boolean
	return at < 1 or at > #list or string.byte(list, at) == SEPARATOR_BYTE
end

function Augments.listed(list: string, id: string): boolean
	if id == "" then
		return false
	end
	local from = 1
	while true do
		local first, last = string.find(list, id, from, true)
		if first == nil or last == nil then
			return false
		end
		if edgeAt(list, first - 1) and edgeAt(list, last + 1) then
			return true
		end
		from = first + 1 -- part of a longer id ("Roll" in "DoubleRoll"); look further on
	end
end

function Augments.has(player: Player, id: string): boolean
	local node = SkillTrees.nodes[id]
	assert(node ~= nil and node.kind == "augment", `Augments.has: {id} is not an augment`)
	local list = player:GetAttribute(Augments.ATTRIBUTE)
	if list == nil then
		return false
	end
	assert(type(list) == "string", `Augments.has: the {Augments.ATTRIBUTE} attribute is a {type(list)}, not a list`)
	return Augments.listed(list, id)
end

return Augments
