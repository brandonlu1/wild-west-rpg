--!strict
--[[
	Dash: a quick burst in any direction every Config.Dash.cooldown seconds.
	No invincibility, so PvP stays readable (Tools and weapons page).

	Runs inside the simulation on the server and the predicting client. State
	that must survive a rollback is in attributes on the character:
	  DashHeld   was the dash input down last frame (to catch the press edge)
	  DashStart  time() the current or last dash began
	  DashDir    flat unit direction of that dash

	The push is a LinearVelocity on the root with no vertical force, so gravity
	and jumps still work during a dash.
]]

local Config = require(script.Parent.Config)

local Dash = {}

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

function Dash.step(rig: any, now: number)
	local character: Model = rig.character
	local humanoid: Humanoid = rig.humanoid
	local push: LinearVelocity = rig.push

	local held = rig.dashAction ~= nil and rig.dashAction:GetState() == true
	local wasHeld = character:GetAttribute("DashHeld") == true
	if held ~= wasHeld then
		character:SetAttribute("DashHeld", held)
	end

	local started = Dash.startedAt(character)
	if held and not wasHeld then
		local ready = started == nil or now - started >= Config.Dash.cooldown
		-- (Humanoid.Health has no simulation access; the Dead state covers it.)
		if ready and not BLOCKED[humanoid:GetState()] then
			local direction = flat(humanoid.MoveDirection) or flat(rig.root.CFrame.LookVector)
			if direction then
				started = now
				character:SetAttribute("DashStart", now)
				character:SetAttribute("DashDir", direction)
			end
		end
	end

	local pushing = started ~= nil and now - started < Config.Dash.duration
	if pushing then
		local direction = character:GetAttribute("DashDir") :: Vector3?
		if direction then
			push.VectorVelocity = direction * Config.Dash.speed
		else
			pushing = false
		end
	end
	if push.Enabled ~= pushing then
		push.Enabled = pushing
	end
end

return Dash
