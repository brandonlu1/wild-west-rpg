--!strict
--[[
	DialogueController.Input: the talk's keys, an InputContext above the
	game's (Movement.Config.Input) that sinks every key it binds, so nothing
	underneath jumps, shoots, rolls or turns while a talk is up:
	  Advance   E (the talk key), Space, Enter, gamepad A
	  Leave     gamepad B (Escape opens Roblox's menu, which ends a talk too)
	  Pick 1..4 the number keys: an answer, or the quest card's two buttons
	  Focus     the arrows and the d-pad move the gamepad's highlight
	  Block     every other key of the game's actions
	The mouse buttons stay free for the screen's buttons. So do the walking
	keys, as in the menu: one let go while sunk could stay held after, and
	Movement.Talk already stops the legs.

	  Input.new(handlers) -> Input     built off; parented to the local player
	  input.setEnabled(on)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Movement = require(ReplicatedStorage.Shared.Movement)

local CONTEXT = "TalkContext"
local ABOVE_PLAY = 1000 -- the talk's keys win over the game's PlayContext, as the menu's do

local K = Enum.KeyCode
local PICK_KEYS = { K.One, K.Two, K.Three, K.Four }

export type Handlers = {
	advance: () -> (),
	leave: () -> (),
	pick: (index: number) -> (),
	focus: (step: number) -> (),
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

	local function action(name: string, keys: { Enum.KeyCode }, pressed: (() -> ())?)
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
		if pressed then
			a.Pressed:Connect(pressed)
		end
		a.Parent = context
	end

	action("Advance", { K.E, K.Space, K.Return, K.ButtonA }, handlers.advance)
	action("Leave", { K.ButtonB }, handlers.leave)
	for i, key in PICK_KEYS do
		action(`Pick{i}`, { key }, function()
			handlers.pick(i)
		end)
	end
	action("FocusBack", { K.Up, K.Left, K.DPadUp, K.DPadLeft }, function()
		handlers.focus(-1)
	end)
	action("FocusOn", { K.Down, K.Right, K.DPadDown, K.DPadRight }, function()
		handlers.focus(1)
	end)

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
	action("Block", blocked, nil)

	context.Parent = Players.LocalPlayer
	return {
		setEnabled = function(on: boolean)
			context.Enabled = on
		end,
	}
end

return Input
