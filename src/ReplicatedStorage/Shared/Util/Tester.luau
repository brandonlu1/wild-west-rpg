--!strict
--[[
	Tester: who may use test-only things (the test rack's loaner long guns,
	picking a Brand, the demo warps): anyone in Studio, and the game's owner
	in a live server: the user who made it, or the owner of the group that
	owns it (a group's CreatorId is the group's, never a user's).

	Instances tagged Tester.TAG are for testers only; TestKitController hides
	tagged prompts from everyone else.

	Tester.is may yield the first time for a group-owned game (a web call
	Roblox caches); it is false if that call fails.
]]

local RunService = game:GetService("RunService")

local Tester = {}

Tester.TAG = "TesterOnly"

local GROUP_OWNER_RANK = 255

local function ownsGame(player: Player): boolean
	if game.CreatorType == Enum.CreatorType.User then
		return player.UserId == game.CreatorId
	end
	local ok, rank = pcall(player.GetRankInGroup, player, game.CreatorId)
	return ok and rank >= GROUP_OWNER_RANK
end

function Tester.is(player: Player): boolean
	return RunService:IsStudio() or ownsGame(player)
end

return Tester
