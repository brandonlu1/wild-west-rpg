--!strict
--[[
	Ride: a player in the saddle drives the horse (2026-12-01). Runs inside
	BindToSimulation on the server and on the rider's own device, so the
	horse is predicted with the rider (the SeatWeld makes them one assembly).

	The rider's move input (Humanoid.MoveDirection, camera-relative as on
	foot) steers through Horse.steer; Sprint (Left Shift) gallops while there
	is stamina. Roll (E / gamepad B), which does nothing else in the saddle,
	asks the horse to rear: each press bumps RideRear on the rider and the
	server's Horses service performs it (the horse is Held still meanwhile).
	The horse's own Humanoid stands still (WalkSpeed 0, set by
	the server's Horses service on mounting) and its hull's StridePush
	carries it; the turn is written to the hull's CFrame.

	State that must survive a rollback lives on the rider's character:
	RideStamina, RideWinded and RideRearHeld (true or nil), RideRear. Only while
	riding: jumping out of the seat dismounts (Roblox's own seat rule) and the
	Horses service clears them, so the rear's press edge keeps its own
	attribute instead of a bit in Presses.

	`rig.mount` is filled outside the simulation, when the humanoid's SeatPart
	changes (Movement.init), because Instance.Parent has no simulation access.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Horse = require(ReplicatedStorage.Shared.Mounts.Horse)

local Ride = {}

export type Mount = {
	seat: BasePart,
	model: Model,
	hull: BasePart,
	push: LinearVelocity,
}

-- The horse under this seat, if it is a saddle. Outside the simulation.
function Ride.find(seat: Instance?): Mount?
	if seat == nil or not seat:IsA("BasePart") or seat:GetAttribute(Horse.SEAT_ATTRIBUTE) ~= true then
		return nil
	end
	local model = seat.Parent
	if model == nil or not model:IsA("Model") then
		return nil
	end
	local hull = model:FindFirstChild("HumanoidRootPart")
	local push = hull and hull:FindFirstChild("StridePush")
	if hull == nil or not hull:IsA("BasePart") or push == nil or not push:IsA("LinearVelocity") then
		return nil
	end
	return { seat = seat, model = model, hull = hull, push = push }
end

function Ride.isRiding(rig: any): boolean
	return rig.mount ~= nil and rig.humanoid:GetState() == Enum.HumanoidStateType.Seated
end

function Ride.step(rig: any, dt: number)
	local mount: Mount = rig.mount
	local character: Model = rig.character
	local hull = mount.hull

	local stamina = (character:GetAttribute("RideStamina") :: number?) or Horse.STAMINA.max
	local winded = character:GetAttribute("RideWinded") == true
	local sprint = rig.sprintAction
	local wantsGallop = sprint ~= nil and sprint:GetState() == true

	local rearKey = rig.rollAction
	local rearHeld = rearKey ~= nil and rearKey:GetState() == true
	if rearHeld ~= (character:GetAttribute("RideRearHeld") == true) then
		character:SetAttribute("RideRearHeld", rearHeld or nil)
		if rearHeld then
			character:SetAttribute("RideRear", ((character:GetAttribute("RideRear") :: number?) or 0) + 1)
		end
	end

	local move = rig.humanoid.MoveDirection
	if mount.model:GetAttribute("Held") == true then
		move = Vector3.zero -- rearing: it stays where it stands
	end
	local gallop = wantsGallop and not winded and move.Magnitude > 0.05
	local velocity, turned, speed = Horse.steer(hull.CFrame, hull.AssemblyLinearVelocity, move, gallop, dt)
	hull.CFrame = turned

	local push = mount.push
	push.VectorVelocity = velocity
	if not push.Enabled then
		push.Enabled = true
	end

	stamina, winded = Horse.breathe(stamina, winded, gallop and speed > Horse.SPEED.trot, dt)
	character:SetAttribute("RideStamina", stamina)
	if (character:GetAttribute("RideWinded") == true) ~= winded then
		character:SetAttribute("RideWinded", winded or nil)
	end
end

return Ride
