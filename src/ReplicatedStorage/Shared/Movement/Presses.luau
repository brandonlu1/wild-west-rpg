--!strict
--[[
	Presses: whether each movement input was down at the last step, so a step
	can tell a fresh press from one still held (Roblox's server authority
	docs: record the previous frame's input in an attribute). All of them
	share one number attribute on the character, a bit per input, so they
	take one of the 64 attributes Roblox syncs instead of one each
	(Util/AttributeBudget); nil while nothing is held. Runs inside the
	simulation on the server and the predicting client.

	  Presses.edge(character, input, action)  records whether `action` is down;
	      returns whether it went down on this step, and whether it is down

	A bit is the input's place in ORDER, so the number is never saved or logged.
]]

local Presses = {}

local ATTRIBUTE = "InputsHeld"
Presses.ATTRIBUTE = ATTRIBUTE

export type Input =
	"Jump"
	| "Dash"
	| "Roll"
	| "Crouch"
	| "Brand"
	| "Equip"
	| "EquipLong"
	| "Fire"
	| "Reload"
	| "Burst"
	| "LongFire"
	| "LongReload"
	| "LongSig"

-- The long gun's keys are the pistols' (Fire, Reload, Burst) with bits of their own, so the two never mix.
local ORDER: { Input } = {
	"Jump",
	"Dash",
	"Roll",
	"Crouch",
	"Brand",
	"Equip",
	"EquipLong",
	"Fire",
	"Reload",
	"Burst",
	"LongFire",
	"LongReload",
	"LongSig",
}

local MAX_INPUTS = 32 -- bit32's width
assert(#ORDER <= MAX_INPUTS, `Presses: {#ORDER} inputs don't fit a {MAX_INPUTS}-bit set`)

local bitOf: { [string]: number } = {}
for index, input in ORDER do
	bitOf[input] = bit32.lshift(1, index - 1)
end
local ALL = bit32.lshift(1, #ORDER) - 1

-- Errors on an unknown input, or an attribute that isn't a set of known bits.
function Presses.edge(character: Model, input: Input, action: InputAction?): (boolean, boolean)
	local bit = bitOf[input] or error(`Presses: unknown input {input}`, 2)
	local held = action ~= nil and action:GetState() == true
	local stored = character:GetAttribute(ATTRIBUTE)
	local set = if stored == nil then 0 else stored
	if type(set) ~= "number" or set % 1 ~= 0 or set < 0 or set > ALL then
		error(`Presses: {ATTRIBUTE} is {set}, not a set of input bits`, 2)
	end
	local was = bit32.btest(set, bit)
	if held ~= was then
		local after = bit32.bxor(set, bit)
		character:SetAttribute(ATTRIBUTE, if after == 0 then nil else after)
	end
	return held and not was, held
end

return Presses
