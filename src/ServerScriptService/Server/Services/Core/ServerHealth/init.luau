--[[
	ServerHealth (server)
	Once a minute, sends how the server is doing as custom analytics events
	through Metrics, so a slow or busy server shows on the Custom events
	dashboard (docs/analytics.md, "Server samples"):

	  ServerFrameMs       the average server frame (Heartbeat step) that minute, in ms
	  ServerWorstFrameMs  the longest frame that minute, in ms
	  ActiveNpcs          NPCs awake at the sample (NpcDirector.activeCount)
	  NetKBSent           per player: kilobytes Net sent them that minute (Net.takeBytesSent),
	                      only for players in the server the whole minute

	The first three are about the whole server (Metrics.serverCustom). Metrics'
	rules hold: Studio only echoes, testers never send, and a server with
	nobody in it sends nothing.

	Architecture: Underneath everything (feeds the Analytics and live ops system).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = require(ReplicatedStorage.Shared.Net)
local Samples = require(script.Samples)

local ServerHealth = {}

ServerHealth.Needs = { "Metrics", "NpcDirector" }

local SAMPLE_SECONDS = 60
-- Fixed names: Roblox allows 100 custom event names per experience.
local EVENT = {
	frameMs = "ServerFrameMs",
	worstFrameMs = "ServerWorstFrameMs",
	activeNpcs = "ActiveNpcs",
	kilobytesSent = "NetKBSent",
}

local services
local frames = Samples.frames()
local inLastSample: { [Player]: true } = {} -- their next byte count spans a whole minute

local function sample()
	local averageMs, worstMs = Samples.takeFrames(frames)
	if averageMs and worstMs then
		services.Metrics.serverCustom(EVENT.frameMs, averageMs)
		services.Metrics.serverCustom(EVENT.worstFrameMs, worstMs)
	end
	services.Metrics.serverCustom(EVENT.activeNpcs, services.NpcDirector.activeCount())

	local bytesSent = Net.takeBytesSent()
	local present: { [Player]: true } = {}
	for _, player in Players:GetPlayers() do
		if inLastSample[player] then
			services.Metrics.custom(player, EVENT.kilobytesSent, Samples.kilobytes(bytesSent[player] or 0))
		end
		present[player] = true
	end
	inLastSample = present
end

function ServerHealth.init(registry)
	services = registry
end

function ServerHealth.start()
	Players.PlayerRemoving:Connect(function(player)
		inLastSample[player] = nil
	end)
	RunService.Heartbeat:Connect(function(seconds)
		Samples.addFrame(frames, seconds)
	end)
	task.spawn(function()
		while true do
			task.wait(SAMPLE_SECONDS)
			task.spawn(sample) -- its own thread: an error still shows, and the next minute samples again
		end
	end)
end

return ServerHealth
