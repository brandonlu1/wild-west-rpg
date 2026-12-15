--!strict
--[[
	PromptGate: turns the world's prompts off on this device while something
	else owns their key (E, Tables/PromptKeys): the menu shell, where Q and E
	change tabs, and a talk, where E moves the talk on. Each owner holds the
	gate by name, so one letting go never brings prompts back while another
	still holds them.

	  PromptGate.hold(owner)      prompts off
	  PromptGate.release(owner)   prompts back once nobody holds them
]]

local ProximityPromptService = game:GetService("ProximityPromptService")

local holders: { [string]: true } = {}

local PromptGate = {}

local function apply()
	ProximityPromptService.Enabled = next(holders) == nil
end

function PromptGate.hold(owner: string)
	holders[owner] = true
	apply()
end

function PromptGate.release(owner: string)
	holders[owner] = nil
	apply()
end

return PromptGate
