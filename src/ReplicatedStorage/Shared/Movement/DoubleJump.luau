--!strict
--[[
	DoubleJump: the Body tree's Double Jump augment (the approved skill tree
	page, 2026-12-06). With it slotted, pressing jump again in the air jumps
	once more. It is the Humanoid's own jump (ChangeState), so it reaches the
	same height, Jump ranks included (PlayerBody sets the jump), costs no
	energy like the first, and Animate plays the usual jump clip on the
	Jumping state. Once per time in the air, however the character got there
	(a jump, or walking off a ledge); a stun, a knock or the Brand blocks it.

	Runs inside the simulation on the server and the predicting client, in
	the saddle too (blocked there), so a jump off the horse starts fresh. The
	press is the Jump input (Config.Input), which shares its keys with
	Roblox's own jump. Whether it is slotted is `rig.doubleJump` (Movement
	keeps it from Progression/Augments). State that must survive a rollback is
	in attributes on the character, written only while it is slotted:
	  JumpHeld   was the Jump input down last step (to catch the press edge)
	  AirJump    nil after touching the ground, "ready" once in the air,
	             "spent" after the air jump until the ground again
	  AirJumpAt  time() of the last air jump (MovementController's dust)
]]

local Config = require(script.Parent.Config)

local DoubleJump = {}

DoubleJump.ID = "DoubleJump" -- the augment's id in Tables.SkillTrees

local READY = "ready"
local SPENT = "spent"

local JUMPING = Enum.HumanoidStateType.Jumping

-- The air jump works from these.
local AIRBORNE = {
	[JUMPING] = true,
	[Enum.HumanoidStateType.Freefall] = true,
}

-- Touching something: the next time in the air gets its own air jump. Any
-- other state (tripped, ragdolled) leaves the count as it is, so a tumble
-- in mid-air can't hand out a second one.
local GROUNDED = {
	[Enum.HumanoidStateType.Running] = true,
	[Enum.HumanoidStateType.RunningNoPhysics] = true,
	[Enum.HumanoidStateType.Landed] = true,
	[Enum.HumanoidStateType.Climbing] = true,
	[Enum.HumanoidStateType.Swimming] = true,
	[Enum.HumanoidStateType.Seated] = true,
	[Enum.HumanoidStateType.Dead] = true,
}

-- The time of this character's last air jump, or nil if it never made one.
function DoubleJump.jumpedAt(character: Model): number?
	return character:GetAttribute("AirJumpAt") :: number?
end

-- `blocked`: a stun, the saddle, or another move that owns the body (a knock, the Brand).
function DoubleJump.step(rig: any, now: number, blocked: boolean)
	if rig.doubleJump ~= true then
		return
	end
	local character: Model = rig.character
	local humanoid: Humanoid = rig.humanoid

	local held = rig.jumpAction ~= nil and rig.jumpAction:GetState() == true
	local wasHeld = character:GetAttribute("JumpHeld") == true
	if held ~= wasHeld then
		character:SetAttribute("JumpHeld", held)
	end

	local state = humanoid:GetState()
	local air = character:GetAttribute("AirJump")
	if GROUNDED[state] then
		if air ~= nil then
			character:SetAttribute("AirJump", nil)
		end
		return
	end
	if not AIRBORNE[state] then
		return -- tripped or ragdolled in mid-air: the count stays as it is
	end
	-- Jumping well after the air jump is a new jump off the ground whose
	-- landing fell between two steps (holding jump bunny-hops).
	local spentAt = DoubleJump.jumpedAt(character)
	local newTakeoff = air == SPENT and state == JUMPING and spentAt ~= nil and now - spentAt >= Config.DoubleJump.ownRise
	if air == nil or newTakeoff then
		-- Only from the next step: the press that made the Humanoid jump may
		-- arrive on this very one, and it isn't a second jump.
		character:SetAttribute("AirJump", READY)
	elseif air == READY and held and not wasHeld and not blocked then
		character:SetAttribute("AirJump", SPENT)
		character:SetAttribute("AirJumpAt", now)
		humanoid:ChangeState(JUMPING)
	end
end

return DoubleJump
