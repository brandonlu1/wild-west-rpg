--!strict
--[[
	Tester: who may use test-only things (the test rack's loaner long guns,
	picking a Brand, the demo warps): anyone in Studio, and the game's owner
	in a live server: the user who made it, or the owner of the group that
	owns it (a group's CreatorId is the group's, never a user's).

	Instances tagged Tester.TAG are for testers only; TestKitController hides
	tagged prompts from everyone else.

	For a group-owned game the first Tester.is for a player yields (a web
	call); the answer is kept until they leave. A failed call warns and is
	false, and is tried again next time.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Tester = {}

Tester.TAG = "TesterOnly"

local GROUP_OWNER_RANK = 255

local known: { [Player]: boolean } = {}

Players.PlayerRemoving:Connect(function(player)
	known[player] = nil
end)

local function ownsGame(player: Player): boolean
	if game.CreatorType == Enum.CreatorType.User then
		return player.UserId == game.CreatorId
	end
	local cached = known[player]
	if cached ~= nil then
		return cached
	end
	local ok, rank = pcall(player.GetRankInGroup, player, game.CreatorId)
	if not ok then
		warn(`[Tester] couldn't read {player.Name}'s rank in the owning group: {rank}`)
		return false
	end
	local answer = rank >= GROUP_OWNER_RANK
	if player.Parent ~= nil then -- one who left during the web call isn't kept (their entry was already cleared)
		known[player] = answer
	end
	return answer
end

function Tester.is(player: Player): boolean
	return RunService:IsStudio() or ownsGame(player)
end

return Tester
