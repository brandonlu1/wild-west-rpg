--!strict
--[[
	Presses: whether each movement input was down at the last step, so a step
	can tell a fresh press from one still held (Roblox's server authority
	docs: record the previous frame's input in an attribute). All of them
	share one number attribute on the character, a bit per input, so they
	take one of the 64 attributes Roblox syncs per instance instead of one
	each (Util/AttributeBudget); nil while nothing is held.

	Runs inside the simulation on the server and the predicting client,
	called by the module that owns each input: Jump (DoubleJump), Dash, Roll,
	Crouch, Brand, Equip and EquipLong (Equip), Fire, Reload and Burst (Gun),
	LongFire, LongReload and LongSig (LongGun: the pistols' keys, with bits
	of their own so the two guns never mix).

	  Presses.ATTRIBUTE                     "InputsHeld"
	  Presses.edge(character, input, action)  records whether `action` is down
	                                        now; returns whether it went down on
	                                        this step, and whether it is down.
	                                        Errors on an unknown input or an
	                                        attribute that isn't a number

	A bit is the input's place in ORDER, so the number is never saved or logged.
]]

local Presses = {}

Presses.ATTRIBUTE = "InputsHeld"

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

function Presses.edge(character: Model, input: Input, action: InputAction?): (boolean, boolean)
	local bit = bitOf[input] or error(`Presses: unknown input {input}`)
	local held = action ~= nil and action:GetState() == true
	local stored = character:GetAttribute(Presses.ATTRIBUTE)
	if stored ~= nil and type(stored) ~= "number" then
		error(`Presses: {Presses.ATTRIBUTE} is a {typeof(stored)}, not a bit set`)
	end
	local set = (stored :: number?) or 0
	local was = bit32.btest(set, bit)
	if held ~= was then
		local after = bit32.bxor(set, bit)
		character:SetAttribute(Presses.ATTRIBUTE, if after == 0 then nil else after)
	end
	return held and not was, held
end

return Presses
