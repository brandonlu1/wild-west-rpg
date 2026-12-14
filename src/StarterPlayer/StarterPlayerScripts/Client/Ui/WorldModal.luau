--!strict
--[[
	WorldModal: what every screen opened at a spot in the world needs around it:
	a scrim that catches taps meant for the world, gamepad B to close, closing
	with the Roblox menu, and closing once the player walks out of reach.

	  WorldModal.new(host, name, dismiss) -> modal    host: the claimed ScreenGui
	  modal.open(spot, reach)                          spot nil: no walk-off check
	  modal.close()
]]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Movement = require(ReplicatedStorage.Shared.Movement)

local SCRIM = Color3.fromRGB(26, 17, 10)
local SCRIM_SEE_THROUGH = 0.55
local INPUT_WAIT = 30 -- seconds for the movement inputs gamepad B sits above

export type Modal = {
	open: (spot: Vector3?, reach: number?) -> (),
	close: () -> (),
}

local WorldModal = {}

function WorldModal.new(host: ScreenGui, name: string, dismiss: () -> ()): Modal
	local localPlayer = Players.LocalPlayer
	local isOpen = false
	local context: InputContext? = nil
	local walkOff: RBXScriptConnection? = nil

	-- just under the screen layer, so it never covers the screen itself
	local scrimGui = Instance.new("ScreenGui")
	scrimGui.Name = name .. "Scrim"
	scrimGui.ResetOnSpawn = false
	scrimGui.DisplayOrder = host.DisplayOrder - 1
	scrimGui.ScreenInsets = Enum.ScreenInsets.None
	scrimGui.Enabled = false
	local scrim = Instance.new("TextButton")
	scrim.Name = "Scrim"
	scrim.Text = ""
	scrim.AutoButtonColor = false
	scrim.Size = UDim2.fromScale(1, 1)
	scrim.BackgroundColor3 = SCRIM
	scrim.BackgroundTransparency = SCRIM_SEE_THROUGH
	scrim.BorderSizePixel = 0
	scrim.Selectable = false
	scrim.Parent = scrimGui

	-- B closes in a context above the movement inputs that sinks it, so it doesn't also dodge.
	local function bindClose()
		local dodge = Movement.Inputs.waitFor(localPlayer, "Dodge", INPUT_WAIT)
		local play = dodge and dodge.Parent
		if play == nil or not play:IsA("InputContext") then
			warn(`WorldModal: no movement inputs; gamepad B won't close {name}`)
			return
		end
		local close = Instance.new("InputContext")
		close.Name = name
		close.Priority = play.Priority + 1
		close.Sink = true
		close.Enabled = isOpen
		local action = Instance.new("InputAction")
		action.Name = "Close"
		action.Type = Enum.InputActionType.Bool
		action.Parent = close
		local binding = Instance.new("InputBinding")
		binding.KeyCode = Enum.KeyCode.ButtonB
		binding.Parent = action
		action.Pressed:Connect(dismiss)
		close.Parent = play.Parent
		context = close
	end

	local function set(value: boolean)
		isOpen = value
		scrimGui.Enabled = value
		if context then
			context.Enabled = value
		end
		if walkOff then
			walkOff:Disconnect()
			walkOff = nil
		end
	end

	task.spawn(function()
		scrimGui.Parent = localPlayer:WaitForChild("PlayerGui")
		bindClose()
	end)
	GuiService.MenuOpened:Connect(function()
		if isOpen then
			dismiss()
		end
	end)

	return {
		open = function(spot, reach)
			set(true)
			if spot == nil or reach == nil then
				return
			end
			walkOff = RunService.Heartbeat:Connect(function()
				local character = localPlayer.Character
				local body = character and character:FindFirstChild("HumanoidRootPart")
				-- the server's own reach, so the screen never outlives the server's yes
				if body == nil or not body:IsA("BasePart") or (body.Position - spot).Magnitude > reach then
					dismiss()
				end
			end)
		end,
		close = function()
			set(false)
		end,
	}
end

return WorldModal
