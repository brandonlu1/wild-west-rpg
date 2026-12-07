--[[
	Client entry point. Locks phones to landscape, waits for the server's
	remotes, starts the shared movement simulation (predicting this player's
	character), then starts every controller in Controllers (see
	Shared.Util.Loader for the init and start rules).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- Phones play in landscape only, either side up (user rule): set before any controller builds UI.
local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
playerGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
local Loader = require(Shared.Util.Loader)
local Movement = require(Shared.Movement)

Net.setup()
Movement.start()
Loader.run(script.Parent.Controllers, "client")
