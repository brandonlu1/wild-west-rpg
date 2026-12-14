--!strict
--[[
	Dodge: which move the Dodge input (F, gamepad B, the phone's button) does.
	The dash, unless the player wears the Quick tab's Roll skill (user,
	2026-12-14), so the pick is saved and sent like every worn skill: in the
	build's slots and the Player's Augments attribute.

	  Dodge.ATTRIBUTE     the Player attribute the pick is read from (Augments')
	  Dodge.of(player)    "Roll" while Roll is worn, else "Dash". Errors on a
	                      broken attribute, like Augments.has
]]

local Augments = require(script.Parent.Parent.Progression.Augments)
local Roll = require(script.Parent.Roll)

local Dodge = {}

export type Kind = "Dash" | "Roll"

Dodge.ATTRIBUTE = Augments.ATTRIBUTE

function Dodge.of(player: Player): Kind
	return if Augments.has(player, Roll.ID) then "Roll" else "Dash"
end

return Dodge
