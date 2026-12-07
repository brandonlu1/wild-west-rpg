--!strict
--[[
	Sprint: characters walk by default and run only while the sprint input
	is held. This only records the input as the "Sprinting" attribute (true,
	or nil when not);
	Momentum turns it into a ground speed (the run speed is reached over a
	moment, not at once), and Animate picks the walk or run clip from how fast
	the character is actually moving.

	Runs inside the simulation on the server and the predicting client, so
	the server decides the speed and a client can't just claim to be running.
	The attribute is also there for other code to read (HUD, stamina).
	A winded character (Energy, out of energy) doesn't run until it recovers,
	even with the input held.
]]

local Energy = require(script.Parent.Energy)

local Sprint = {}

-- Sprint held and moving, whatever the legs are doing.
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
	local sprinting = rig.sprintAction ~= nil
		and rig.sprintAction:GetState() == true
		and not Energy.isWinded(character)
	if sprinting ~= (character:GetAttribute("Sprinting") == true) then
		character:SetAttribute("Sprinting", sprinting or nil)
	end
end

return Sprint
