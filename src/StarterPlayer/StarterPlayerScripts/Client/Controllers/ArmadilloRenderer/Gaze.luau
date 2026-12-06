--!strict
--[[
	ArmadilloRenderer.Gaze: Ironsides keeps its head steady on what it is
	watching (user, 2026-12-05, on why it looked off: its head rode every
	bend of the spine, so in the slam its face hit the sand). Animals hold
	the head level with the eyes on their target while the body heaves
	under it; the neck takes up the difference. A pose's own neck and head
	turns (a roar, a snarl, looking down the bore) go on top.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Armadillo = require(ReplicatedStorage.Shared.Monsters.Armadillo)
local ArmadilloMesh = require(ReplicatedStorage.Shared.Tables.ArmadilloMesh)

local Gaze = {}

local MESH = ArmadilloMesh :: any
local NECK = (MESH.bones.Neck.head :: Vector3) * Armadillo.SCALE

local TURN_RATE = 7 -- how quickly its head comes round onto its target (per second)
local MAX_YAW = 0.8 -- radians either way it turns its head after a target
local MAX_PITCH = 0.35 -- radians up or down
local MAX_BEND = 1.0 -- radians the neck bends against the body at most

export type Gaze = { aim: CFrame } -- where it is looking, in the ground's frame (eased)

function Gaze.new(): Gaze
	return { aim = CFrame.identity }
end

-- The look toward `target` (world) from its neck, in the ground's frame, within its neck's reach.
local function toward(base: CFrame, neck: Vector3, target: Vector3?): CFrame
	if target == nil then
		return CFrame.identity
	end
	local v = base:VectorToObjectSpace(target - neck)
	local level = Vector3.new(v.X, 0, v.Z).Magnitude
	if level < 1 then
		return CFrame.identity
	end
	local yaw = math.clamp(math.atan2(-v.X, -v.Z), -MAX_YAW, MAX_YAW)
	local pitch = math.clamp(math.atan2(v.Y, level), -MAX_PITCH, MAX_PITCH)
	return CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, 0)
end

-- Turns the neck (`deltas`, as Look's poseFor, whose solve gave `moves`) so
-- its head is held `weight` (0..1) of the way steady: level with the ground
-- and turned toward `target`, instead of carried wherever the chest goes.
function Gaze.steady(gaze: Gaze, deltas: { [string]: CFrame }, moves: { [string]: CFrame }, modelFrame: CFrame, base: CFrame, target: Vector3?, weight: number, dt: number)
	local chest = moves.Chest or CFrame.identity
	local wanted = toward(base, modelFrame * (chest * NECK), target)
	gaze.aim = gaze.aim:Lerp(wanted, 1 - math.exp(-TURN_RATE * dt))
	if weight <= 0 then
		return
	end
	-- The neck rides the chest's turn; held steady it would have the aim's instead (in the model's frame).
	local carried = chest.Rotation
	local held = carried:Lerp(modelFrame.Rotation:Inverse() * base.Rotation * gaze.aim, weight)
	local axis, angle = (held * carried:Inverse()):ToAxisAngle()
	if angle > math.pi then
		angle -= 2 * math.pi
	end
	if math.abs(angle) < 1e-5 or axis.Magnitude < 0.5 then
		return -- (already held as it should be; the axis of no turn is meaningless)
	end
	local bend = CFrame.fromAxisAngle(axis, math.clamp(angle, -MAX_BEND, MAX_BEND))
	deltas.Neck = (deltas.Neck or CFrame.identity) * bend
end

return Gaze
