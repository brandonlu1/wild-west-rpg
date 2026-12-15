--!strict
--[[
	Momentum: characters take a moment to get going and a moment to stop,
	instead of changing speed the instant a key goes down or comes up.

	  Speeding up   while a direction is held the pace climbs to the walk, run
	                or crouch speed at Config.Momentum.accel
	  Easing down   still moving but asking for less (sprint let go, a crouch):
	                the pace falls at Config.Momentum.ease
	  Letting go    the character coasts on the way it was going and friction
	                stops it: quick while it is fast, steady at the end (the
	                friction rule Source-engine shooters use)
	  Turning back  pushing against the way the character is moving drops the
	                pace to Config.Momentum.turnPace, and it builds up again
	  After a move  a dash, roll or slide hands over the speed it ended at (up
	                to Config.Momentum.maxCarry)

	The Humanoid still does the walking: its WalkSpeed follows the pace. Only
	the coast uses the shared push, because a Humanoid brakes at once when the
	move input goes to zero and the push holds the fading speed against that.

	Runs inside the simulation on the server and the predicting client. State
	is in attributes on the character:
	  Pace      the ground speed the legs are making now, studs a second
	  Coasting  true while the push is carrying a coast (nil when not)

	Returns the velocity the shared push should hold this frame, or nil.

	`SpeedScale` (a number on the character, set by the server's
	StatusEffects: a slow, a wolf latched on a leg) scales the speed the
	inputs ask for. `RunScale` (CharacterScales, the Quick column's Speed) quickens
	the run, also as it carries out of a dash, roll or slide. `Stunned` and
	`Talking` (Talk) stop the legs at once, with no coast. Read
	here so the predicting client slows and stops the same way.
]]

local CharacterScales = require(script.Parent.CharacterScales)
local Config = require(script.Parent.Config)
local Flags = require(script.Parent.Flags)
local Talk = require(script.Parent.Talk)
local Stun = require(script.Parent.Stun)

local Momentum = {}

local GROUNDED = {
	[Enum.HumanoidStateType.Running] = true,
	[Enum.HumanoidStateType.RunningNoPhysics] = true,
	[Enum.HumanoidStateType.Landed] = true,
}

-- The ground speed the inputs ask for: crouched, sprinting or walking.
function Momentum.wishSpeed(character: Model): number
	local scale = character:GetAttribute("SpeedScale")
	local by = if type(scale) == "number" then math.clamp(scale, 0, 1) else 1
	if character:GetAttribute("Crouched") == true then
		return Config.Crouch.speed * by
	end
	if character:GetAttribute("Sprinting") == true then
		return Config.Speed.run * by * CharacterScales.get(character, "RunScale")
	end
	return Config.Speed.walk * by
end

-- How fast the character is travelling over the ground, and which way (nil
-- when it is as good as still).
function Momentum.travel(rig: any): (number, Vector3?)
	local v: Vector3 = rig.root.AssemblyLinearVelocity
	local flat = Vector3.new(v.X, 0, v.Z)
	local speed = flat.Magnitude
	return speed, if speed > 1e-3 then flat / speed else nil
end

-- One frame of friction with no input.
local function slowed(speed: number, dt: number): number
	local M = Config.Momentum
	return math.max(speed - math.max(speed, M.stopSpeed) * M.friction * dt, 0)
end

-- `carried`: the velocity a dash, roll or slide is holding this frame, if any.
function Momentum.step(rig: any, dt: number, carried: Vector3?): Vector3?
	local M = Config.Momentum
	local character: Model = rig.character
	local humanoid: Humanoid = rig.humanoid

	local was = (character:GetAttribute("Pace") :: number?) or 0
	local wasCoasting = character:GetAttribute("Coasting") == true
	local pace = was
	local coasting = false
	local push: Vector3? = nil

	local move: Vector3 = humanoid.MoveDirection
	local tilt = math.min(move.Magnitude, 1) -- under 1 on a half-pushed stick

	if carried then
		-- Another move has the body. Whatever follows starts from its speed.
		pace = math.min(carried.Magnitude, M.maxCarry * CharacterScales.get(character, "RunScale")) -- a faster runner keeps its run
	elseif Stun.isOn(character) or Talk.isOn(character) then
		pace = 0
	else
		local speed, heading = Momentum.travel(rig)
		if tilt > 0.1 then
			local wish = Momentum.wishSpeed(character) * tilt
			if heading and speed > M.turnPace and heading:Dot(move) < M.turnDot * tilt then
				pace = math.min(pace, M.turnPace)
			end
			if pace < wish then
				pace = math.min(wish, pace + M.accel * dt)
			else
				pace = math.max(wish, pace - M.ease * dt)
			end
		elseif GROUNDED[humanoid:GetState()] then
			-- Nothing held: coast. Far slower than the push asked for last frame
			-- means something is in the way, and the coast ends there.
			local blocked = wasCoasting and speed < pace * 0.5
			local left = if blocked or heading == nil or speed < M.stopBelow then 0 else slowed(pace, dt)
			if left > M.stopBelow and heading then
				pace = left
				coasting = true
				push = heading * left
			else
				pace = 0
			end
		else
			pace = math.min(pace, speed) -- in the air with nothing held: Roblox's own air braking
		end
	end

	if pace ~= was then
		character:SetAttribute("Pace", pace)
	end
	Flags.set(character, "Coasting", coasting)

	-- A half-pushed stick already scales the Humanoid's speed, so undo that here.
	local walkSpeed = if tilt > 0.1 then pace / tilt else pace
	if math.abs(humanoid.WalkSpeed - walkSpeed) > 1e-3 then
		humanoid.WalkSpeed = walkSpeed
	end
	return push
end

return Momentum
