--!strict
--[[
	DoubleJump: the Quick column's Double Jump augment. With it slotted
	(`rig.doubleJump`), pressing jump again in the air jumps once more. It is
	the Humanoid's own jump (ChangeState), so it reaches the same height with
	the Jump ranks, and Animate plays the usual jump clip on the Jumping
	state. Once per time in the air, from a jump or a ledge; a stun, a knock,
	the Brand or the saddle blocks it. The press is the Jump input
	(Config.Input).

	Runs inside the simulation on the server and the predicting client, the
	saddle included, so a jump off the horse starts fresh. Attributes on the
	character, written only while it is slotted (the press edge: Presses):
	  AirJump   nil after touching something, "ready" once in the air, then
	            the time() of the air jump until touching something again
]]

local Config = require(script.Parent.Config)
local Presses = require(script.Parent.Presses)

local DoubleJump = {}

DoubleJump.ID = "DoubleJump" -- the augment's id in Tables.SkillTrees

local READY = "ready"

local JUMPING = Enum.HumanoidStateType.Jumping

-- The air jump works from these.
local AIRBORNE = {
	[JUMPING] = true,
	[Enum.HumanoidStateType.Freefall] = true,
}

-- These end a time in the air. Any other state (tripped, ragdolled) leaves
-- the count as it is, so a tumble in mid-air can't hand out a second one.
local TOUCHING = {
	[Enum.HumanoidStateType.Running] = true,
	[Enum.HumanoidStateType.RunningNoPhysics] = true,
	[Enum.HumanoidStateType.Landed] = true,
	[Enum.HumanoidStateType.Climbing] = true,
	[Enum.HumanoidStateType.Swimming] = true,
	[Enum.HumanoidStateType.Seated] = true,
	[Enum.HumanoidStateType.Dead] = true,
}

-- The time of the air jump in this time in the air, or nil if none yet.
function DoubleJump.jumpedAt(character: Model): number?
	local air = character:GetAttribute("AirJump")
	return if type(air) == "number" then air else nil
end

-- `blocked`: a stun, the saddle, or another move that owns the body (a knock, the Brand).
function DoubleJump.step(rig: any, now: number, blocked: boolean)
	if not rig.doubleJump then
		return
	end
	local character: Model = rig.character
	local humanoid: Humanoid = rig.humanoid

	local pressed = Presses.edge(character, "Jump", rig.jumpAction)

	local state = humanoid:GetState()
	local air = character:GetAttribute("AirJump")
	if TOUCHING[state] then
		if air ~= nil then
			character:SetAttribute("AirJump", nil)
		end
		return
	end
	if not AIRBORNE[state] then
		return
	end
	-- Jumping well after the air jump is a new jump off the ground whose
	-- landing fell between two steps (holding jump bunny-hops). Timed rather
	-- than told by the state's edges, so it holds even if the Humanoid shows
	-- the air jump's own Jumping a step late.
	local newTakeoff = type(air) == "number" and state == JUMPING and now - air >= Config.DoubleJump.ownRise
	if air == nil or newTakeoff then
		-- Only from the next step: the press that made the Humanoid jump may
		-- arrive on this very one, and it isn't a second jump.
		character:SetAttribute("AirJump", READY)
	elseif air == READY and pressed and not blocked then
		character:SetAttribute("AirJump", now)
		humanoid:ChangeState(JUMPING)
	end
end

return DoubleJump
