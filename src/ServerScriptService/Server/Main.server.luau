--[[
	Server entry point. Creates every remote, starts the shared movement
	simulation, then starts every service in Services (see Shared.Util.Loader
	for the init and start rules).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
local Loader = require(Shared.Util.Loader)
local Movement = require(Shared.Movement)

Net.setup()
Movement.start()
Loader.run(script.Parent.Services, "server")
