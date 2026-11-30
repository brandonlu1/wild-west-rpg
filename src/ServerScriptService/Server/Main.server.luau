--[[
	Server entry point. Creates every remote, then starts every service in
	Services (see Shared.Util.Loader for the init and start rules).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
local Loader = require(Shared.Util.Loader)

Net.setup()
Loader.run(script.Parent.Services, "server")
