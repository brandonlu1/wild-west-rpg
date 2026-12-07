--!strict
--[[
	Facing: while the pistols are out (Fortnite style, Config.Aim) the character
	turns to face where its player's camera looks, the way shift lock does in
	other Roblox games, so shots go toward the centre of the screen. The
	condition (not while sprinting or rolling, ...) is in Movement/init.

	Runs inside the simulation on the server and the predicting client. The
	camera comes from Player:GetCameraState(): on the server it is the
	player's camera as sent with their input, so both sides agree.

	Attributes on the character (nil when off):
	  AimLock       true while this module holds Humanoid.AutoRotate off
	  Strafe        true while facing the camera (Animate reads it)

	Otherwise nothing here turns the character: it faces where it moves
	(Humanoid.AutoRotate).
]]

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
		end
		-- This write alone does not hold: the value the player's device has
		-- outside the simulation is applied again each step. The client's
		-- MovementController (Turning) holds it off there while AimLock is set.
		if humanoid.AutoRotate then
			humanoid.AutoRotate = false
		end
		if character:GetAttribute("AimLock") ~= true then
			character:SetAttribute("AimLock", true)
			character:SetAttribute("Strafe", true)
		end
	elseif character:GetAttribute("AimLock") == true then
		-- The roll, the slide and the Brand hold AutoRotate off for themselves; leave it to them.
		if
			character:GetAttribute("RollLock") ~= true
			and character:GetAttribute("SlideLock") ~= true
			and character:GetAttribute("BrandLock") ~= true
		then
			humanoid.AutoRotate = true
		end
		character:SetAttribute("AimLock", nil)
		character:SetAttribute("Strafe", nil)
	end
end

return Facing
