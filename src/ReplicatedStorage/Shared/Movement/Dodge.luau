--!strict
--[[
	Dodge: the one move on the Dodge input (F, gamepad B, the phone's button).
	Each player picks Dash or Roll (user, 2026-12-14). Server
	Progression/DodgeChoice saves the pick and is the attribute's one writer.

	  Dodge.of(player)    the player's move; DEFAULT until their save is in.
	                      Errors on any other attribute value
	  Dodge.isKind(value) true for "Dash" or "Roll"
]]

local Dodge = {}

export type Kind = "Dash" | "Roll"

Dodge.ATTRIBUTE = "DodgeMove" -- on the Player
Dodge.DEFAULT = "Dash" :: Kind

function Dodge.isKind(value: unknown): boolean
	return value == "Dash" or value == "Roll"
end

function Dodge.of(player: Player): Kind
	local kind = player:GetAttribute(Dodge.ATTRIBUTE)
	if kind == nil then
		return Dodge.DEFAULT
	elseif not Dodge.isKind(kind) then
		error(`Dodge.of: the {Dodge.ATTRIBUTE} attribute is {tostring(kind)}, not Dash or Roll`, 2)
	end
	return kind :: Kind
end

return Dodge
