--!strict
--[[
	Look.Vignette: soft dark screen edges that frame the action.

	Roblox has no vignette effect, so it is four full-width or full-height
	frames, each with a UIGradient that runs from dark at the screen edge to
	clear further in. Where two overlap, the corners come out darker, as a
	round vignette's would. No image to upload.

	It sits under every other screen (DisplayOrder -10), so the HUD is never
	darkened.
]]

local TweenService = game:GetService("TweenService")

export type Settings = { strength: number, depth: number, colour: Color3 }

local Vignette = {}

-- Transparency along each gradient: solid at the screen edge, gone by the far end.
local SHAPE = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.35, 0.6),
	NumberSequenceKeypoint.new(0.7, 0.9),
	NumberSequenceKeypoint.new(1, 1),
})
local SIDE = 0.75 -- the side edges are this share of the top and bottom depth

local gui: ScreenGui? = nil
local edges: { { frame: Frame, side: string } } = {}

-- Makes the frames, hidden, under `parent` (the PlayerGui).
function Vignette.build(parent: Instance)
	if gui then
		return
	end
	local screen = Instance.new("ScreenGui")
	screen.Name = "LookVignette"
	screen.IgnoreGuiInset = true
	screen.ResetOnSpawn = false
	screen.DisplayOrder = -10
	-- Gradient rotation: 0 runs left to right, 90 top to bottom.
	for side, rotation in { top = 90, bottom = 270, left = 0, right = 180 } do
		local frame = Instance.new("Frame")
		frame.Name = side
		frame.BorderSizePixel = 0
		frame.BackgroundTransparency = 1
		frame.Active = false
		frame.Interactable = false
		local gradient = Instance.new("UIGradient")
		gradient.Rotation = rotation
		gradient.Transparency = SHAPE
		gradient.Parent = frame
		frame.Parent = screen
		table.insert(edges, { frame = frame, side = side })
	end
	screen.Parent = parent
	gui = screen
end

local function layout(depth: number)
	local across = depth * SIDE
	for _, edge in edges do
		local frame = edge.frame
		if edge.side == "top" then
			frame.Size, frame.Position = UDim2.fromScale(1, depth), UDim2.fromScale(0, 0)
		elseif edge.side == "bottom" then
			frame.Size, frame.Position = UDim2.fromScale(1, depth), UDim2.fromScale(0, 1 - depth)
		elseif edge.side == "left" then
			frame.Size, frame.Position = UDim2.fromScale(across, 1), UDim2.fromScale(0, 0)
		else
			frame.Size, frame.Position = UDim2.fromScale(across, 1), UDim2.fromScale(1 - across, 0)
		end
	end
end

-- Fades to `settings` over `seconds`; nil fades it out.
function Vignette.set(settings: Settings?, seconds: number)
	local transparency = if settings then 1 - math.clamp(settings.strength, 0, 1) else 1
	if settings then
		layout(settings.depth)
	end
	local info = TweenInfo.new(math.max(seconds, 0), Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
	for _, edge in edges do
		local goal: { [string]: any } = { BackgroundTransparency = transparency }
		if settings then
			goal.BackgroundColor3 = settings.colour
		end
		if seconds > 0 then
			TweenService:Create(edge.frame, info, goal):Play()
		else
			for prop, value in goal do
				(edge.frame :: any)[prop] = value
			end
		end
	end
end

return Vignette
