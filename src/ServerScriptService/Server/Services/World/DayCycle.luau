--!strict
--[[
	DayCycle (server)
	Starts the day and night clock: stamps Workspace's DayEpoch attribute once,
	so every device reads the same hour from Shared.Util.DayClock. Settings are
	in Shared.Tables.DayTuning.

	The server never sets Lighting: each device draws the light for the hour
	itself (the client's Look controller), so it moves smoothly and costs no
	network traffic.

	Later: noon and midnight events (Brands off at high noon, the crater at
	midnight) read DayClock.hour() too.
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
