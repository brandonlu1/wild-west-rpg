--!strict
-- ArmadilloRenderer.Ease: the easing curves Ironsides' poses are timed with.

local Ease = {}

function Ease.smoothstep(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

-- 0 -> 1 over [a, b], held, then back to 0 over [c, d].
function Ease.window(t: number, a: number, b: number, c: number, d: number): number
	if t < a or t > d then
		return 0
	end
	if t < b then
		return Ease.smoothstep((t - a) / (b - a))
	end
	if t > c then
		return 1 - Ease.smoothstep((t - c) / (d - c))
	end
	return 1
end

local BOUNCE_TIME = 0.7 -- seconds a heavy landing takes to settle
local BOUNCE_DAMP = 7 -- how fast it dies away (per second)
local BOUNCE_RATE = 16 -- radians a second it swings through

-- A heavy landing `since` seconds after it: sinking in hard (up to about
-- 0.55), back up a little past rest, settled; 0 before and after.
function Ease.bounce(since: number): number
	if since < 0 or since > BOUNCE_TIME then
		return 0
	end
	return math.exp(-BOUNCE_DAMP * since) * math.sin(BOUNCE_RATE * since)
end

return Ease
