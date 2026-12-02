--!strict
--[[
	Look (client)
	The game's light and colour grade: the "filter" that makes it read as an
	action anime RPG (user, 2026-12-02). Every value is in
	Shared.Tables.LookTuning, one look per time of day.

	  Look.set(name, seconds?)  fade to a named look (seconds defaults to
	                            LookTuning.fadeSeconds; 0 switches at once)
	  Look.current()            the name of the look now

	There is no day and night cycle yet. When there is (or a zone like the
	crater wants its own mood), it calls Look.set.

	In Studio only, F7 steps through LookTuning.order with a fade and shows the
	look's name for two seconds, to compare them in a playtest.

	The place's Lighting holds the same Golden Hour values, so Studio shows the
	look in Edit mode too. If the two ever disagree, this wins at run time.

	Private parts: Apply (Lighting and effects), Vignette (the screen edges).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local LookTuning = require(ReplicatedStorage.Shared.Tables.LookTuning)
local Tokens = require(script.Parent.Parent.Ui.Tokens)

local Apply = require(script.Apply)
local Vignette = require(script.Vignette)

local Look = {}
Look.Needs = {}

local STUDIO_KEY = Enum.KeyCode.F7
local NAME_SECONDS = 2

local localPlayer = Players.LocalPlayer
local currentName = LookTuning.current
local nameLabel: TextLabel? = nil
local nameShownAt = 0

function Look.init(_registry) end

function Look.set(name: string, seconds: number?)
	local look = LookTuning.looks[name]
	if look == nil then
		warn(`[Look] there is no look named {name}`)
		return
	end
	currentName = name
	local time = seconds or LookTuning.fadeSeconds
	Apply.fade(look :: any, LookTuning.layers, time)
	Vignette.set(if LookTuning.layers.vignette then look.vignette else nil, time)
end

function Look.current(): string
	return currentName
end

-- Studio only: the look's name at the top of the screen for a moment.
local function showName(text: string)
	local label = nameLabel
	if label == nil then
		local screen = Instance.new("ScreenGui")
		screen.Name = "LookName"
		screen.ResetOnSpawn = false
		screen.DisplayOrder = 50
		local made = Instance.new("TextLabel")
		made.AnchorPoint = Vector2.new(0.5, 0)
		made.Position = UDim2.new(0.5, 0, 0, 12)
		made.AutomaticSize = Enum.AutomaticSize.XY
		made.BackgroundColor3 = Tokens.colour.ink
		made.BorderSizePixel = 0
		made.FontFace = Tokens.font.heading
		made.TextSize = Tokens.size.text.heading
		made.TextColor3 = Tokens.colour.paper
		local padding = Instance.new("UIPadding")
		padding.PaddingLeft = UDim.new(0, 14)
		padding.PaddingRight = UDim.new(0, 14)
		padding.PaddingTop = UDim.new(0, 6)
		padding.PaddingBottom = UDim.new(0, 6)
		padding.Parent = made
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Color = Tokens.colour.brass
		stroke.Thickness = Tokens.size.ink
		stroke.Parent = made
		made.Parent = screen
		screen.Parent = localPlayer:WaitForChild("PlayerGui")
		nameLabel = made
		label = made
	end
	local shown: TextLabel = label :: TextLabel
	shown.Text = `LOOK: {string.upper(text)}  (F7)`
	shown.Visible = true
	local shownAt = os.clock()
	nameShownAt = shownAt
	task.delay(NAME_SECONDS, function()
		if nameShownAt == shownAt then
			shown.Visible = false
		end
	end)
end

function Look.start()
	-- Wait for the place's Lighting to arrive, so its effects are reused rather than doubled.
	if not game:IsLoaded() then
		game.Loaded:Wait()
	end
	Vignette.build(localPlayer:WaitForChild("PlayerGui"))
	Look.set(currentName, 0)

	if RunService:IsStudio() then
		UserInputService.InputBegan:Connect(function(input, processed)
			if processed or input.KeyCode ~= STUDIO_KEY then
				return
			end
			local order = LookTuning.order
			local index = table.find(order, currentName) or 0
			local nextName = order[index % #order + 1]
			Look.set(nextName)
			showName(LookTuning.looks[nextName].label)
		end)
	end
end

return Look
