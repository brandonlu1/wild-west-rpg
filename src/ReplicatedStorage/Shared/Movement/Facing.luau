--!strict
--[[
	Facing: while the guns are up (aiming, or just after a shot) the character
	turns to face where its player's camera looks, the way shift lock does in
	other Roblox games, so shots go toward the centre of the screen.

	Runs inside the simulation on the server and the predicting client. The
	camera comes from Player:GetCameraState(): on the server it is the
	player's camera as sent with their input, so both sides agree.

	Attributes on the character:
	  AimLock       true while this module holds Humanoid.AutoRotate off
	  Strafe        true while facing the camera (Animate reads it)
	  FreeCam       the camera style: true is the anime "free" style, false the
	                shooter "shoulder" style, nil is Config.Aim.startStyle
	  CamStyleHeld  was the CamStyle input down last frame (press edge)

	In the free style nothing here turns the character: it keeps facing where
	it moves (Humanoid.AutoRotate), and there is no aiming (Gun.step).
]]

local Config = require(script.Parent.Config)

local Facing = {}

function Facing.isFree(character: Model): boolean
	local free = character:GetAttribute("FreeCam") :: boolean?
	if free == nil then
		return Config.Aim.startStyle == "free"
	end
	return free
end

-- The CamStyle input (V) switches between the two styles on each press.
function Facing.styleStep(rig: any)
	local character: Model = rig.character
	local held = rig.camStyleAction ~= nil and rig.camStyleAction:GetState() == true
	local wasHeld = character:GetAttribute("CamStyleHeld") == true
	if held ~= wasHeld then
		character:SetAttribute("CamStyleHeld", held)
	end
	if held and not wasHeld then
		character:SetAttribute("FreeCam", not Facing.isFree(character))
	end
end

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
		-- The roll and the slide hold AutoRotate off for themselves; leave it to them.
		if character:GetAttribute("RollLock") ~= true and character:GetAttribute("SlideLock") ~= true then
			humanoid.AutoRotate = true
		end
		character:SetAttribute("AimLock", false)
		character:SetAttribute("Strafe", false)
	end
end

return Facing
