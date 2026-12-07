--!strict
--[[
	OnboardingSteps: the onboarding funnel on Roblox's Funnels dashboard, the
	first time a player reaches each step. Pure, for Server Progression/Onboarding.

	  OnboardingSteps.STEPS            the steps in funnel order
	  OnboardingSteps.fresh()          a save section with nothing reached
	  OnboardingSteps.repair(data)     a usable section from whatever was saved
	  OnboardingSteps.mark(data, name) -> step?   the step's number the first
	                                   time it is reached, nil after (or for an
	                                   unknown name, which errors)

	Roblox counts a later step as reaching every earlier one, so a player who
	buys before their first kill fills both.
]]

local OnboardingSteps = {}

OnboardingSteps.STEPS = table.freeze({ "Joined", "FirstKill", "FirstLevelUp", "FirstQuest", "FirstPurchase" })

export type Data = { reached: { [string]: boolean } }

local numberOf: { [string]: number } = {}
for i, name in OnboardingSteps.STEPS do
	numberOf[name] = i
end

function OnboardingSteps.fresh(): Data
	return { reached = {} }
end

function OnboardingSteps.repair(data: any): Data
	if type(data) ~= "table" or type(data.reached) ~= "table" then
		return OnboardingSteps.fresh()
	end
	local reached = {}
	for name, value in data.reached do
		if numberOf[name] and value == true then
			reached[name] = true
		end
	end
	return { reached = reached }
end

function OnboardingSteps.mark(data: Data, name: string): number?
	local step = numberOf[name]
	assert(step, `OnboardingSteps.mark: no step '{name}'`)
	if data.reached[name] then
		return nil
	end
	data.reached[name] = true
	return step
end

return OnboardingSteps
