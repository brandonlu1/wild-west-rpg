--!strict
--[[
	Dash: a quick burst in any direction every Dash.cooldown(character) seconds
	(Config.Dash.cooldown, shortened by Footwork ranks).
	No invincibility, so PvP stays readable (Tools and weapons page).

	Runs inside the simulation on the server and the predicting client. State
	that must survive a rollback is in attributes on the character:
	  DashHeld   was the dash input down last frame (to catch the press edge)
	  DashStart  time() the current or last dash began
	  DashDir    flat unit direction of that dash

	Returns the velocity the shared push should hold this frame, or nil. The
	push has no vertical force, so gravity and jumps still work during a dash.
]]

local BodyStats = require(script.Parent.Parent.Progression.BodyStats)
local Config = require(script.Parent.Config)
local Energy = require(script.Parent.Energy)

local Dash = {}

-- Seconds from one dash start to the next for this character: Footwork ranks
-- shorten it, but never below the clip's own length, so one can't restart mid-move.
function Dash.cooldown(character: Model): number
	return math.max(Config.Dash.cooldown * BodyStats.cooldownScale(character), Config.Dash.animSeconds)
end

local BLOCKED = {
	[Enum.HumanoidStateType.Dead] = true,
	[Enum.HumanoidStateType.Seated] = true,
	[Enum.HumanoidStateType.Swimming] = true,
	[Enum.HumanoidStateType.Climbing] = true,
	[Enum.HumanoidStateType.FallingDown] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
	[Enum.HumanoidStateType.Physics] = true,
	[Enum.HumanoidStateType.PlatformStanding] = true,
}

local function flat(v: Vector3): Vector3?
	local f = Vector3.new(v.X, 0, v.Z)
	if f.Magnitude < 1e-3 then
		return nil
	end
	return f.Unit
end

-- The time the current or last dash started, or nil if this character never dashed.
function Dash.startedAt(character: Model): number?
	return character:GetAttribute("DashStart") :: number?
end

-- True while the dash is pushing the character.
function Dash.isActive(character: Model, now: number): boolean
	local started = Dash.startedAt(character)
	return started ~= nil and now - started < Config.Dash.duration
end

-- `blocked` is true while another move (the roll) owns the character.
function Dash.step(rig: any, now: number, blocked: boolean): Vector3?
	local character: Model = rig.character
	local humanoid: Humanoid = rig.humanoid

	local held = rig.dashAction ~= nil and rig.dashAction:GetState() == true
	local wasHeld = character:GetAttribute("DashHeld") == true
	if held ~= wasHeld then
		character:SetAttribute("DashHeld", held)
	end

	local started = Dash.startedAt(character)
	if held and not wasHeld and not blocked then
		local ready = started == nil or now - started >= Dash.cooldown(character)
		-- (Humanoid.Health has no simulation access; the Dead state covers it.)
		-- It costs Config.Energy.dash, paid as it starts; with less it doesn't start.
		if ready and not BLOCKED[humanoid:GetState()] and Energy.canSpend(character, Config.Energy.dash) then
			local direction = flat(humanoid.MoveDirection) or flat(rig.root.CFrame.LookVector)
			if direction then
				started = now
				Energy.spend(character, Config.Energy.dash, now)
				character:SetAttribute("DashStart", now)
				character:SetAttribute("DashDir", direction)
			end
		end
	end

	if started ~= nil and now - started < Config.Dash.duration then
		local direction = character:GetAttribute("DashDir") :: Vector3?
		if direction then
			return direction * Config.Dash.speed
		end
	end
	return nil
end

return Dash
