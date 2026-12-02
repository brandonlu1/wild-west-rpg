--!strict
--[[
	Look (client)
	The game's light and colour grade, from Shared.Tables.LookTuning: an
	always-on neutral filter, and light that follows the day and night clock
	(Shared.Util.DayClock, started by the server's DayCycle).

	  Look.hour()   the hour this device is drawing

	The light is redrawn whenever the hour has moved a little (about six
	times a second at the default day length), so the sun and the colours
	move smoothly.

	In Studio only, F7 moves this device's clock 3 hours ahead, gliding over a
	second and a half, and shows the time: a way to see every part of the day
	in a playtest without waiting. It doesn't change the server's clock.

	The place's Lighting holds the filter and the 9:00 light, so Studio shows
	the look in Edit mode too. At run time this controller sets everything.

	Private parts: Apply (Lighting and effects), Vignette (the screen edges).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local DayClock = require(ReplicatedStorage.Shared.Util.DayClock)
local LookTuning = require(ReplicatedStorage.Shared.Tables.LookTuning)
local Tokens = require(script.Parent.Parent.Ui.Tokens)

local Apply = require(script.Apply)
local Vignette = require(script.Vignette)

local Look = {}
Look.Needs = {}

local MIN_STEP = 0.002 -- hours the clock must move before the light is redrawn
local STUDIO_KEY = Enum.KeyCode.F7
local STUDIO_STEP = 3 -- hours per press
local GLIDE_SECONDS = 1.5
local NAME_SECONDS = 2

local localPlayer = Players.LocalPlayer

-- Studio preview: hours added to the clock on this device, gliding from `glideFrom` to `glideTo`.
local glideFrom, glideTo, glideAt = 0, 0, -math.huge
local nameLabel: TextLabel? = nil
local nameShownAt = 0

local function previewOffset(): number
	local t = math.clamp((os.clock() - glideAt) / GLIDE_SECONDS, 0, 1)
	return glideFrom + (glideTo - glideFrom) * (t * t * (3 - 2 * t))
end

function Look.hour(): number
	return (DayClock.hour() + previewOffset()) % 24
end

function Look.init(_registry) end

-- Studio only: a label at the top of the screen for a moment.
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
	shown.Text = text
	shown.Visible = true
	local shownAt = os.clock()
	nameShownAt = shownAt
	task.delay(NAME_SECONDS, function()
		if nameShownAt == shownAt then
			shown.Visible = false
		end
	end)
end

-- The keyframe nearest `hour`, for the Studio label.
local function partOfDay(hour: number): string
	local a, b, t = Apply.around(LookTuning.times, hour)
	return if t < 0.5 then a.name else b.name
end

function Look.start()
	-- Wait for the place's Lighting to arrive, so its effects are reused rather than doubled.
	if not game:IsLoaded() then
		game.Loaded:Wait()
	end
	local filter = LookTuning.filter
	Apply.filter(filter :: any, LookTuning.layers :: any)
	Vignette.build(localPlayer:WaitForChild("PlayerGui"))
	Vignette.set(if LookTuning.layers.vignette then filter.vignette else nil, 0)

	local drawn: number? = nil
	local function draw()
		local hour = Look.hour()
		local last = drawn
		if last == nil or math.abs((hour - last + 12) % 24 - 12) >= MIN_STEP then
			Apply.time(LookTuning.times, hour)
			drawn = hour
		end
	end
	draw()
	RunService.Heartbeat:Connect(draw)

	if RunService:IsStudio() then
		UserInputService.InputBegan:Connect(function(input, processed)
			if processed or input.KeyCode ~= STUDIO_KEY then
				return
			end
			glideFrom = previewOffset()
			glideTo += STUDIO_STEP
			glideAt = os.clock()
			local target = (DayClock.hour() + glideTo) % 24
			local hours = math.floor(target)
			local minutes = math.floor((target - hours) * 60)
			showName(string.format("%d:%02d  %s   (F7: +3 h)", hours, minutes, string.upper(partOfDay(target))))
		end)
	end
end

return Look
