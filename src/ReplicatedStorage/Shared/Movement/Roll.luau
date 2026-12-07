--!strict
--[[
	Roll: a forward tumble. The character commits to one direction (where it
	is moving, or where it faces when standing still), turns to face it, and
	is carried along while the Roll clip plays: dive, tucked roll, up on a knee.

	The push starts at Config.Roll.speed and falls away. With nothing held it
	falls to a stop as the character comes up. With the roll's direction still
	held it falls only to the speed the legs would be making (walk or run), so
	the character comes out of the roll already moving, and Animate hands the
	body from the roll clip to the run without standing up first.

	Ground only. No invincibility yet, the same rule as the dash; whether a
	roll should dodge shots is a combat decision for DamageChain.

	Double Roll (the Body tree's augment, `rig.doubleRoll`, which Movement
	keeps from Progression/Augments): a second roll may start from the end of
	a roll's clip until Config.Roll.chainWindow later, even inside the
	cooldown, at the usual energy cost. Only one: the cooldown runs from the
	second roll's start. A roll the cooldown already allows is an ordinary one.

	Runs inside the simulation on the server and the predicting client. State
	that must survive a rollback is in attributes on the character:
	  RollHeld     was the roll input down last frame (to catch the press edge)
	  RollStart    time() the current or last roll began
	  RollDir      flat unit direction of that roll
	  RollLock     true while this module holds Humanoid.AutoRotate off
	  RollChained  true while the current or last roll was a Double Roll's second

	Returns the velocity the shared push should hold this frame, or nil.
]]

local CharacterScales = require(script.Parent.CharacterScales)
local Config = require(script.Parent.Config)
local Energy = require(script.Parent.Energy)

local Roll = {}

Roll.DOUBLE_ROLL_ID = "DoubleRoll" -- the Double Roll augment's id in Tables.SkillTrees

-- Seconds from one roll start to the next for this character (CharacterScales).
function Roll.cooldown(character: Model): number
	return CharacterScales.cooldown(character, Config.Roll)
end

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

-- Double Roll: is a second roll open `since` seconds after the last roll
-- started? Not before that roll's clip ends (Animate can't restart a clip
-- still playing), and never after a second roll.
local function chainOpen(character: Model, since: number): boolean
	local R = Config.Roll
	return character:GetAttribute("RollChained") ~= true
		and since >= R.animSeconds
		and since <= R.animSeconds + R.chainWindow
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

-- True while the player is still holding (roughly) the way the current or
-- last roll went: that roll runs out instead of stopping.
function Roll.carriesOn(rig: any): boolean
	local direction = rig.character:GetAttribute("RollDir") :: Vector3?
	local move: Vector3 = rig.humanoid.MoveDirection
	return direction ~= nil and move.Magnitude > 0.1 and move.Unit:Dot(direction) > Config.Roll.carryDot
end

-- `wish`: the ground speed the inputs ask for (Momentum.wishSpeed).
function Roll.step(rig: any, now: number, blocked: boolean, wish: number): Vector3?
	local character: Model = rig.character
	local humanoid: Humanoid = rig.humanoid

	local held = rig.rollAction ~= nil and rig.rollAction:GetState() == true
	local wasHeld = character:GetAttribute("RollHeld") == true
	if held ~= wasHeld then
		character:SetAttribute("RollHeld", held)
	end

	local started = Roll.startedAt(character)
	if held and not wasHeld and not blocked then
		local since = if started then now - started else math.huge
		local ready = since >= Roll.cooldown(character)
		local chained = not ready and rig.doubleRoll == true and chainOpen(character, since)
		-- It costs Config.Energy.roll, paid as it starts; with less it doesn't start.
		if (ready or chained) and ALLOWED[humanoid:GetState()] and Energy.canSpend(character, Config.Energy.roll) then
			local direction = flat(humanoid.MoveDirection) or flat(rig.root.CFrame.LookVector)
			if direction then
				started = now
				Energy.spend(character, Config.Energy.roll, now)
				character:SetAttribute("RollStart", now)
				character:SetAttribute("RollDir", direction)
				if chained ~= (character:GetAttribute("RollChained") == true) then
					character:SetAttribute("RollChained", if chained then true else nil)
				end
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
			-- Fast out of the dive, slowing as the character comes up: to a stop,
			-- or to the pace the legs take over at if the direction is still held.
			local t = elapsed / Config.Roll.duration
			local out = if Roll.carriesOn(rig) then math.min(wish, Config.Roll.speed) else 0
			return direction * (out + (Config.Roll.speed - out) * (1 - t * t))
		end
	end

	if character:GetAttribute("RollLock") == true then
		humanoid.AutoRotate = true
		character:SetAttribute("RollLock", false)
	end
	return nil
end

return Roll
