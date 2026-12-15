--!strict
--[[
	Talk: a player talking with a townsperson stands still. The server's
	Npc/Dialogue sets "Talking" on the character for the length of a talk;
	Momentum reads it inside the simulation, on the server and the predicting
	client alike, and stops the legs at once, like a stun but with none of a
	stun's other rules.

	Only the legs: the talk's keys sit in a sinking InputContext on the device
	(DialogueController), so no roll, dash or shot starts. The walking keys
	are left alone there, as one let go while sunk could stay held after.
]]

local Flags = require(script.Parent.Flags)

local Talk = {}

local ATTRIBUTE = "Talking"
local RIDING = "Riding"

-- Talking or riding: the legs stay still.
function Talk.isOn(character: Model): boolean
	return character:GetAttribute(ATTRIBUTE) == true or character:GetAttribute(RIDING) == true
end

function Talk.set(character: Model, on: boolean)
	Flags.set(character, ATTRIBUTE, on)
end

function Talk.isRiding(character: Model): boolean
	return character:GetAttribute(RIDING) == true
end

function Talk.setRiding(character: Model, on: boolean)
	Flags.set(character, RIDING, on)
end

return Talk
