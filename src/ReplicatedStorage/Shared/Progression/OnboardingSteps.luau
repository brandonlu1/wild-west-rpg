--!strict
--[[
	OnboardingSteps: the onboarding funnel on Roblox's Funnels dashboard, the
	first time a player reaches each step. Pure, for Server Progression/Onboarding.

	  OnboardingSteps.STEPS                 the steps in funnel order
	  OnboardingSteps.fresh()               a save section with nothing reached
	  OnboardingSteps.repair(raw) -> (data, fixes)
	                                        a usable section from whatever was
	                                        saved, and what was dropped
	  OnboardingSteps.backfill(data, level?) -> boolean
	                                        a player past the first level with
	                                        nothing reached played before the
	                                        funnel existed: marks every step
	                                        reached (nothing is sent) and says so
	  OnboardingSteps.mark(data, name) -> step?
	                                        the step's number the first time it
	                                        is reached, nil after; an unknown
	                                        name errors

	Roblox counts a later step as reaching every earlier one, so a player who
	buys before their first kill fills both.
]]

local Levels = require(script.Parent.Levels)

local OnboardingSteps = {}

OnboardingSteps.STEPS = table.freeze({ "Joined", "FirstKill", "FirstLevelUp", "FirstQuest", "FirstPurchase" })

export type Data = { reached: { [string]: boolean } }

local START_LEVEL = Levels.fresh().level

local numberOf: { [string]: number } = {}
for i, name in OnboardingSteps.STEPS do
	numberOf[name] = i
end

function OnboardingSteps.fresh(): Data
	return { reached = {} }
end

function OnboardingSteps.repair(raw: any): (Data, { string })
	if raw == nil then
		return OnboardingSteps.fresh(), {}
	end
	if type(raw) ~= "table" or type(raw.reached) ~= "table" then
		return OnboardingSteps.fresh(), { "not a table: started over" }
	end
	local reached, fixes = {}, {}
	for name, value in raw.reached do
		if numberOf[name] and value == true then
			reached[name] = true
		else
			table.insert(fixes, `{name}: dropped`)
		end
	end
	return { reached = reached }, fixes
end

function OnboardingSteps.backfill(data: Data, level: number?): boolean
	-- no level yet (not loaded) reads as a fresh player
	if next(data.reached) ~= nil or (level or START_LEVEL) <= START_LEVEL then
		return false
	end
	for _, name in OnboardingSteps.STEPS do
		data.reached[name] = true
	end
	return true
end

function OnboardingSteps.mark(data: Data, name: string): number?
	local step = numberOf[name]
	if step == nil then
		error(`OnboardingSteps.mark: no step '{name}'`, 2)
	end
	if data.reached[name] then
		return nil
	end
	data.reached[name] = true
	return step
end

return OnboardingSteps
