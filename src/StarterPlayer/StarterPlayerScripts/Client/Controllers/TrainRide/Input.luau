--!strict
--[[
	TrainRide.Input: the ride's keys, over the game's (as the talk's are). Space,
	Enter or the pad's A held skips the cut scene; the pad's Y buys SKIP THE
	REST. Every other game key is swallowed: the rider's legs are on a train.

	  Input.new(handlers) -> Input
	  input.setEnabled(on)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Movement = require(ReplicatedStorage.Shared.Movement)

local CONTEXT = "TrainRideContext"
local ABOVE_PLAY = 1000 -- the ride's keys win over the game's PlayContext, as the talk's do

local K = Enum.KeyCode

export type Handlers = {
	hold: (down: boolean) -> (),
	skipRest: () -> (),
}

export type Input = {
	setEnabled: (on: boolean) -> (),
}

local Input = {}

function Input.new(handlers: Handlers): Input
	local context = Instance.new("InputContext")
	context.Name = CONTEXT
	context.Priority = Movement.Config.Input.priority + ABOVE_PLAY
	context.Sink = true
	context.Enabled = false
	local taken: { Enum.KeyCode } = {}

	local function action(name: string, keys: { Enum.KeyCode }): InputAction
		local a = Instance.new("InputAction")
		a.Name = name
		a.Type = Enum.InputActionType.Bool
		for i, key in keys do
			local binding = Instance.new("InputBinding")
			binding.Name = `{name}{i}`
			binding.KeyCode = key
			binding.Parent = a
			table.insert(taken, key)
		end
		a.Parent = context
		return a
	end

	local hold = action("SkipCut", { K.Space, K.Return, K.ButtonA })
	hold.Pressed:Connect(function()
		handlers.hold(true)
	end)
	hold.Released:Connect(function()
		handlers.hold(false)
	end)
	action("SkipRest", { K.ButtonY }).Pressed:Connect(handlers.skipRest)

	local blocked: { Enum.KeyCode } = {}
	local function block(key: Enum.KeyCode?)
		local mouse = key == K.MouseLeftButton or key == K.MouseRightButton
		if key and not mouse and not table.find(taken, key) and not table.find(blocked, key) then
			table.insert(blocked, key)
		end
	end
	for _, keys in Movement.Config.Input.actions do
		block(keys.keyboard)
		block(keys.gamepad)
	end
	action("Block", blocked)

	context.Parent = Players.LocalPlayer
	return {
		setEnabled = function(on: boolean)
			context.Enabled = on
			if not on then
				handlers.hold(false)
			end
		end,
	}
end

return Input
