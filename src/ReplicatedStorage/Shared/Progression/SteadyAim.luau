--!strict
--[[
	SteadyAim: what the Body tree's Steady Aim augment does (the approved skill
	tree page, 2026-12-06): hold still while aiming and the shot spread closes
	to a pin over SETTLE_SECONDS; moving or leaving the ground opens it again
	at once. Only while slotted (Progression/Augments), and only for a gun that
	fires one bullet a shot, so a shotgun keeps its pattern. The shooter's
	device applies it on top of Focus (Movement/CharacterScales) in
	AimController, whose ring and WeaponController's shots both read it. It
	only ever narrows the spread, so the server's hip-spread check
	(WeaponService) stays the ceiling.

	  SteadyAim.ID                           the augment's id in Tables.SkillTrees
	  SteadyAim.SETTLE_SECONDS               held still this long, the spread is a pin
	  SteadyAim.PIN_SHARE                    the share of the spread left then
	  SteadyAim.isStill(velocity, grounded)  on the ground and no faster than a standing character
	  SteadyAim.share(heldFor)               share of the spread left after `heldFor`
	                                         seconds held still while aiming: 1 down to PIN_SHARE
	  SteadyAim.applies(pellets)             true for a gun that fires one bullet a shot
]]

local Config = require(script.Parent.Parent.Movement.Config)

local SteadyAim = {}

SteadyAim.ID = "SteadyAim"
SteadyAim.SETTLE_SECONDS = 0.6
SteadyAim.PIN_SHARE = 0 -- a pin: every shot on the crosshair's centre

-- The speed the idle clip plays under, so standing looks still and counts as still alike.
local STILL_BELOW = Config.Locomotion.idleBelow

function SteadyAim.isStill(velocity: Vector3, grounded: boolean): boolean
	-- the whole velocity, so a jump's first frame (still on the floor) already counts as moving
	return grounded and velocity.Magnitude < STILL_BELOW
end

function SteadyAim.share(heldFor: number): number
	local settled = math.clamp(heldFor / SteadyAim.SETTLE_SECONDS, 0, 1)
	return 1 - (1 - SteadyAim.PIN_SHARE) * settled
end

function SteadyAim.applies(pellets: number): boolean
	return pellets == 1
end

return SteadyAim
