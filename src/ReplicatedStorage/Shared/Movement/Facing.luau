--!strict
--[[
	Facing: while the guns are up (aiming, or just after a shot) the character
	turns to face where its player's camera looks, the way shift lock does in
	other Roblox games, so shots go toward the centre of the screen.

	Runs inside the simulation on the server and the predicting client. The
	camera comes from Player:GetCameraState(): on the server it is the
	player's camera as sent with their input, so both sides agree.

	Attributes on the character:
	  AimLock   true while this module holds Humanoid.AutoRotate off
	  Strafe    true while facing the camera (Animate reads it)
	  AimPitch  how far up (+) or down (-) the camera looks, whole degrees,
	            clamped to Config.Aim.maxPitch; clients bend the upper body by it
]]

local Config = require(script.Parent.Config)

local Facing = {}

function Facing.step(rig: any, locked: boolean)
	local character: Model = rig.character
	local humanoid: Humanoid = rig.humanoid

	if locked then
		local state = rig.player:GetCameraState()
		local camera = state and state.CFrame
		if camera then
			local look = camera.LookVector
			local flat = Vector3.new(look.X, 0, look.Z)
			if flat.Magnitude > 1e-3 then
				local position = rig.root.CFrame.Position
				rig.root.CFrame = CFrame.lookAt(position, position + flat.Unit)
			end
			-- Whole degrees, so the server and the client land on the same number.
			local pitch = math.floor(math.deg(math.asin(math.clamp(look.Y, -1, 1))) + 0.5)
			pitch = math.clamp(pitch, -Config.Aim.maxPitch, Config.Aim.maxPitch)
			if character:GetAttribute("AimPitch") ~= pitch then
				character:SetAttribute("AimPitch", pitch)
			end
		end
		if humanoid.AutoRotate then
			humanoid.AutoRotate = false
		end
		if character:GetAttribute("AimLock") ~= true then
			character:SetAttribute("AimLock", true)
			character:SetAttribute("Strafe", true)
		end
	elseif character:GetAttribute("AimLock") == true then
		-- The roll holds AutoRotate off for itself; leave it to the roll.
		if character:GetAttribute("RollLock") ~= true then
			humanoid.AutoRotate = true
		end
		character:SetAttribute("AimLock", false)
		character:SetAttribute("Strafe", false)
		character:SetAttribute("AimPitch", 0)
	end
end

return Facing
