--!strict
--[[
	Ballistics: the arithmetic of a bullet, shared by the server (which decides
	what it hits) and each client (which draws it), so both fly the same path.

	Bullets are real projectiles (user, 2026-11-30): they take time to arrive
	and fall a little on the way, so a moving target has to be led. They are
	not physics parts: a bullet is an origin, a velocity and a clock, stepped
	with a short raycast each frame.

	A shot is aimed at whatever is under the crosshair. The launch velocity is
	tilted up by exactly the drop over that distance, so a still target under
	the crosshair is hit; the arc only shows in the tracer.
]]

local Workspace = game:GetService("Workspace")

local Ballistics = {}

Ballistics.MAX_AIM = 400 -- studs the crosshair's ray reaches
-- Where the bullet starts, in the shooter's root space (right, up, forward is
-- -Z): about where the aim clip holds the pistol. The server uses this; a
-- client drawing its own shot uses the pistol's real muzzle, which is close.
Ballistics.MUZZLE = Vector3.new(1.25, 1.0, -2.2)
Ballistics.POINT_BLANK = 1.5 -- a target closer than this to the muzzle is shot from just in front of it

export type Gun = {
	damage: number,
	range: number,
	bulletSpeed: number,
	bulletDrop: number,
	headshot: number,
}

-- The velocity that carries a bullet from `from` to `to` at `speed`, allowing
-- for a fall of `drop` studs a second each second. Also the flight time.
function Ballistics.launch(from: Vector3, to: Vector3, speed: number, drop: number): (Vector3, number)
	local offset = to - from
	local distance = offset.Magnitude
	if distance < 1e-3 then
		return Vector3.new(0, 0, -speed), 0
	end
	local seconds = distance / speed
	return offset / seconds + Vector3.new(0, 0.5 * drop * seconds, 0), seconds
end

-- Where the crosshair's ray from `origin` along `direction` lands (on what
-- `params` lets it hit), and where its bullet starts: `muzzle`, or just in
-- front of a target closer than that (point blank) if no wall stands between
-- (`walls`, the world without targets; `params` when not given).
function Ballistics.aimFrom(
	origin: Vector3,
	direction: Vector3,
	muzzle: Vector3,
	params: RaycastParams,
	walls: RaycastParams?
): (Vector3, Vector3)
	local seen = Workspace:Raycast(origin, direction * Ballistics.MAX_AIM, params)
	local aimPoint = if seen then seen.Position else origin + direction * Ballistics.MAX_AIM
	if (aimPoint - muzzle):Dot(direction) < Ballistics.POINT_BLANK then
		local start = aimPoint - direction * Ballistics.POINT_BLANK
		-- The client picks `origin`: one placed past a wall must not carry the bullet past it.
		if Workspace:Raycast(muzzle, start - muzzle, walls or params) == nil then
			return aimPoint, start
		end
	end
	return aimPoint, muzzle
end

-- Where a bullet is `seconds` after it was fired.
function Ballistics.at(origin: Vector3, velocity: Vector3, drop: number, seconds: number): Vector3
	return origin + velocity * seconds - Vector3.new(0, 0.5 * drop * seconds * seconds, 0)
end

-- How long a bullet lives: three times the gun's range at its speed.
function Ballistics.life(gun: Gun): number
	return gun.range * 3 / gun.bulletSpeed
end

-- Where a bullet's flight ends if nothing stops it first.
function Ballistics.flightEnd(origin: Vector3, velocity: Vector3, gun: Gun): Vector3
	return Ballistics.at(origin, velocity, gun.bulletDrop, Ballistics.life(gun))
end

-- Damage after `distance` studs of flight: all of it up close, falling in a
-- straight line to half at the gun's range, and half from there on.
function Ballistics.damage(gun: Gun, distance: number): number
	return gun.damage * (1 - 0.5 * math.clamp(distance / gun.range, 0, 1))
end

-- A direction inside a cone of `degrees` around `direction`. `a` and `b` are
-- two random numbers from 0 to 1 (even over the cone's cross-section).
function Ballistics.spread(direction: Vector3, degrees: number, a: number, b: number): Vector3
	if degrees <= 0 then
		return direction.Unit
	end
	local tilt = math.rad(degrees) * math.sqrt(a)
	local frame = CFrame.lookAt(Vector3.zero, direction) * CFrame.Angles(0, 0, 2 * math.pi * b) * CFrame.Angles(tilt, 0, 0)
	return frame.LookVector
end

return Ballistics
