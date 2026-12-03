--!strict
--[[
	Coat (client): the Judge's duster tails fly out behind him (user,
	2026-12-03: "instead of warping to his body, it should fly behind as if
	he's super fast"). They hang from his waist, each on its own joint
	(Shared.Tables.JudgeMesh.joints with `coat`: per side a flap down the
	outer side, a tail down the back, and the tail's lower half). No clip
	poses them: every frame each points into the wind he makes as he moves
	(Judge.COAT), hanging straight down when he is still, streaming back as
	he runs, trailing below him as he springs and flying up as he drops. The
	hem never goes into the ground (a deep crouch spreads the tails out
	behind), the tails pass behind his knees and heels and the flaps outside
	them; they settle with no overshoot and flutter a little at speed.

	Motor6D.Transform is set after the animation step (RunService
	PreSimulation, from JudgeRenderer), so it is this device's own.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Judge = require(ReplicatedStorage.Shared.Monsters.Judge)
local JudgeMesh = require(ReplicatedStorage.Shared.Tables.JudgeMesh)

local C = Judge.COAT
local NEAR = 300 -- studs from the camera: past this, the coat is left as it was
local RETRY = 1 -- seconds between looks for the coat's joints before he is dressed
local SHIN = 1.05 -- R6 studs from the knee down to the sole
local LEG = 0.54 -- R6 studs from the leg's middle to its back and outer faces
local FLAP_WIDTH = 1.2 -- R6 studs from a side flap's front edge (its hinge) to its back edge

type Tail = { motor: Motor6D, length: number, rx: number, rz: number, phase: number }
type Side = { side: number, flap: Tail, back: Tail, tail: Tail, shin: BasePart? }

local Coat = {}

local function rad(degrees: number): number
	return math.rad(degrees)
end

-- His coat's joints, per side; nil until he is dressed.
local function find(model: Model): { Side }?
	local found: { [string]: Tail } = {}
	local count = 0
	for i, joint in JudgeMesh.joints do
		if joint.coat == nil then
			continue
		end
		local from = model:FindFirstChild(joint.from)
		local motor = from and from:FindFirstChild(joint.part)
		if motor == nil or not motor:IsA("Motor6D") then
			return nil
		end
		found[(joint.coat :: string) .. (joint.side or 1)] = { motor = motor, length = joint.length or 1, rx = 0, rz = 0, phase = i * 1.7 }
		count += 1
	end
	if count == 0 then
		return nil
	end
	local sides = {}
	for _, side in { 1, -1 } do
		local flap, back, tail = found["side" .. side], found["back" .. side], found["tail" .. side]
		if flap and back and tail then
			local shin = model:FindFirstChild(if side == 1 then "JudgeRightShin" else "JudgeLeftShin")
			table.insert(sides, {
				side = side,
				flap = flap,
				back = back,
				tail = tail,
				shin = if shin and shin:IsA("BasePart") then shin else nil,
			})
		end
	end
	return sides
end

-- Turns a tail toward its target, quickly but with no overshoot.
local function settle(tail: Tail, rx: number, rz: number, follow: number)
	tail.rx += (rx - tail.rx) * follow
	tail.rz += (rz - tail.rz) * follow
	tail.motor.Transform = CFrame.Angles(tail.rx, 0, tail.rz)
end

function Coat.update(look: any, dt: number, now: number)
	local model = look.model
	if look.coat == nil then
		if (look.coatTry or 0) > now then
			return
		end
		look.coatTry = now + RETRY
		look.coat = find(model)
		if look.coat == nil then
			return
		end
	end
	local torso = model:FindFirstChild("Torso")
	if torso == nil or not torso:IsA("BasePart") then
		return
	end
	local camera = Workspace.CurrentCamera
	if camera and (camera.CFrame.Position - torso.Position).Magnitude > NEAR then
		return
	end
	local frame = torso.CFrame
	local scale = torso.Size.Y / 2 -- R6 size to studs (the torso is 2 tall)
	local clear = C.clearLegs * scale
	local velocity = look.root.AssemblyLinearVelocity
	local speed = math.clamp(velocity.Magnitude / C.full, 0, 1.3)
	local ground = (look.root.CFrame * CFrame.new(0, -Judge.ROOT_Y, 0)).Position.Y + C.clear * scale
	local wind = Vector3.new(0, -C.gust, 0) - velocity
	local follow = 1 - math.exp(-C.follow * math.min(dt, 0.1))
	local function wave(phase: number): number
		return rad(C.flutter[1]) * math.sin(now * C.flutterRate[1] + phase)
			+ rad(C.flutter[2]) * math.sin(now * C.flutterRate[2] + phase * 1.3)
	end
	for _, side in look.coat :: { Side } do
		local back, flap, s = side.back, side.flap, side.side
		local pivot = (back.motor.Part0 :: BasePart).CFrame * back.motor.C0
		local length = back.length * scale

		-- Into the wind, but the hem stays off the ground.
		local d = if wind.Magnitude > 1e-3 then wind.Unit else Vector3.new(0, -1, 0)
		if pivot.Position.Y + length * d.Y < ground then
			local dy = math.clamp((ground - pivot.Position.Y) / length, -1, 1)
			local h = Vector3.new(d.X, 0, d.Z)
			if h.Magnitude < 0.05 then
				h = Vector3.new(-frame.LookVector.X, 0, -frame.LookVector.Z) -- straight out behind him
			end
			h = if h.Magnitude > 1e-3 then h.Unit else Vector3.zAxis
			local r = math.sqrt(math.max(0, 1 - dy * dy))
			d = Vector3.new(h.X * r, dy, h.Z * r)
		end
		local dl = frame:VectorToObjectSpace(d)
		local rx = -math.atan2(dl.Z, -dl.Y)
		if rx > math.pi / 2 then
			rx -= 2 * math.pi -- wind from below: up behind him, not forward
		end
		local rz = math.asin(math.clamp(dl.X, -0.5, 0.5))

		-- The tail passes behind this side's knee and heel, the flap outside them.
		local needBack, needOut = -math.huge, -math.huge
		local shin = side.shin
		if shin then
			local backAt, flapAt = back.motor.C0.Position, flap.motor.C0.Position
			for _, y in { 0, -SHIN } do
				local behind = frame:PointToObjectSpace((shin.CFrame * CFrame.new(0, y * scale, LEG * scale)).Position) - backAt
				if behind.Y < 0 then
					needBack = math.max(needBack, math.atan2(behind.Z + clear, -behind.Y))
				end
				local outside = frame:PointToObjectSpace((shin.CFrame * CFrame.new(s * LEG * scale, y * scale, 0)).Position) - flapAt
				if outside.Y < 0 then
					needOut = math.max(needOut, math.atan2(s * outside.X + clear, -outside.Y))
				end
			end
		end
		rx = math.min(rx + speed * wave(back.phase), -needBack)
		settle(back, math.clamp(rx, -rad(C.backMost), rad(C.forwardMost)), rz + s * rad(4) * speed, follow)

		local tail = side.tail
		settle(tail, math.clamp(-rad(C.curl) * speed + 1.5 * speed * wave(tail.phase + 1.1), -rad(60), rad(10)), 0, follow)

		-- The flap sweeps back after the tail (hinged at its front top corner, so
		-- its top slides up over the duster's side, never off his waist), flared
		-- out past his leg, and tipped further back while its hem would be in
		-- the ground.
		local flare = math.clamp(math.max(rad(C.flare) * math.min(speed, 1), needOut), 0, rad(60))
		local flapRx = math.clamp(back.rx * C.sideBack, -rad(C.sideBackMost), rad(5))
		local flapAt = frame * flap.motor.C0
		local width = FLAP_WIDTH * scale
		for _ = 1, 16 do
			local turned = flapAt * CFrame.Angles(flapRx, 0, s * flare)
			local low = math.min((turned * Vector3.new(0, -length, 0)).Y, (turned * Vector3.new(0, -length, width)).Y)
			if low >= ground or flapRx <= -rad(C.sideBackMost) then
				break
			end
			flapRx = math.max(flapRx - rad(5), -rad(C.sideBackMost))
		end
		settle(flap, flapRx, s * (flare + 0.5 * speed * wave(flap.phase)), follow)
	end
end

return Coat
