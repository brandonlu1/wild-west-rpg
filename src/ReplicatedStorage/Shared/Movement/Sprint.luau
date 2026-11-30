--!strict
--[[
	Sprint: characters walk by default and run only while the sprint input
	is held. It sets Humanoid.WalkSpeed to Config.Speed.walk or Config.Speed.run;
	Animate picks the walk or run clip from how fast the character is moving.

	Runs inside the simulation on the server and the predicting client, so
	the server decides the speed and a client can't just claim to be running.
	The "Sprinting" attribute is there for other code to read (HUD, stamina).
]]

local Config = require(script.Parent.Config)

local Sprint = {}

-- Sprint held and moving, whatever the legs are doing (Crouch reads this to
-- tell a slide from a crouch).
function Sprint.wantsRun(rig: any): boolean
	return rig.character:GetAttribute("Sprinting") == true and rig.humanoid.MoveDirection.Magnitude > 0.1
end

-- True while the character is actually running: sprint held and moving, and
-- not sliding or crouched. Holding sprint while standing still doesn't count.
function Sprint.isRunning(rig: any): boolean
	local character: Model = rig.character
	return Sprint.wantsRun(rig)
		and character:GetAttribute("Sliding") ~= true
		and character:GetAttribute("Crouched") ~= true
end

function Sprint.step(rig: any)
	local character: Model = rig.character
	local humanoid: Humanoid = rig.humanoid

	local sprinting = rig.sprintAction ~= nil and rig.sprintAction:GetState() == true
	if sprinting ~= (character:GetAttribute("Sprinting") == true) then
		character:SetAttribute("Sprinting", sprinting)
	end

	local speed = if sprinting then Config.Speed.run else Config.Speed.walk
	if humanoid.WalkSpeed ~= speed then
		humanoid.WalkSpeed = speed
	end
end

return Sprint
