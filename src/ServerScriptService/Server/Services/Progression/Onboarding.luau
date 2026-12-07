--[[
	Onboarding (server)
	The onboarding funnel (Shared/Progression/OnboardingSteps): joined, first
	kill, first level up, first quest done, first purchase. Each step goes to
	Metrics once per player ever; what a player has reached is kept in the
	save section `onboarding`, so a step isn't sent again in a later session.

	A player past level 1 whose save has nothing reached played before the
	funnel existed: every step is marked reached without sending, so veterans
	don't count as new players.

	Architecture: Analytics and live ops, beside Metrics.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Entities = require(script.Parent.Parent.Core.Entities)
local OnboardingSteps = require(ReplicatedStorage.Shared.Progression.OnboardingSteps)

local Onboarding = {}

Onboarding.Needs = { "Saves", "Metrics", "Entities", "Experience", "Quests", "Vendors" }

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
		local data = OnboardingSteps.repair(save[SECTION])
		save[SECTION] = data
		-- Experience loads first (Needs), so its level is in.
		if next(data.reached) == nil and (services.Experience.level(player) or 1) >= FIRST_LEVEL_UP then
			for _, name in OnboardingSteps.STEPS do
				OnboardingSteps.mark(data, name)
			end
			services.Saves.dirty(player)
			return
		end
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
	services.Vendors.onPurchased(function(player)
		reach(player, "FirstPurchase")
	end)
end

function Onboarding.start() end

return Onboarding
