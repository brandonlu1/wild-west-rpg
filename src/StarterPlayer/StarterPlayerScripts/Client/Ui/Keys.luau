--!strict
--[[
	Keys: the key caps the HUD and the talk screen show, read from the input
	actions' own bindings (Movement.Config.Input) so a rebinding there shows
	here. Which set shows follows UserInputService.PreferredInput: keyboard
	keys, gamepad buttons, or none on touch.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Movement = require(ReplicatedStorage.Shared.Movement)

local Keys = {}

export type Mode = "keyboard" | "gamepad" | "none"
export type Caps = { keyboard: string?, gamepad: string? }

type ActionKeys = { keyboard: Enum.KeyCode, gamepad: Enum.KeyCode }

local actions = (Movement.Config.Input.actions :: any) :: { [string]: ActionKeys }

-- Keys whose KeyCode name is long, or whose cap is a symbol.
local NAMES: { [Enum.KeyCode]: string } = {
	[Enum.KeyCode.Zero] = "0",
	[Enum.KeyCode.One] = "1",
	[Enum.KeyCode.Two] = "2",
	[Enum.KeyCode.Three] = "3",
	[Enum.KeyCode.Four] = "4",
	[Enum.KeyCode.Five] = "5",
	[Enum.KeyCode.Six] = "6",
	[Enum.KeyCode.Seven] = "7",
	[Enum.KeyCode.Eight] = "8",
	[Enum.KeyCode.Nine] = "9",
	[Enum.KeyCode.LeftShift] = "Shift",
	[Enum.KeyCode.RightShift] = "Shift",
	[Enum.KeyCode.LeftControl] = "Ctrl",
	[Enum.KeyCode.RightControl] = "Ctrl",
	[Enum.KeyCode.LeftAlt] = "Alt",
	[Enum.KeyCode.Space] = "Space",
	[Enum.KeyCode.Tab] = "Tab",
	[Enum.KeyCode.Escape] = "Esc",
	[Enum.KeyCode.Return] = "Enter",
	[Enum.KeyCode.MouseLeftButton] = "LMB",
	[Enum.KeyCode.MouseRightButton] = "RMB",
	[Enum.KeyCode.ButtonA] = "A",
	[Enum.KeyCode.ButtonB] = "B",
	[Enum.KeyCode.ButtonX] = "X",
	[Enum.KeyCode.ButtonY] = "Y",
	[Enum.KeyCode.ButtonL1] = "LB",
	[Enum.KeyCode.ButtonR1] = "RB",
	[Enum.KeyCode.ButtonL2] = "LT",
	[Enum.KeyCode.ButtonR2] = "RT",
	[Enum.KeyCode.ButtonL3] = "L3",
	[Enum.KeyCode.ButtonR3] = "R3",
	[Enum.KeyCode.DPadUp] = "↑",
	[Enum.KeyCode.DPadDown] = "↓",
	[Enum.KeyCode.DPadLeft] = "←",
	[Enum.KeyCode.DPadRight] = "→",
	[Enum.KeyCode.ButtonSelect] = "View",
	[Enum.KeyCode.ButtonStart] = "Menu",
}

function Keys.text(code: Enum.KeyCode): string
	local name = NAMES[code]
	if name then
		return name
	end
	-- Letters as the player's keyboard layout prints them (Q is A on AZERTY).
	local printed = UserInputService:GetStringForKeyCode(code)
	return if printed ~= "" then string.upper(printed) else code.Name
end

function Keys.mode(): Mode
	local preferred = UserInputService.PreferredInput
	if preferred == Enum.PreferredInput.Gamepad then
		return "gamepad"
	elseif preferred == Enum.PreferredInput.Touch then
		return "none"
	end
	return "keyboard"
end

-- Calls `fn` with the new mode each time the preferred input changes.
function Keys.onMode(fn: (Mode) -> ()): RBXScriptConnection
	return UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
		fn(Keys.mode())
	end)
end

-- An input action's caps; with no action, `keyboard` alone (a key's text).
function Keys.forAction(action: string?, keyboard: string?): Caps
	if action == nil then
		return { keyboard = keyboard, gamepad = nil }
	end
	local spec = actions[action]
	if spec == nil then
		error(`Ui.Keys: no input action '{action}' in Movement.Config.Input.actions`, 2)
	end
	return { keyboard = Keys.text(spec.keyboard), gamepad = Keys.text(spec.gamepad) }
end

-- Caps from a keyboard key and a gamepad button, either of them missing.
function Keys.caps(key: Enum.KeyCode?, button: Enum.KeyCode?): Caps
	return {
		keyboard = if key then Keys.text(key) else nil,
		gamepad = if button then Keys.text(button) else nil,
	}
end

function Keys.pick(caps: Caps, mode: Mode): string?
	if mode == "keyboard" then
		return caps.keyboard
	elseif mode == "gamepad" then
		return caps.gamepad
	end
	return nil
end

return Keys
