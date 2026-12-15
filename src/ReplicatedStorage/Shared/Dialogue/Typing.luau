--!strict
--[[
	Typing: when each letter of a talk's line shows (the client's
	DialogueController types the bubble with it). A steady beat of about 45
	letters a second, with a breath after a sentence ends and a shorter one
	after a comma, only where a space follows (so "1.5" doesn't stop).

	  Typing.schedule(text) -> schedule   seconds at which letter i shows
	  Typing.shown(schedule, elapsed) -> letters on screen after `elapsed`
	  Typing.length(schedule) -> seconds until the last letter shows
]]

local Typing = {}

Typing.LETTER_SECONDS = 0.022
Typing.PAUSES = table.freeze({
	["."] = 0.18,
	["!"] = 0.18,
	["?"] = 0.18,
	[","] = 0.09,
})

export type Schedule = { number }

function Typing.schedule(text: string): Schedule
	local letters = {}
	for _, code in utf8.codes(text) do
		table.insert(letters, utf8.char(code))
	end
	local at = 0
	local out = table.create(#letters)
	for i, letter in letters do
		out[i] = at
		at += Typing.LETTER_SECONDS
		local pause = Typing.PAUSES[letter]
		if pause and letters[i + 1] == " " then
			at += pause
		end
	end
	return out
end

function Typing.shown(schedule: Schedule, elapsed: number): number
	-- the schedule only rises, so a binary search finds the last letter due
	local low, high = 0, #schedule
	while low < high do
		local middle = (low + high + 1) // 2
		if schedule[middle] <= elapsed then
			low = middle
		else
			high = middle - 1
		end
	end
	return low
end

function Typing.length(schedule: Schedule): number
	return schedule[#schedule] or 0
end

return Typing
