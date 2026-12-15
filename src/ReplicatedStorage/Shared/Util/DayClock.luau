--!strict
--[[
	DayClock: the hour of the game's day (0 to 24), the same on the server and
	on every device.

	The server's DayCycle stamps Workspace's "DayEpoch" attribute once: the
	server time at which a cycle's 6:00 fell. The hour follows from
	Workspace:GetServerTimeNow(), so nothing is sent each second and the sun
	moves smoothly on every screen. Settings: Shared.Tables.DayTuning.

	  DayClock.hour()            the hour now
	  DayClock.hourAt(seconds)   the hour `seconds` after a cycle's 6:00
	  DayClock.secondsAt(hour)   the other way round
	  DayClock.cycleSeconds()    real seconds a whole day and night take
	  DayClock.begin()           server only, once: start at DayTuning.startHour
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local DayTuning = require(ReplicatedStorage.Shared.Tables.DayTuning)

local DayClock = {}

DayClock.ATTRIBUTE = "DayEpoch"

-- Seconds the day half (6:00 to 18:00) and the night half take.
local function halves(): (number, number)
	return math.max(DayTuning.dayMinutes, 0.1) * 60, math.max(DayTuning.nightMinutes, 0.1) * 60
end

function DayClock.hourAt(seconds: number): number
	local day, night = halves()
	local into = seconds % (day + night)
	if into < day then
		return 6 + 12 * into / day
	end
	return (18 + 12 * (into - day) / night) % 24
end

function DayClock.secondsAt(hour: number): number
	local day, night = halves()
	local sinceSix = (hour - 6) % 24
	if sinceSix < 12 then
		return sinceSix / 12 * day
	end
	return day + (sinceSix - 12) / 12 * night
end

function DayClock.cycleSeconds(): number
	local day, night = halves()
	return day + night
end

function DayClock.hour(): number
	if not DayTuning.running then
		return DayTuning.startHour
	end
	local epoch = Workspace:GetAttribute(DayClock.ATTRIBUTE)
	if typeof(epoch) ~= "number" then
		return DayTuning.startHour
	end
	return DayClock.hourAt(Workspace:GetServerTimeNow() - epoch)
end

function DayClock.begin()
	local epoch = Workspace:GetServerTimeNow() - DayClock.secondsAt(DayTuning.startHour)
	Workspace:SetAttribute(DayClock.ATTRIBUTE, epoch)
end

return DayClock
