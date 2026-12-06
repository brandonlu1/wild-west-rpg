--!strict
--[[
	SlitherWind: sand kicked up and blown back along Old Rattlebarrel's body
	as it slithers (user, 2026-12-03: "can we add some wind effects when it
	slithers"). Physical, as the game's dust is (MovementController's running
	dust: Roblox's own smoke texture tinted sand), at a few points down the
	body where it lies on the sand:
	  Puffs    sand pushed out of the outside of each bend (a snake drives
	           itself along off the sides of its curves), swelling, drifting
	           back and settling
	  Streaks  low, thin streaks of sand blown back the way it came: the wind
	           of its passing
	Both grow with its speed (none below WIND.from studs a second, flat out
	from WIND.full: a charge throws up the most), and none while it is in
	the air or lying still.

	  SlitherWind.new(): State
	  SlitherWind.update(w, joints, ahead, speed, ground, airborne, dt)
	      joints: the spine's points, the head end first (Look's joints,
	      0..SnakeBoss.SEGMENTS); ahead: which way it heads (flat, unit);
	      speed: studs a second it slithers
	  SlitherWind.hide(w)        stops at once (the boss hidden)
	  SlitherWind.destroy(w)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local SnakeBoss = require(ReplicatedStorage.Shared.Monsters.SnakeBoss)
local SmokeFx = require(script.Parent.Parent.SmokeController.SmokeFx)

local SlitherWind = {}

local S = SnakeBoss.SCALE
local UP = Vector3.new(0, 1, 0)
local SMOKE_TEXTURE = "rbxasset://textures/particles/smoke_main.dds" -- the streaks'; the puffs are SmokeFx's

local WIND = {
	at = { 12, 17, 22, 27, 32, 37, 42, 47, 52 }, -- joints down the body it kicks sand from (of SEGMENTS 64)
	lift = 1.6, -- studs (scale 1) a joint may stand above the sand and still be on it
	from = 4, -- studs a second: none slower ...
	full = 28, -- ... flat out from here
	puffs = 8, -- a second at each point, flat out
	streaks = 10,
	back = 7, -- studs a second each second the wind blows them back
	sand = Color3.fromRGB(232, 214, 180), -- paler than the ground: dust in the air catches the sun
	light = Color3.fromRGB(244, 234, 212),
}

type Point = {
	puffAt: Attachment,
	puff: ParticleEmitter,
	streakAt: Attachment,
	streak: ParticleEmitter,
	puffOwed: number,
	streakOwed: number,
	side: number, -- which side a straight stretch kicks to, turn about
}

export type State = {
	points: { Point },
}

local function emitter(parent: Attachment): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Texture = SMOKE_TEXTURE
	e.LightInfluence = 0.5
	e.Rate = 0
	e.EmissionDirection = Enum.NormalId.Top
	e.Rotation = NumberRange.new(0, 360)
	e.Parent = parent
	return e
end

function SlitherWind.new(): State
	local points: { Point } = {}
	for i = 1, #WIND.at do
		local puffAt = Instance.new("Attachment")
		puffAt.Name = "SnakeBossSandPuff"
		local puff = emitter(puffAt)
		puff.Color = ColorSequence.new(WIND.sand)
		puff.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.3), -- the body still reads through it
			NumberSequenceKeypoint.new(0.4, 0.6),
			NumberSequenceKeypoint.new(1, 1),
		})
		puff.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1.1 * S),
			NumberSequenceKeypoint.new(1, 4.5 * S),
		})
		puff.Lifetime = NumberRange.new(0.8, 1.4)
		puff.Speed = NumberRange.new(5, 10)
		puff.SpreadAngle = Vector2.new(25, 25)
		puff.Drag = 3
		puff.RotSpeed = NumberRange.new(-30, 30)
		SmokeFx.style(puff) -- soft smoke (Shared.Tables.Smoke)
		puffAt.Parent = Workspace.Terrain

		local streakAt = Instance.new("Attachment")
		streakAt.Name = "SnakeBossSandStreak"
		local streak = emitter(streakAt)
		streak.Color = ColorSequence.new(WIND.light)
		streak.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.2),
			NumberSequenceKeypoint.new(0.6, 0.5),
			NumberSequenceKeypoint.new(1, 1),
		})
		streak.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.35 * S),
			NumberSequenceKeypoint.new(1, 0.7 * S),
		})
		-- Drawn long along their flight: thin streaks, not puffs.
		streak.Orientation = Enum.ParticleOrientation.VelocityParallel
		streak.Squash = NumberSequence.new(2.5)
		streak.Lifetime = NumberRange.new(0.45, 0.75)
		streak.Speed = NumberRange.new(14, 22)
		streak.SpreadAngle = Vector2.new(12, 6)
		streak.Drag = 2
		streak.Acceleration = Vector3.new(0, -2, 0)
		streak.RotSpeed = NumberRange.new(0, 0)
		streakAt.Parent = Workspace.Terrain

		table.insert(points, {
			puffAt = puffAt,
			puff = puff,
			streakAt = streakAt,
			streak = streak,
			puffOwed = 0,
			streakOwed = 0,
			side = if i % 2 == 0 then 1 else -1,
		})
	end
	return { points = points }
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- A frame at `at` with its up along `up` (Top: where its emitter sends them).
local function facingUp(at: Vector3, up: Vector3): CFrame
	local right = up:Cross(Vector3.zAxis)
	if right.Magnitude < 1e-3 then
		right = up:Cross(Vector3.xAxis)
	end
	return CFrame.fromMatrix(at, right.Unit, up)
end

function SlitherWind.update(w: State, joints: { [number]: Vector3 }, ahead: Vector3, speed: number, ground: number, airborne: boolean, dt: number)
	dt = math.min(dt, 0.1)
	local strength = if airborne then 0 else math.clamp((speed - WIND.from) / (WIND.full - WIND.from), 0, 1)
	local back = -ahead
	for i, p in w.points do
		local k = WIND.at[i]
		local here, before, after = joints[k], joints[k - 1], joints[k + 1]
		local on = strength > 0 and here ~= nil and before ~= nil and after ~= nil and here.Y <= ground + WIND.lift * S + 0.5
		if not on then
			p.puffOwed, p.streakOwed = 0, 0
			continue
		end
		local at = Vector3.new(here.X, ground + 0.3, here.Z)
		-- The outside of the bend here (a bend points to its inside).
		local bend = flat((after :: Vector3) + (before :: Vector3) - here * 2)
		local out: Vector3
		if bend.Magnitude > 0.05 then
			out = -bend.Unit
		else
			local along = flat((after :: Vector3) - (before :: Vector3))
			along = if along.Magnitude > 1e-3 then along.Unit else ahead
			out = UP:Cross(along) * p.side
		end
		p.puffAt.WorldCFrame = facingUp(at, (out * 0.8 + UP * 0.6).Unit)
		p.puff.Acceleration = back * WIND.back + UP * 1.2
		p.streakAt.WorldCFrame = facingUp(at + UP * 0.2, (back + out * 0.35 + UP * 0.12).Unit)

		p.puffOwed += WIND.puffs * strength * dt
		local n = math.floor(p.puffOwed)
		if n > 0 then
			p.puffOwed -= n
			p.puff:Emit(n)
		end
		p.streakOwed += WIND.streaks * strength * dt
		n = math.floor(p.streakOwed)
		if n > 0 then
			p.streakOwed -= n
			p.streak:Emit(n)
		end
	end
end

function SlitherWind.hide(w: State)
	for _, p in w.points do
		p.puffOwed, p.streakOwed = 0, 0
	end
end

function SlitherWind.destroy(w: State)
	for _, p in w.points do
		p.puffAt:Destroy()
		p.streakAt:Destroy()
	end
end

return SlitherWind
