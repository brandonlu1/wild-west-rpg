--!strict
--[[
	Samples: the arithmetic behind Metrics' once-a-minute server samples.
	Plain numbers, so its tests run outside Studio.

	  Samples.frames()                  an empty tally of frames
	  Samples.addFrame(tally, seconds)  one Heartbeat step
	  Samples.takeFrames(tally)         -> average ms, worst ms (nil, nil if no frame ran), and starts over
	  Samples.kilobytes(bytes)          bytes as kilobytes (1,024 bytes)
	Every result is rounded to one decimal, enough to read on a dashboard.
]]

local Samples = {}

local MS_PER_SECOND = 1000
local BYTES_PER_KILOBYTE = 1024
local ROUND_TO = 10 -- one decimal place

export type Frames = { count: number, seconds: number, worst: number }

local function rounded(value: number): number
	return math.round(value * ROUND_TO) / ROUND_TO
end

function Samples.frames(): Frames
	return { count = 0, seconds = 0, worst = 0 }
end

-- Runs every Heartbeat: arithmetic only.
function Samples.addFrame(tally: Frames, seconds: number)
	tally.count += 1
	tally.seconds += seconds
	if seconds > tally.worst then
		tally.worst = seconds
	end
end

function Samples.takeFrames(tally: Frames): (number?, number?)
	if tally.count == 0 then
		return nil, nil
	end
	local average = rounded(tally.seconds / tally.count * MS_PER_SECOND)
	local worst = rounded(tally.worst * MS_PER_SECOND)
	tally.count, tally.seconds, tally.worst = 0, 0, 0
	return average, worst
end

function Samples.kilobytes(bytes: number): number
	return rounded(bytes / BYTES_PER_KILOBYTE)
end

return Samples
