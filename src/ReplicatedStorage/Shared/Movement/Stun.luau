--!strict
--[[
	Stun: a stunned character can't act on its own. The server's
	StatusEffects sets "Stunned" on the character; this reads it inside the
	simulation, on the server and the predicting client alike, so both block
	the same frames.

	While stunned (Movement's step):
	  no dash, roll, slide, crouch, jump, draw or holster, and no Brand
	  a dash or roll under way stops pushing; a knock and the Brand still carry
	  the legs stop at once (Momentum), no coast
	Gun and LongGun keep their own stun rules (no aim, fire or reload).
]]

local Stun = {}

local JUMPING = Enum.HumanoidStateType.Jumping

function Stun.isOn(character: Model): boolean
	return character:GetAttribute("Stunned") == true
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
