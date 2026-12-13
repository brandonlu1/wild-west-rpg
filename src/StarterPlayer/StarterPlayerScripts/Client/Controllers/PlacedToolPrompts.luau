--!strict
--[[
	PlacedToolPrompts: keeps other players' camp and trap prompts off this
	screen (tag Rules.OWNED_PROMPT, attribute Rules.OWNER). The server refuses
	them anyway (Services/World/Tools.ownerPrompt).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Rules = require(ReplicatedStorage.Shared.Tools.Rules)

local PlacedToolPrompts = {}

PlacedToolPrompts.Needs = {}

local function hideIfNotMine(prompt: Instance)
	if prompt:IsA("ProximityPrompt") and prompt:GetAttribute(Rules.OWNER) ~= Players.LocalPlayer.UserId then
		prompt.Enabled = false
	end
end

function PlacedToolPrompts.init(_registry) end

function PlacedToolPrompts.start()
	CollectionService:GetInstanceAddedSignal(Rules.OWNED_PROMPT):Connect(hideIfNotMine) -- again when streamed back in
	for _, prompt in CollectionService:GetTagged(Rules.OWNED_PROMPT) do
		hideIfNotMine(prompt)
	end
end

return PlacedToolPrompts
