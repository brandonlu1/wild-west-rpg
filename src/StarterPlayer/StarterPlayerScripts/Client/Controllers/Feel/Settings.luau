--!strict
--[[
	Feel.Settings: the accessibility settings and the test layer switches
	(design doc sections 14 and 15.4). There is no settings screen yet, so
	both come straight from Shared.Tables.FeelTuning.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Tuning = require(ReplicatedStorage.Shared.Tables.FeelTuning)

local Settings = {}

-- Is this layer switched on? (hitstop, shake, recoil, flash, impactFrame, numbers, healthBar, markers, sound)
function Settings.layer(name: string): boolean
	return (Tuning.layers :: { [string]: boolean })[name] ~= false
end

-- 0 to 1: scales every camera movement this system makes.
function Settings.shake(): number
	return math.clamp(Tuning.settings.screenShake, 0, 1)
end

function Settings.flashReduction(): boolean
	return Tuning.settings.flashReduction
end

function Settings.reduceMotion(): boolean
	return Tuning.settings.reduceMotion
end

function Settings.numbers(): boolean
	return Tuning.settings.damageNumbers and Settings.layer("numbers")
end

-- Frames at 60 a second, as seconds.
function Settings.frames(count: number): number
	return count / 60
end

return Settings
