--!strict
--[[
	PromptKeys: the keys on the world's prompts (ProximityPrompt), set once so
	no prompt drifts back onto a key that already does something. Roblox's own
	defaults, E and X, are the roll and the crouch. A tap or click always works.

	  PromptKeys.apply(prompt, gamepad?)   both keys; `gamepad` for the one
	                                       prompt with its own button
]]

local PromptKeys = {
	keyboard = Enum.KeyCode.G,
	gamepad = Enum.KeyCode.DPadRight,
	-- The horses' Ride prompt: d-pad down, which it shares with the Tool input
	-- (ToolController gives the prompt the press).
	rideGamepad = Enum.KeyCode.DPadDown,
}

function PromptKeys.apply(prompt: ProximityPrompt, gamepad: Enum.KeyCode?)
	prompt.KeyboardKeyCode = PromptKeys.keyboard
	prompt.GamepadKeyCode = gamepad or PromptKeys.gamepad
end

return table.freeze(PromptKeys)
