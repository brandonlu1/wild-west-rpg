--!strict
--[[
	ArmadilloRenderer.Cannon: Ironsides working its muzzle-loader (user,
	2026-12-04: "make an animation for the boss loading the cannon with a
	cannon ball, and then another one of it firing"). Timings are Shared
	Monsters/Armadillo CANNON, the server's too.

	Loading each shot: the left paw pulls a ball off the bandolier on its
	chest, it rears back so the muzzle tips up, the paw carries the ball over
	the mouth and drops it down the bore, punches it home, and it levels out.
	Then the fuse fizzes while it aims; it braces, head turned away; the shot
	kicks the cannon up in its arm and the whole body back.

	Everything is in the model's frame (Look's): turns about the joints in the
	model's axes, points at game size.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Armadillo = require(ReplicatedStorage.Shared.Monsters.Armadillo)
local ArmadilloMesh = require(ReplicatedStorage.Shared.Tables.ArmadilloMesh)
local Ease = require(script.Parent.Ease)

local Cannon = {}

local MESH = ArmadilloMesh :: any
local S = Armadillo.SCALE
local C = Armadillo.CANNON
local UP = Vector3.yAxis
local smoothstep, window = Ease.smoothstep, Ease.window

-- Shares of the load (0 as it reaches for a ball, 1 levelled again).
local LOAD = {
	reach = { 0, 0.16, 0.86, 1 }, -- the left paw away from the ground and back
	carry = { 0.24, 0.52 }, -- from the bandolier up over the muzzle
	tip = { 0.18, 0.5, 0.82, 1 }, -- rearing back, the muzzle tipped up
	held = 0.14, -- the ball in its paw from here ...
	drop = { 0.54, 0.64 }, -- ... dropped down the bore over this
	punch = { 0.66, 0.84 }, -- the fist driven into the mouth and out
}
local TIP = 0.42 -- radians it rears back to tip the muzzle up
local LOOK_DOWN = 0.25 -- radians its head bows to watch the ball go in
local BRACE = 0.3 -- seconds before each shot it braces
local BRACE_FLINCH = 0.3 -- radians its head turns away from the blast
local KICK = 0.5 -- seconds the recoil takes to settle
local KICK_ATTACK = 0.06 -- seconds to the recoil's peak
local GUN_KICK = 0.22 -- radians the cannon jumps up in its arm
local OVER_MUZZLE = 2.2 -- studs out of the mouth the ball is held before it drops
local PUNCH_IN = 0.4 -- studs out of the mouth the fist reaches
local DOWN_BORE = 1.5 -- studs into the bore the ball is last seen
local ELBOW_OUT = Vector3.new(-1, -0.5, 0.4) -- the left elbow bends out and down
local BANDOLIER_GRAB = Vector3.new(-2.2, 0.8, -2.4) -- from the bandolier's middle: its front, on the left

local function boneEnds(name: string): (Vector3, Vector3)
	local bone = MESH.bones[name]
	return (bone.head :: Vector3) * S, (bone.tail :: Vector3) * S
end

local UPPER_HEAD, UPPER_TAIL = boneEnds("UpperArmL")
local FORE_HEAD, FORE_TAIL = boneEnds("ForearmL")
local PAW_HEAD, PAW_TAIL = boneEnds("PawL")
local UPPER = (UPPER_TAIL - UPPER_HEAD).Magnitude
local FORE = (FORE_TAIL - FORE_HEAD).Magnitude
local PAW = (PAW_TAIL - PAW_HEAD).Magnitude
-- The cannon turns in its arm about where it is clamped: the back of the barrel.
local CLAMP = ((MESH.rigid.Cannon.at :: Vector3) + Vector3.new(0, 0, (MESH.rigid.Cannon.size :: Vector3).Z * 0.35)) * S
local BANDOLIER = (MESH.rigid.Bandolier.at :: Vector3) * S + BANDOLIER_GRAB
local MUZZLE = (MESH.muzzle :: Vector3) * S
local AXIS = (MESH.cannonAxis :: Vector3).Unit
local FUSE = (MESH.rigid.Spark.at :: Vector3) * S

export type Pose = {
	shot: number, -- the shot being loaded, aimed or fired
	torso: number, -- extra turns (radians) about the model's X: + rears back
	neck: number,
	head: number,
	headYaw: number,
	body: CFrame, -- the whole body's offset
	gun: number, -- radians the cannon has kicked up in its arm
	reach: number, -- 0..1 how far the left paw has come over from the ground
	carry: number, -- 0..1 from the bandolier to over the muzzle
	punch: number, -- 0..1 the fist into the mouth
	ball: number?, -- the ball being loaded: nil not shown, 0 in the paw ... 1 down the bore
	fuse: number, -- 0..1 how hard the fuse fizzes
}

-- Its pose `t` seconds into a cannon move of `count` shots.
function Cannon.pose(t: number, count: number): Pose
	local cycle = Armadillo.shotCycle(count)
	local load = Armadillo.loadTime(count)
	local i = math.clamp(math.floor(t / cycle) + 1, 1, count)
	local into = t - Armadillo.loadAt(i, count)
	local p: Pose = {
		shot = i,
		torso = 0,
		neck = 0,
		head = 0,
		headYaw = 0,
		body = CFrame.identity,
		gun = 0,
		reach = 0,
		carry = 0,
		punch = 0,
		ball = nil,
		fuse = 0,
	}

	-- The recoil of each shot, still settling as the next load begins.
	for k = 1, count do
		local since = t - Armadillo.shotFire(k, count)
		if since >= 0 and since < KICK then
			local kick = if since < KICK_ATTACK then since / KICK_ATTACK else 1 - smoothstep((since - KICK_ATTACK) / (KICK - KICK_ATTACK))
			p.body *= CFrame.new(0, 0.3 * kick, C.recoil * kick)
			p.torso += 0.18 * kick
			p.head += 0.12 * kick
			p.gun += GUN_KICK * kick
		end
	end

	if into < load then
		local u = into / load
		p.reach = window(u, LOAD.reach[1], LOAD.reach[2], LOAD.reach[3], LOAD.reach[4])
		p.carry = smoothstep((u - LOAD.carry[1]) / (LOAD.carry[2] - LOAD.carry[1]))
		local tip = window(u, LOAD.tip[1], LOAD.tip[2], LOAD.tip[3], LOAD.tip[4])
		p.torso += TIP * tip
		p.head -= LOOK_DOWN * tip
		p.neck -= 0.1 * tip
		if u >= LOAD.held and u < LOAD.drop[2] then
			p.ball = math.clamp((u - LOAD.drop[1]) / (LOAD.drop[2] - LOAD.drop[1]), 0, 1)
		end
		if u >= LOAD.punch[1] and u < LOAD.punch[2] then
			p.punch = math.sin(math.pi * (u - LOAD.punch[1]) / (LOAD.punch[2] - LOAD.punch[1]))
		end
	elseif into < Armadillo.shotCycle(count) then
		local aiming = into - load
		p.fuse = smoothstep(aiming / C.aim)
		local brace = smoothstep((aiming - (C.aim - BRACE)) / BRACE)
		p.body *= CFrame.new(0, -0.4 * brace, 0)
		p.torso -= 0.06 * brace
		p.headYaw += BRACE_FLINCH * brace
	end
	return p
end

-- When loading shot `i` reaches its sounds: the ball dropping in, the punch.
function Cannon.dropAt(i: number, count: number): number
	return Armadillo.loadAt(i, count) + Armadillo.loadTime(count) * LOAD.drop[2]
end

function Cannon.punchAt(i: number, count: number): number
	return Armadillo.loadAt(i, count) + Armadillo.loadTime(count) * (LOAD.punch[1] + LOAD.punch[2]) / 2
end

-- The cannon's kick, about its clamp (the model's frame, before the torso's move).
function Cannon.gunFrame(kick: number): CFrame
	return CFrame.new(CLAMP) * CFrame.Angles(kick, 0, 0) * CFrame.new(-CLAMP)
end

-- How much of the cannon's kick is on it (0..1): its stumble back follows this.
function Cannon.kickShare(pose: Pose): number
	return pose.gun / GUN_KICK
end

function Cannon.isGun(pieceName: string): boolean
	return pieceName == "Cannon" or pieceName == "Spark"
end

-- The muzzle's mouth and the way it points, and the fuse, carried by the torso and the kick.
function Cannon.muzzle(torsoMove: CFrame, gun: CFrame): (Vector3, Vector3)
	local frame = torsoMove * gun
	return frame * MUZZLE, frame:VectorToWorldSpace(AXIS)
end

function Cannon.fuse(torsoMove: CFrame, gun: CFrame): Vector3
	return torsoMove * gun * FUSE
end

-- The turn that takes direction `from` onto `to` (both unit).
local function between(from: Vector3, to: Vector3): CFrame
	local axis = from:Cross(to)
	local s = axis.Magnitude
	if s < 1e-6 then
		return CFrame.identity
	end
	return CFrame.fromAxisAngle(axis / s, math.atan2(s, from:Dot(to)))
end

-- Turns the left arm (deltas, as Look's poseFor) so the paw's tip reaches
-- where the pose has it: the bandolier, over the muzzle, the fist into the
-- mouth; blended by how far it has come over (reach).
function Cannon.reach(deltas: { [string]: CFrame }, torsoMove: CFrame, pose: Pose)
	if pose.reach <= 0 then
		return
	end
	local mouth, axis = Cannon.muzzle(torsoMove, Cannon.gunFrame(pose.gun))
	local target = (torsoMove * BANDOLIER):Lerp(mouth + axis * OVER_MUZZLE, pose.carry):Lerp(mouth + axis * PUNCH_IN, pose.punch)
	local shoulder = torsoMove * UPPER_HEAD
	local wrist = target - (target - shoulder).Unit * PAW * 0.6 -- (the paw's tip at the target)
	local span = wrist - shoulder
	local along = span.Unit
	local d = math.clamp(span.Magnitude, math.abs(UPPER - FORE) + 0.05, UPPER + FORE - 0.05)
	local pole = torsoMove:VectorToWorldSpace(ELBOW_OUT)
	pole -= along * pole:Dot(along)
	pole = if pole.Magnitude > 1e-4 then pole.Unit else UP
	local cosA = (UPPER * UPPER + d * d - FORE * FORE) / (2 * UPPER * d)
	local elbow = shoulder + along * (UPPER * cosA) + pole * (UPPER * math.sqrt(math.max(0, 1 - cosA * cosA)))
	local upperTurn = between(torsoMove:VectorToWorldSpace((UPPER_TAIL - UPPER_HEAD).Unit), (elbow - shoulder).Unit)
	local foreRest = (upperTurn * torsoMove.Rotation):VectorToWorldSpace((FORE_TAIL - FORE_HEAD).Unit)
	local foreTurn = between(foreRest, ((shoulder + along * d) - elbow).Unit)
	deltas.UpperArmL = CFrame.identity:Lerp(upperTurn, pose.reach)
	deltas.ForearmL = CFrame.identity:Lerp(foreTurn, pose.reach)
end

-- Where the ball being loaded is: at the paw's tip, then down into the bore.
function Cannon.ballAt(moves: { [string]: CFrame }, torsoMove: CFrame, pose: Pose): Vector3?
	local share = pose.ball
	if share == nil then
		return nil
	end
	local paw = moves.PawL or CFrame.identity
	local mouth, axis = Cannon.muzzle(torsoMove, Cannon.gunFrame(pose.gun))
	return (paw * PAW_TAIL):Lerp(mouth - axis * DOWN_BORE, share)
end

return Cannon
