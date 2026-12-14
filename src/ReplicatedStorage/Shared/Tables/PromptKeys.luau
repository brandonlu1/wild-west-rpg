--!strict
--[[
	PromptKeys: the keys on the world's prompts (ProximityPrompt), set once so
	no prompt drifts onto a key that already does something. E, Roblox's own
	default, since the NPCs' Talk (user, 2026-12-14; the roll moved to G). Not
	gamepad X, Roblox's other default: that is the crouch. A tap or click
	always works. Prompts are off while the menu or a talk has E
	(Client/Ui/PromptGate).

	  PromptKeys.apply(prompt, gamepad?)   both keys; `gamepad` for the one
	                                       prompt with its own button
]]

local PromptKeys = {
	keyboard = Enum.KeyCode.E,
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
