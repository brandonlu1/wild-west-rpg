--!strict
--[[
	Feel.HitMarkers: the mark on the crosshair that says a shot connected
	(design doc section 5.3). Shape and size differ, not only colour, so they
	work for colourblind players.

	  Body hit    white X, 24 px, 4 frames
	  Headshot    gold X, 30 px, with four small ticks around it, 6 frames
	  Knock-out   a bigger X that expands, then holds, 18 frames

	Its own ScreenGui at the middle of the screen, separate from
	AimController's crosshair.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Settings = require(script.Parent.Settings)
local Tuning = require(ReplicatedStorage.Shared.Tables.FeelTuning)

local HitMarkers = {}

local root: Frame? = nil
local scale: UIScale? = nil
local arms: { Frame } = {}
local ticks: { Frame } = {}
local left = 0
local total = 1
local expands = false

local BASE = 24 -- the X is drawn at this size and scaled

local function bar(parent: Instance, position: UDim2, size: UDim2, rotation: number): Frame
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = position
	f.Size = size
	f.Rotation = rotation
	f.BorderSizePixel = 0
	f.Parent = parent
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(42, 33, 27)
	stroke.Thickness = 1
	stroke.Parent = f
	return f
end

-- kind: "body", "headshot" or "knockout".
function HitMarkers.show(kind: string)
	if not Settings.layer("markers") or root == nil then
		return
	end
	local spec = (Tuning.markers :: { [string]: any })[kind]
	if spec == nil then
		return
	end
	-- A knock-out mark is not replaced by a lesser one while it shows.
	if expands and left > 0 and kind ~= "knockout" then
		return
	end
	for _, arm in arms do
		arm.BackgroundColor3 = spec.color
	end
	for _, tick in ticks do
		tick.BackgroundColor3 = spec.color
		tick.Visible = spec.ticks == true
	end
	total = Settings.frames(spec.frames)
	left = total
	expands = spec.expands == true;
	(scale :: UIScale).Scale = spec.size / BASE * (if expands then 0.6 else 1);
	(root :: Frame).Visible = true
	root:SetAttribute("Size", spec.size)
end

function HitMarkers.update(dt: number)
	if root == nil or scale == nil or not root.Visible then
		return
	end
	left -= dt
	if left <= 0 then
		root.Visible = false
		expands = false
		return
	end
	if expands then
		-- Grows over the first third, then holds.
		local grown = math.clamp((total - left) / (total / 3), 0, 1)
		local size = (root:GetAttribute("Size") :: number?) or BASE
		scale.Scale = size / BASE * (0.6 + 0.4 * grown)
	end
end

function HitMarkers.start()
	local gui = Instance.new("ScreenGui")
	gui.Name = "FeelHitMarker"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 6
	local frame = Instance.new("Frame")
	frame.Name = "Root"
	frame.BackgroundTransparency = 1
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromOffset(BASE * 2, BASE * 2)
	frame.Visible = false
	frame.Parent = gui
	local s = Instance.new("UIScale")
	s.Parent = frame
	-- The X: four short arms leaving a gap at the centre for the crosshair.
	for _, corner in { Vector2.new(-1, -1), Vector2.new(1, -1), Vector2.new(-1, 1), Vector2.new(1, 1) } do
		table.insert(
			arms,
			bar(frame, UDim2.new(0.5, corner.X * 8, 0.5, corner.Y * 8), UDim2.fromOffset(9, 3), if corner.X * corner.Y > 0 then 45 else -45)
		)
	end
	-- Four small ticks at the compass points, for a headshot.
	for _, side in { Vector2.new(0, -1), Vector2.new(0, 1), Vector2.new(-1, 0), Vector2.new(1, 0) } do
		table.insert(
			ticks,
			bar(frame, UDim2.new(0.5, side.X * 17, 0.5, side.Y * 17), UDim2.fromOffset(if side.X == 0 then 2 else 5, if side.X == 0 then 5 else 2), 0)
		)
	end
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	root = frame
	scale = s
end

return HitMarkers
