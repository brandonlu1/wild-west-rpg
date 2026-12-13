--!strict
--[[
	AttributeWatch (server)
	Watches every player character's attribute count (Util/AttributeBudget)
	for its whole life and warns once near Roblox's 64 synced attributes and
	once past them, whichever system wrote them: movement, status effects,
	weapons, Brands, horses, Body stats.

	Architecture: Core.
	Status: working.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AttributeBudget = require(ReplicatedStorage.Shared.Util.AttributeBudget)

local AttributeWatch = {}

local watches: { [Player]: RBXScriptConnection } = {}

local function stop(player: Player)
	local watch = watches[player]
	if watch then
		watch:Disconnect()
		watches[player] = nil
	end
end

local function begin(player: Player, character: Model)
	stop(player)
	watches[player] = AttributeBudget.watch(character)
end

function AttributeWatch.init(_registry) end

function AttributeWatch.start()
	local function follow(player: Player)
		player.CharacterAdded:Connect(function(character)
			begin(player, character)
		end)
		player.CharacterRemoving:Connect(function()
			stop(player)
		end)
		if player.Character then
			begin(player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(follow)
	Players.PlayerRemoving:Connect(stop)
	for _, player in Players:GetPlayers() do
		follow(player)
	end
end

return AttributeWatch
