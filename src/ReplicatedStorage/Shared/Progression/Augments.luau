--!strict
--[[
	Augments: the Player attribute that holds a player's slotted Body augments
	(Tables.SkillTrees, kind "augment"; only open slots count), so code on the
	server and on the player's device can ask whether one is on. Server
	Progression/Skills is its one writer.

	The attribute is a bit set (a number), not a list of ids: under server
	authority Roblox replicates a string attribute only up to 50 characters,
	and the five augment ids joined, all slotted with the fifth-slot pass,
	run to 52.

	  Augments.ATTRIBUTE         "Augments": bit k set when Augments.ORDER[k + 1] is slotted
	  Augments.ORDER             every augment id, sorted, so both sides number them alike
	  Augments.setOf(ids)        the attribute's value for these ids (Skills); errors
	                             on an id that isn't an augment
	  Augments.inSet(set, id)    true when `id` is in the set
	  Augments.has(player, id)   true when the player has `id` slotted; errors on
	                             an id that isn't an augment or an attribute that
	                             isn't a set, so neither can fail quietly. nil (the
	                             save not loaded yet) is nothing slotted
]]

local SkillTrees = require(script.Parent.Parent.Tables.SkillTrees)

local Augments = {}

Augments.ATTRIBUTE = "Augments"

local MAX_AUGMENTS = 32 -- bit32's width

local order: { string } = {}
for id, node in SkillTrees.nodes do
	if node.kind == "augment" then
		table.insert(order, id)
	end
end
table.sort(order)
assert(#order <= MAX_AUGMENTS, `Augments: {#order} augments don't fit a {MAX_AUGMENTS}-bit set`)
Augments.ORDER = table.freeze(order)

local bitOf: { [string]: number } = {}
for index, id in order do
	bitOf[id] = bit32.lshift(1, index - 1)
end

function Augments.setOf(ids: { string }): number
	local set = 0
	for _, id in ids do
		local bit = bitOf[id]
		if bit == nil then
			error(`Augments.setOf: {id} is not an augment`, 2)
		end
		set = bit32.bor(set, bit)
	end
	return set
end

function Augments.inSet(set: number, id: string): boolean
	local bit = bitOf[id]
	return bit ~= nil and bit32.btest(set, bit)
end

function Augments.has(player: Player, id: string): boolean
	if bitOf[id] == nil then
		error(`Augments.has: {id} is not an augment`, 2)
	end
	local set = player:GetAttribute(Augments.ATTRIBUTE)
	if set == nil then
		return false
	elseif type(set) ~= "number" then
		error(`Augments.has: the {Augments.ATTRIBUTE} attribute is a {type(set)}, not a set`, 2)
	end
	return Augments.inSet(set, id)
end

return Augments
