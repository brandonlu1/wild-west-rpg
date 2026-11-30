--!strict
--[[
	Roll: a forward tumble. The character commits to one direction (where it
	is moving, or where it faces when standing still), turns to face it, and
	is carried along while the Roll clip plays: dive, tucked roll, up on a knee.

	Ground only. No invincibility yet, the same rule as the dash; whether a
	roll should dodge shots is a combat decision for DamageChain.

	Runs inside the simulation on the server and the predicting client. State
	that must survive a rollback is in attributes on the character:
	  RollHeld   was the roll input down last frame (to catch the press edge)
	  RollStart  time() the current or last roll began
	  RollDir    flat unit direction of that roll
	  RollLock   true while this module holds Humanoid.AutoRotate off

	Returns the velocity the shared push should hold this frame, or nil.
]]

local Config = require(script.Parent.Config)

local Roll = {}

-- Rolling starts only from the ground.
local ALLOWED = {
	[Enum.HumanoidStateType.Running] = true,
	[Enum.HumanoidStateType.RunningNoPhysics] = true,
	[Enum.HumanoidStateType.Landed] = true,
}

local function flat(v: Vector3): Vector3?
	local f = Vector3.new(v.X, 0, v.Z)
	if f.Magnitude < 1e-3 then
		return nil
	end
	return f.Unit
end

-- The time the current or last roll started, or nil if this character never rolled.
function Roll.startedAt(character: Model): number?
	return character:GetAttribute("RollStart") :: number?
end

-- True while the roll is carrying the character.
function Roll.isActive(character: Model, now: number): boolean
	local started = Roll.startedAt(character)
	return started ~= nil and now - started < Config.Roll.duration
end

function Roll.step(rig: any, now: number, blocked: boolean): Vector3?
	local character: Model = rig.character
	local humanoid: Humanoid = rig.humanoid

	local held = rig.rollAction ~= nil and rig.rollAction:GetState() == true
	local wasHeld = character:GetAttribute("RollHeld") == true
	if held ~= wasHeld then
		character:SetAttribute("RollHeld", held)
	end

	local started = Roll.startedAt(character)
	if held and not wasHeld and not blocked then
		local ready = started == nil or now - started >= Config.Roll.cooldown
		if ready and ALLOWED[humanoid:GetState()] then
			local direction = flat(humanoid.MoveDirection) or flat(rig.root.CFrame.LookVector)
			if direction then
				started = now
				character:SetAttribute("RollStart", now)
				character:SetAttribute("RollDir", direction)
				-- Face the roll and hold that facing until it ends.
				local position = rig.root.CFrame.Position
				rig.root.CFrame = CFrame.lookAt(position, position + direction)
				humanoid.AutoRotate = false
				character:SetAttribute("RollLock", true)
			end
		end
	end

	local elapsed = if started then now - started else math.huge
	if elapsed < Config.Roll.duration then
		local direction = character:GetAttribute("RollDir") :: Vector3?
		if direction then
			-- Fast out of the dive, slowing to a stop as the character comes up.
			local t = elapsed / Config.Roll.duration
			return direction * (Config.Roll.speed * (1 - t * t))
		end
	end

	if character:GetAttribute("RollLock") == true then
		humanoid.AutoRotate = true
		character:SetAttribute("RollLock", false)
	end
	return nil
end

return Roll
