-- Tests for ReplicatedStorage.Shared.Tables.PromptKeys: every world prompt
-- takes its keys from here, and they clash with no movement input.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Config = require(ReplicatedStorage.Shared.Movement.Config)
	local PromptKeys = require(ReplicatedStorage.Shared.Tables.PromptKeys)
	local expect = t.expect

	local function actionsOn(code)
		local names = {}
		for name, action in Config.Input.actions :: any do
			if action.keyboard == code or action.gamepad == code then
				table.insert(names, name)
			end
		end
		return names
	end

	t.test("apply sets both keys on a prompt", function()
		local prompt = Instance.new("ProximityPrompt")
		PromptKeys.apply(prompt)
		expect.equal(prompt.KeyboardKeyCode, PromptKeys.keyboard)
		expect.equal(prompt.GamepadKeyCode, PromptKeys.gamepad)
		PromptKeys.apply(prompt, PromptKeys.rideGamepad)
		expect.equal(prompt.KeyboardKeyCode, PromptKeys.keyboard)
		expect.equal(prompt.GamepadKeyCode, PromptKeys.rideGamepad)
	end)

	t.test("the prompt keys are free of movement and weapon inputs", function()
		expect.equal(#actionsOn(PromptKeys.keyboard), 0)
		expect.equal(#actionsOn(PromptKeys.gamepad), 0)
	end)

	t.test("the Ride prompt's button is shared with the Tool input only", function()
		expect.deepEqual(actionsOn(PromptKeys.rideGamepad), { "Tool" })
	end)
end
