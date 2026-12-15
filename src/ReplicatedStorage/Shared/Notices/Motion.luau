--!strict
--[[
	Notices.Motion: the popups' curves, as on the "Notifications & popups"
	canvas. Ages and lengths in seconds; an age below 0 is "not yet".

	  Motion.ease(t)                      cubic ease-out over 0..1
	  Motion.life(age, inT, hold, outT)   opacity: in, held, out
	  Motion.moment(age)                  a big moment's opacity (Times' moment lengths)
	  Motion.pop(age, length, amount)     a scale that starts 1 + amount and settles at 1
	  Motion.ring(age, length)            a ring that grows and fades: (alpha, scale)
	  Motion.toward(from, to, age, length) a number counting from `from` to `to`
]]

local T = require(script.Parent.Times)

local Motion = {}

local RING_GROW = 0.35

function Motion.clamp01(x: number): number
	return math.clamp(x, 0, 1)
end

function Motion.ease(t: number): number
	local u = 1 - math.clamp(t, 0, 1)
	return 1 - u * u * u
end

function Motion.life(age: number, inT: number, hold: number, outT: number): number
	if age < 0 then
		return 0
	end
	if age < inT then
		return Motion.ease(age / inT)
	end
	return 1 - math.clamp((age - inT - hold) / outT, 0, 1)
end

-- The window's, and what it covers fades by it (a phone's toasts).
function Motion.moment(age: number): number
	return Motion.life(age, T.momentIn, T.momentHold, T.momentOut)
end

function Motion.pop(age: number, length: number, amount: number): number
	if age >= 0 and age < length then
		return 1 + amount * (1 - Motion.ease(age / length))
	end
	return 1
end

function Motion.ring(age: number, length: number): (number, number)
	if age < 0 or age >= length then
		return 0, 1
	end
	local t = age / length
	return 1 - t, 1 + RING_GROW * Motion.ease(t)
end

function Motion.toward(from: number, to: number, age: number, length: number): number
	return from + (to - from) * Motion.ease(age / length)
end

return table.freeze(Motion)
