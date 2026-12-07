--!strict
--[[
	Tester: who may use test-only things (the test rack's loaner long guns):
	anyone in Studio, and the game's owner in a live server.

	Instances tagged Tester.TAG are for testers only; TestKitController hides
	tagged prompts from everyone else.
]]

local RunService = game:GetService("RunService")

local Tester = {}

Tester.TAG = "TesterOnly"

function Tester.is(player: Player): boolean
	return RunService:IsStudio() or player.UserId == game.CreatorId
end

return Tester
