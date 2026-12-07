--[[
	Onboarding (server)
	The onboarding funnel (Shared/Progression/OnboardingSteps): joined, first
	kill, first level up, first quest done, first purchase. Each step goes to
	Metrics once per player ever; what a player has reached is kept in the
	save section `onboarding`, so a step isn't sent again in a later session.

	Players who played before this existed send "Joined" on their next visit.

	Architecture: Analytics and live ops, beside Metrics.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Entities = require(script.Parent.Parent.Core.Entities)
local OnboardingSteps = require(ReplicatedStorage.Shared.Progression.OnboardingSteps)

local Onboarding = {}

Onboarding.Needs = { "Saves", "Metrics", "Entities", "Experience", "Quests", "Wallet" }

local SECTION = "onboarding"
local FIRST_LEVEL_UP = 2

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

function Onboarding.init(registry)
	services = registry
	services.Saves.section(SECTION, OnboardingSteps.fresh)
	services.Saves.onLoaded(function(player, save)
		save[SECTION] = OnboardingSteps.repair(save[SECTION])
		reach(player, "Joined")
	end)
	services.Entities.onKilled(function(kill: Entities.Kill)
		for _, player in kill.killers do
			reach(player, "FirstKill")
		end
	end)
	services.Experience.onLevelChanged(function(player, level)
		if level >= FIRST_LEVEL_UP then
			reach(player, "FirstLevelUp")
		end
	end)
	services.Quests.onCompleted(function(player)
		reach(player, "FirstQuest")
	end)
	services.Wallet.onChanged(function(player, _dollars, delta, why)
		if delta < 0 and string.sub(why, 1, 4) == "buy:" then
			reach(player, "FirstPurchase")
		end
	end)
end

function Onboarding.start() end

return Onboarding
