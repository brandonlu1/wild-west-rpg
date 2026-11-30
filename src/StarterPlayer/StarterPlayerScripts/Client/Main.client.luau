--[[
	Client entry point. Waits for the server's remotes, starts the shared
	movement simulation (predicting this player's character), then starts
	every controller in Controllers (see Shared.Util.Loader for the init and
	start rules).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
local Loader = require(Shared.Util.Loader)
local Movement = require(Shared.Movement)

Net.setup()
Movement.start()
Loader.run(script.Parent.Controllers, "client")
