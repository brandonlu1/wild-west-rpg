--!strict
--[[
	Hud: the fight HUD. The hotbar row along the bottom and your health bar.

	Other controllers put their own slot in the hotbar and keep driving it:

		local slot = controllers.Hud.slot("Brand", { name = "Brand", key = "Q", order = 5, action = "Brand" })
		slot.setCooldown(left, total); slot.setLit(true); ...

	(call it from start(), after every init). Orders: 1 to 4 are the
	loadout's keys (1 PISTOL and 2 the long gun, LoadoutController; 3 and 4
	kept for the blade and the throwable), then 5 the Brand, 6 DASH. `action` makes tapping the slot
	that input on phones and with a mouse, through the action's Touch
	InputBinding, as the old hotbar slots did. Slots are Ui.Surfaces.slot, so
	their look comes from Ui.Skin.

	Hud owns two slots itself: DASH (F; shows the cooldown) and your health,
	which replaces Roblox's own health bar. On phones the health bar goes to
	the top left, out of the thumbstick's half of the screen.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local Movement = require(ReplicatedStorage.Shared.Movement)
local Ui = require(script:FindFirstAncestor("Client").Ui)

local Hud = {}

local localPlayer = Players.LocalPlayer
local gui: ScreenGui
local hotbar: Frame
local health: any
local dashSlot: any

export type SlotSpec = {
	name: string,
	icon: string?,
	key: string?, -- shown on keyboards only
	order: number,
	action: string?, -- Movement input whose Touch binding this slot becomes
}

function Hud.slot(id: string, spec: SlotSpec)
	local slot = Ui.Surfaces.slot(hotbar, {
		name = spec.name,
		icon = spec.icon,
		key = if UserInputService.KeyboardEnabled then spec.key else nil,
		layoutOrder = spec.order,
	})
	slot.button.Name = id .. "Slot"
	if spec.action then
		task.spawn(function()
			local action = Movement.Inputs.waitFor(localPlayer, spec.action :: string, 30)
			local binding = action and action:FindFirstChild("Touch")
			if binding and binding:IsA("InputBinding") then
				binding.UIButton = slot.button
			end
		end)
	end
	return slot
end

function Hud.init(_registry)
	gui = Instance.new("ScreenGui")
	gui.Name = "Hud"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 4
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets

	hotbar = Instance.new("Frame")
	hotbar.Name = "Hotbar"
	hotbar.BackgroundTransparency = 1
	hotbar.AnchorPoint = Vector2.new(0.5, 1)
	hotbar.Position = UDim2.new(0.5, 0, 1, -22)
	hotbar.Size = UDim2.fromOffset(0, Ui.Tokens.size.slot.Y + 8)
	hotbar.AutomaticSize = Enum.AutomaticSize.X
	hotbar.Parent = gui
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.VerticalAlignment = Enum.VerticalAlignment.Bottom
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, Ui.Tokens.size.gap + 4)
	list.Parent = hotbar

	health = Ui.Surfaces.bar(gui, { name = "Health", width = 240, height = 20, star = true, showNumbers = true })
	if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		health.root.Position = UDim2.fromOffset(34, 14)
	else
		health.root.AnchorPoint = Vector2.new(0, 1)
		health.root.Position = UDim2.new(0, 34, 1, -30)
	end
end

local function update()
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	health.root.Visible = humanoid ~= nil
	if humanoid then
		health.set(humanoid.Health, humanoid.MaxHealth)
	end
	if character and dashSlot then
		local started = Movement.Dash.startedAt(character)
		local total = Movement.Config.Dash.cooldown
		local left = if started then math.max(0, started + total - time()) else 0
		dashSlot.setCooldown(left, total)
		dashSlot.setLit(Movement.Dash.isActive(character, time()))
	end
end

function Hud.start()
	-- The touch DASH button (MovementController) already takes the Dash input
	-- on phones, so this slot shows the cooldown and nothing else.
	dashSlot = Hud.slot("Dash", { name = "Dash", icon = "dash", key = "F", order = 6 })
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
	end)
	gui.Parent = localPlayer:WaitForChild("PlayerGui")
	RunService.RenderStepped:Connect(update)
end

return Hud
