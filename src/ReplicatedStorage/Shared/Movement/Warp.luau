--!strict
--[[
	Warp: moves a character somewhere else at once (the Judge's fight moves
	everyone into his hall behind a black screen, and back out after).

	Under Server Authority a server-side PivotTo of a player's character did
	not move the client predicting it (an earlier test), so the move happens
	inside the shared simulation step instead, like Knock: the server sets
	attributes from outside the simulation with Warp.give, and Warp.step
	(both sides, first thing each step) puts the root there once per warp.
	State is in attributes on the character, so a rollback replays it:
	  WarpTo    the CFrame to stand at (the root's)
	  WarpId    a number, new for each warp
	  WarpDone  the WarpId this character has already been moved for
]]

local Warp = {}

local counter = 0

-- Server only, outside the simulation.
function Warp.give(character: Model, to: CFrame)
	counter += 1
	character:SetAttribute("WarpTo", to)
	character:SetAttribute("WarpId", counter + os.clock() % 1) -- new each time, even across server restarts' leftovers
end

-- Inside the simulation, every step. True on the step it moved the root.
function Warp.step(rig: any): boolean
	local character: Model = rig.character
	local id = character:GetAttribute("WarpId")
	if id == nil or id == character:GetAttribute("WarpDone") then
		return false
	end
	local to = character:GetAttribute("WarpTo")
	character:SetAttribute("WarpDone", id)
	if typeof(to) ~= "CFrame" then
		return false
	end
	rig.root.CFrame = to
	rig.root.AssemblyLinearVelocity = Vector3.zero
	return true
end

return Warp
