--!strict
--[[
	ArmadilloRenderer.Arms: Ironsides' paws reaching for things (Limb): the
	right one holding the cannon's barrel still as it kicks, swings and
	droops; both on the cannon to hoist it or pick it up; the claws driven
	into the sand in the slam (user, 2026-12-05: in the slam its face, not
	its claws, hit the ground).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Armadillo = require(ReplicatedStorage.Shared.Monsters.Armadillo)
local ArmadilloMesh = require(ReplicatedStorage.Shared.Tables.ArmadilloMesh)
local Limb = require(script.Parent.Limb)

local Arms = {}

local MESH = ArmadilloMesh :: any
local S = Armadillo.SCALE

export type Side = "L" | "R"

type Arm = {
	upper: string,
	fore: string,
	shoulder: Vector3, -- its joints at rest, in the model's frame
	wrist: Vector3,
	upperLength: number,
	foreLength: number,
	upperDir: Vector3, -- its bones' directions at rest
	foreDir: Vector3,
	elbowOut: Vector3, -- which way the elbow sticks out at rest
}

local function arm(side: Side): Arm
	local upper, fore = "UpperArm" .. side, "Forearm" .. side
	local shoulder = (MESH.bones[upper].head :: Vector3) * S
	local elbow = (MESH.bones[fore].head :: Vector3) * S
	local wrist = (MESH.bones["Paw" .. side].head :: Vector3) * S
	return {
		upper = upper,
		fore = fore,
		shoulder = shoulder,
		wrist = wrist,
		upperLength = (elbow - shoulder).Magnitude,
		foreLength = (wrist - elbow).Magnitude,
		upperDir = (elbow - shoulder).Unit,
		foreDir = (wrist - elbow).Unit,
		elbowOut = elbow - shoulder,
	}
end

local ARMS: { [Side]: Arm } = { L = arm("L"), R = arm("R") }

-- Where the right paw holds the cannon at rest (model frame): its wrist; the cannon's own moves carry it.
Arms.GRIP = ARMS.R.wrist

-- Turns one arm (`deltas`, as Look's poseFor, whose solve gave `moves`) so
-- its wrist reaches `target` (model frame), `weight` of the way from the
-- pose's own turns. Returns the forearm's turn once it reaches (model
-- frame), for laying the paw.
function Arms.reach(deltas: { [string]: CFrame }, moves: { [string]: CFrame }, side: Side, target: Vector3, weight: number): CFrame
	if weight <= 0 then
		return CFrame.identity
	end
	local info = ARMS[side]
	local chest = moves.Chest or CFrame.identity
	local shoulder = chest * info.shoulder
	local elbow, reached = Limb.bend(shoulder, target, info.upperLength, info.foreLength, chest:VectorToWorldSpace(info.elbowOut))
	local upperTurn = Limb.between(chest:VectorToWorldSpace(info.upperDir), (elbow - shoulder).Unit)
	local foreTurn = Limb.between((upperTurn * chest.Rotation):VectorToWorldSpace(info.foreDir), (reached - elbow).Unit)
	deltas[info.upper] = (deltas[info.upper] or CFrame.identity):Lerp(upperTurn, weight)
	deltas[info.fore] = (deltas[info.fore] or CFrame.identity):Lerp(foreTurn, weight)
	return foreTurn * upperTurn * chest.Rotation
end

-- The right paw holding the cannon (`carried`: the chest's move and the
-- cannon's turn in its arm): the arm reaches the barrel and the paw is
-- turned with it, so the claws stay hooked where they are under it.
function Arms.hold(deltas: { [string]: CFrame }, moves: { [string]: CFrame }, carried: CFrame)
	local fore = Arms.reach(deltas, moves, "R", carried * Arms.GRIP, 1)
	deltas.PawR = carried.Rotation * fore.Rotation:Inverse()
end

return Arms
