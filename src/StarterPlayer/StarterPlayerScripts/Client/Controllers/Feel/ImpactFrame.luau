--!strict
--[[
	Feel.ImpactFrame: for two or three frames the picture turns into stark,
	high-contrast shapes, then snaps back (design doc section 8). The strongest
	"that was huge" signal, so it is rationed.

	  frame 0  high contrast: no colour, full contrast, a warm tint
	  frame 1  black silhouettes on white: the world washed out, the attacker
	           and the target filled black on top of everything, radial speed
	           lines
	  frame 2  normal colours again; the speed lines fade over 4 frames

	Rules: at most one every 1.5 seconds on a device (under three flashes a
	second); only the attacker and the target see it; never for ordinary
	enemies (Feel decides who qualifies). With flash reduction on it is a
	four-frame warm tint and speed lines, no white or stark frames. With
	reduce motion on there are no speed lines.

	Not yet checked on a phone: the design asks for that before relying on the
	silhouette frame, with a tint-and-speed-lines fallback if it doesn't read.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Settings = require(script.Parent.Settings)
local Tuning = require(ReplicatedStorage.Shared.Tables.FeelTuning)

local ImpactFrame = {}

local FRAME = 1 / 60
local LINES = 30

local correction: ColorCorrectionEffect? = nil
local silhouettes: { Highlight } = {}
local lines: Frame? = nil
local folder: Instance? = nil
local lastAt = -math.huge
local age: number? = nil -- seconds into the current impact frame, or nil
local phase = -1
local reduced = false
local subjects: { Model } = {}

function ImpactFrame.setFolder(parent: Instance)
	folder = parent
end

local function setLines(transparency: number)
	if lines == nil then
		return
	end
	lines.Visible = transparency < 1
	for _, line in lines:GetChildren() do
		if line:IsA("Frame") then
			line.BackgroundTransparency = transparency
		end
	end
end

local function clearSilhouettes()
	for _, highlight in silhouettes do
		highlight:Destroy()
	end
	table.clear(silhouettes)
end

local function enter(newPhase: number)
	phase = newPhase
	local c = correction
	if c == nil then
		return
	end
	if reduced then
		-- Flash reduction: a warm tint for four frames, then gone. No white, no stark frame.
		c.Enabled = newPhase == 0
		c.Saturation, c.Contrast, c.Brightness = -0.2, 0.1, 0
		c.TintColor = Tuning.impactFrame.tint
		if newPhase == 0 and not Settings.reduceMotion() then
			setLines(0.2)
		end
		return
	end
	if newPhase == 0 then
		c.Saturation, c.Contrast, c.Brightness = -1, 1, 0
		c.TintColor = Tuning.impactFrame.tint
		c.Enabled = true
	elseif newPhase == 1 then
		c.Saturation, c.Contrast, c.Brightness = -1, 0.4, 0.75 -- washed near white
		c.TintColor = Color3.new(1, 1, 1)
		for _, model in subjects do
			if model.Parent then
				local highlight = Instance.new("Highlight")
				highlight.Name = "ImpactSilhouette"
				highlight.Adornee = model
				highlight.FillColor = Color3.new(0, 0, 0)
				highlight.FillTransparency = 0
				highlight.OutlineTransparency = 1
				highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
				highlight.Parent = folder
				table.insert(silhouettes, highlight)
			end
		end
		if not Settings.reduceMotion() then
			setLines(0)
		end
	else
		c.Enabled = false
		clearSilhouettes()
	end
end

-- Plays one, if 1.5 seconds have passed since the last. `models`: the attacker and the target.
function ImpactFrame.play(models: { Model }): boolean
	if not Settings.layer("impactFrame") or correction == nil then
		return false
	end
	local now = os.clock()
	if now - lastAt < Tuning.impactFrame.minGap then
		return false
	end
	lastAt = now
	subjects = models
	reduced = Settings.flashReduction()
	age = 0
	enter(0)
	return true
end

function ImpactFrame.update(dt: number)
	if age == nil then
		return
	end
	local t = age + dt
	age = t
	local fade = Settings.frames(Tuning.impactFrame.linesFade)
	if reduced then
		if phase == 0 and t >= FRAME * 4 then
			enter(2)
		end
		if phase == 2 then
			local gone = math.clamp((t - FRAME * 4) / fade, 0, 1)
			setLines(0.2 + 0.8 * gone)
			if gone >= 1 then
				age = nil
			end
		end
		return
	end
	-- Each frame of the sequence is shown for at least one drawn frame.
	if phase == 0 and t >= FRAME then
		enter(1)
	elseif phase == 1 and t >= FRAME * 2 then
		enter(2)
	elseif phase == 2 then
		local gone = math.clamp((t - FRAME * 2) / fade, 0, 1)
		setLines(gone)
		if gone >= 1 then
			age = nil
		end
	end
end

function ImpactFrame.start()
	local c = Instance.new("ColorCorrectionEffect")
	c.Name = "FeelImpactFrame"
	c.Enabled = false
	c.Parent = Lighting
	correction = c

	-- Radial speed lines: thin dark bars around the edge of the screen, pointing at the middle.
	local gui = Instance.new("ScreenGui")
	gui.Name = "FeelSpeedLines"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 4
	local holder = Instance.new("Frame")
	holder.Name = "Lines"
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.fromScale(1, 1)
	holder.Visible = false
	holder.Parent = gui
	local rng = Random.new(7)
	for i = 1, LINES do
		local angle = (i / LINES) * 2 * math.pi + rng:NextNumber(-0.06, 0.06)
		local inner = rng:NextNumber(0.3, 0.42) -- how far from the middle the line starts, as a share of the screen's height
		local length = rng:NextNumber(0.22, 0.5)
		local line = Instance.new("Frame")
		line.BackgroundColor3 = Color3.fromRGB(42, 33, 27)
		line.BorderSizePixel = 0
		line.SizeConstraint = Enum.SizeConstraint.RelativeYY -- its length is a share of the screen's height
		line.Size = UDim2.new(length, 0, 0, rng:NextInteger(2, 5))
		line.Rotation = math.deg(angle)
		-- A frame turns about its own middle, so that middle is what gets
		-- placed along the ray (layout, below).
		line.AnchorPoint = Vector2.new(0.5, 0.5)
		line.Position = UDim2.fromScale(0.5, 0.5)
		line:SetAttribute("Middle", inner + length / 2)
		line:SetAttribute("Angle", angle)
		line.Parent = holder
	end
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	lines = holder

	-- Lay the lines out against the real screen size, and again when it changes.
	local function layout()
		local size = holder.AbsoluteSize
		for _, line in holder:GetChildren() do
			if line:IsA("Frame") then
				local middle = (line:GetAttribute("Middle") :: number) * size.Y
				local angle = line:GetAttribute("Angle") :: number
				line.Position = UDim2.new(0.5, math.cos(angle) * middle, 0.5, math.sin(angle) * middle)
			end
		end
	end
	holder:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
	layout()
end

return ImpactFrame
