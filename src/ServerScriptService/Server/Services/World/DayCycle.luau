--!strict
--[[
	DayCycle (server)
	Starts the day and night clock: stamps Workspace's DayEpoch attribute once,
	so every device reads the same hour from Shared.Util.DayClock. Settings are
	in Shared.Tables.DayTuning.

	No script sets Lighting: the place's Lighting is set by hand in Studio, so
	the clock does not move the sun.

	Later: noon and midnight events (Brands off at high noon, the crater at
	midnight) read DayClock.hour().
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DayClock = require(ReplicatedStorage.Shared.Util.DayClock)

local DayCycle = {}

DayCycle.Needs = {}

function DayCycle.init(_registry) end

function DayCycle.start()
	DayClock.begin()
end

return DayCycle
