--!strict
--[[
	DevList: F6 in Studio (or for the game's owner) lists every surface in
	Shared/Screens; a click shows it with its sample data, so every screen
	can be looked at before its backend exists. A private part of
	ScreenController.

	  DevList.start(api)   api = { open(id), toggleHud(id), hudSamples(on),
	                               closeAll(), notices (Notices' samples, each
	                               { name, run }), spawnWorld(id), clearWorld() }
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Screens = require(ReplicatedStorage.Shared.Screens)
local Ui = require(script:FindFirstAncestor("Client").Ui)
local Render = require(script.Parent.Render)

local DevList = {}

local KEY = Enum.KeyCode.F6
local C = Ui.Tokens.colour
local GROUPS = {
	{ "hud", "HUD bits (click to show or hide a sample)" },
	{ "satchel", "Satchel tabs" },
	{ "screen", "Screens" },
	{ "popup", "Popups" },
	{ "moment", "Moments" },
	{ "world", "World labels (a sample appears in front of you)" },
}

local function heading(parent: Instance, text: string, order: number)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.FontFace = Ui.Tokens.font.heading
	l.TextSize = 14
	l.TextColor3 = C.sun
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextWrapped = true
	l.AutomaticSize = Enum.AutomaticSize.Y
	l.Size = UDim2.new(1, -10, 0, 0)
	l.LayoutOrder = order
	l.Text = text
	l.Parent = parent
end

function DevList.start(api: any)
	local gui = Instance.new("ScreenGui")
	gui.Name = "ScreensDev"
	gui.ResetOnSpawn = false
	gui.Enabled = false
	gui.DisplayOrder = 21
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets

	local frame = Instance.new("Frame")
	frame.Position = UDim2.fromOffset(8, 8)
	frame.Size = UDim2.new(0, 260, 1, -16)
	frame.BackgroundColor3 = C.ink
	frame.BackgroundTransparency = 0.1
	frame.BorderSizePixel = 0
	frame.Parent = gui

	-- frees the mouse while the list shows (aiming locks it to the centre)
	local hide = Instance.new("TextButton")
	hide.Modal = true
	hide.Text = "x"
	hide.TextSize = 16
	hide.TextColor3 = C.textOnInk
	hide.BackgroundTransparency = 1
	hide.AnchorPoint = Vector2.new(1, 0)
	hide.Position = UDim2.new(1, -2, 0, 2)
	hide.Size = UDim2.fromOffset(24, 24)
	hide.ZIndex = 5
	hide.Parent = frame
	hide.Activated:Connect(function()
		gui.Enabled = false
	end)

	local scroll = Instance.new("ScrollingFrame")
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.Position = UDim2.fromOffset(8, 8)
	scroll.Size = UDim2.new(1, -12, 1, -16)
	scroll.CanvasSize = UDim2.new()
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 6
	scroll.Parent = frame
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 4)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroll

	local order = 0
	local function nextOrder(): number
		order += 1
		return order
	end
	local function button(text: string, fn: () -> ())
		local b = Render.smallButton(scroll, text, "secondary", nextOrder(), 220)
		b.button.Activated:Connect(fn)
	end

	heading(scroll, `SCREENS (F6): {#Screens.list} placeholders`, nextOrder())
	local hudOn = api.hudSamplesShown == true
	button("All HUD samples", function()
		hudOn = not hudOn
		api.hudSamples(hudOn)
	end)
	button("Close all", function()
		api.closeAll()
	end)
	button("Clear world samples", function()
		api.clearWorld()
	end)

	heading(scroll, "Notices (the popups over the HUD)", nextOrder())
	for _, sample in api.notices do
		button(sample.name, sample.run)
	end

	for _, group in GROUPS do
		heading(scroll, group[2], nextOrder())
		for _, spec in Screens.list do
			if spec.group ~= group[1] then
				continue
			end
			local id = spec.id
			button(id, function()
				if spec.group == "hud" then
					api.toggleHud(id)
				elseif spec.group == "world" then
					api.spawnWorld(id)
				else
					api.open(id)
				end
			end)
		end
	end

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		if input.KeyCode == KEY then
			gui.Enabled = not gui.Enabled
		end
	end)
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

return DevList
