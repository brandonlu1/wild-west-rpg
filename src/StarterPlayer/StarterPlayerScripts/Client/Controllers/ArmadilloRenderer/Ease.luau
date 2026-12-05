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

return Ease
