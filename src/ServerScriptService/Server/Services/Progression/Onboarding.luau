--[[
	Onboarding (server)
	The onboarding funnel (Shared/Progression/OnboardingSteps): joined, first
	kill, first level up, first quest done, first purchase. Each step goes to
	Metrics once per player ever; what a player has reached is kept in the
	save section `onboarding`, so a step isn't sent again in a later session.
	A player who played before the funnel existed is marked done without
	sending (OnboardingSteps.backfill), so veterans don't count as new players.

	Architecture: Analytics and live ops, beside Metrics.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Entities = require(script.Parent.Parent.Core.Entities)
local OnboardingSteps = require(ReplicatedStorage.Shared.Progression.OnboardingSteps)

local Onboarding = {}

Onboarding.Needs = { "Saves", "Metrics", "Entities", "Experience", "Quests", "Vendors" }

local SECTION = "onboarding"

local services

local function reach(player: Player, name: string)
	local save = services.Saves.get(player)
	if save == nil then
		return -- not loaded; the step is reached again later
	end
	local step = OnboardingSteps.mark(save[SECTION], name)
	if step then
		services.Saves.dirty(player)
		services.Metrics.onboardingStep(player, step, name)
	end
end

local function onLoaded(player: Player, save: any)
	local data, fixes = OnboardingSteps.repair(save[SECTION])
	save[SECTION] = data
	if #fixes > 0 then
		warn(`[Onboarding] repaired {player.UserId}'s onboarding: {table.concat(fixes, "; ")}`)
		services.Saves.dirty(player)
	end
	-- Experience's load hook runs first (Needs), so the level is in.
	if OnboardingSteps.backfill(data, services.Experience.level(player) or 1) then
		services.Saves.dirty(player)
		return
	end
	reach(player, "Joined")
end

function Onboarding.init(registry)
	services = registry
	services.Saves.section(SECTION, OnboardingSteps.fresh)
	services.Saves.onLoaded(onLoaded)
	services.Entities.onKilled(function(kill: Entities.Kill)
		for _, player in kill.killers do
			reach(player, "FirstKill")
		end
	end)
	-- It fires only when levels were gained, so this is always past level 1.
	services.Experience.onLevelChanged(function(player)
		reach(player, "FirstLevelUp")
	end)
	services.Quests.onCompleted(function(player)
		reach(player, "FirstQuest")
	end)
	services.Vendors.onPurchased(function(player)
		reach(player, "FirstPurchase")
	end)
end

function Onboarding.start() end

return Onboarding
