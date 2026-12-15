--!strict
--[[
	ClockWords: what the HUD's clock says at a game hour (Shared.Util.DayClock),
	as on the "HUD, the remaining pieces" canvas. Pure, for Client Hud.

	  ClockWords.at(hour, short) -> { icon, text, tone }
	      day     "4:20 PM" under the sun, in ten-minute steps
	      soon    "Noon in 1:40": real minutes and seconds, the last SOON s
	      noon    "High noon · Brands back in 0:52" while every Brand is off
	              (Tables.Brands QUIET); `short` (phones) says "High noon"
	      late    "Midnight in 1:30", the last SOON s before midnight
	      night   "10:40 PM" under the moon
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local DayClock = require(ReplicatedStorage.Shared.Util.DayClock)

local ClockWords = {}

export type Tone = "day" | "soon" | "noon" | "late" | "night"
export type Words = { icon: string, text: string, tone: Tone }

ClockWords.SOON = 120 -- real seconds before noon or midnight the clock counts down
local STEP_MINUTES = 10
local NOON, MIDNIGHT = 12, 0
local DAWN, DUSK = 6, 18

-- Real seconds from `hour` until the clock next reads `target`.
local function secondsUntil(hour: number, target: number): number
	return (DayClock.secondsAt(target) - DayClock.secondsAt(hour)) % DayClock.cycleSeconds()
end

-- "1:05": whole seconds, rounded up so 0:00 never shows before the moment.
function ClockWords.countdown(seconds: number): string
	local whole = math.max(0, math.ceil(seconds))
	return string.format("%d:%02d", whole // 60, whole % 60)
end

-- "4:20 PM"
function ClockWords.time(hour: number): string
	local minutes = math.floor(hour % 24 * 60 / STEP_MINUTES) * STEP_MINUTES
	local h24, m = minutes // 60, minutes % 60
	local h12 = (h24 - 1) % 12 + 1
	return string.format("%d:%02d %s", h12, m, if h24 < 12 then "AM" else "PM")
end

function ClockWords.at(hour: number, short: boolean): Words
	if Brands.quietAt(hour) then
		if short then
			return { icon = "sun", text = "High noon", tone = "noon" }
		end
		local back = ClockWords.countdown(secondsUntil(hour, Brands.QUIET.to))
		return { icon = "sun", text = `High noon · Brands back in {back}`, tone = "noon" }
	end
	local toNoon = secondsUntil(hour, NOON)
	if toNoon > 0 and toNoon <= ClockWords.SOON then
		return { icon = "sun", text = `Noon in {ClockWords.countdown(toNoon)}`, tone = "soon" }
	end
	local toMidnight = secondsUntil(hour, MIDNIGHT)
	if toMidnight > 0 and toMidnight <= ClockWords.SOON then
		return { icon = "rested", text = `Midnight in {ClockWords.countdown(toMidnight)}`, tone = "late" }
	end
	local night = hour % 24 >= DUSK or hour % 24 < DAWN
	return { icon = if night then "rested" else "sun", text = ClockWords.time(hour), tone = if night then "night" else "day" }
end

return ClockWords
