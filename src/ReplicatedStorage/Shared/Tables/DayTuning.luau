--!strict
--[[
	DayTuning: the day and night clock. The user (2026-12-02): "i will be
	switching between a subtle day night cycle". The design doc's noon and
	midnight (Brands fail at high noon, the crater opens at midnight) will read
	the same clock later.

	The server's DayCycle starts it; every device reads the same hour from
	Shared.Util.DayClock. The day (6:00 to 18:00, Roblox's fixed sunrise and
	sunset) and the night (18:00 to 6:00) each take their own real minutes, so
	the night can be shorter than the day.

	No script sets Lighting from this clock: the place's Lighting is set by
	hand in Studio.
]]

local DayTuning = {}

-- false: the clock stands still at startHour.
DayTuning.running = true

-- The hour a new server opens at.
DayTuning.startHour = 9

-- Real minutes from 6:00 to 18:00, and from 18:00 to 6:00 (a full day is both).
DayTuning.dayMinutes = 16
DayTuning.nightMinutes = 6

return DayTuning
