--!strict
--[[
	Stun: a stunned character can't act on its own. The server's
	StatusEffects sets "Stunned" on the character; this reads it inside the
	simulation, on the server and the predicting client alike, so both block
	the same frames.

	While stunned (Movement's step):
	  no dash, roll, slide, crouch, jump, draw or holster; a dash or roll
	  already under way finishes at full speed (the user's call)
	  the legs stop at once (Momentum), no coast
	  attacks (a shot, Burst Fire, the long gun's signature, the Brand) are
	  buffered, not lost (the user's rule): one pressed during the stun goes
	  off the moment it ends, if it can then (Stun.press)
	Gun and LongGun keep their own stun rules (no aim, fire or reload).
]]

local Stun = {}

local JUMPING = Enum.HumanoidStateType.Jumping

function Stun.isOn(character: Model): boolean
	return character:GetAttribute("Stunned") == true
end

-- An attack input's press, buffered through a stun: a press while stunned is
-- kept in `attribute` (simulation state) and counts on the first frame
-- after. Returns whether a press counts this frame.
function Stun.press(character: Model, attribute: string, pressed: boolean, stunned: boolean): boolean
	if stunned then
		if pressed and character:GetAttribute(attribute) ~= true then
			character:SetAttribute(attribute, true)
		end
		return false
	end
	if character:GetAttribute(attribute) == true then
		character:SetAttribute(attribute, nil)
		return true
	end
	return pressed
end

-- Locks jumping while stunned and frees it after; returns whether stunned.
function Stun.step(rig: any): boolean
	local stunned = Stun.isOn(rig.character)
	local humanoid: Humanoid = rig.humanoid
	if humanoid:GetStateEnabled(JUMPING) == stunned then
		humanoid:SetStateEnabled(JUMPING, not stunned)
	end
	return stunned
end

return Stun
