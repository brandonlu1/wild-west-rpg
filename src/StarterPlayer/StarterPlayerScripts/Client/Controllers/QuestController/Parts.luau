--!strict
-- The small pieces the Quests tab and the job board share: placed text, buttons,
-- scrolling lists, meters and reward chips, all in the glass look.

local Ui = require(script:FindFirstAncestor("Client").Ui)

local Glass = Ui.Glass
local Core = Glass.Core
local C = Glass.C
local F = Glass.F

export type Words = {
	font: Font?,
	size: number,
	colour: Color3?,
	alignX: Enum.TextXAlignment?,
	alignY: Enum.TextYAlignment?,
	wrap: boolean?,
	z: number?,
}

local Parts = {}

function Parts.spot(item: GuiObject, x: number, y: number, w: number, h: number)
	item.Position = UDim2.fromOffset(x, y)
	item.Size = UDim2.fromOffset(w, h)
end

-- Text in a box; one line cut with an ellipsis unless `wrap`.
function Parts.text(parent: Instance, content: string, x: number, y: number, w: number, h: number, words: Words): TextLabel
	local text = Core.text(parent, "Text", {
		font = words.font or F.body,
		size = words.size,
		colour = words.colour or C.text,
		alignX = words.alignX or Enum.TextXAlignment.Left,
		alignY = words.alignY,
		z = words.z or 3,
	})
	local label = text.label
	Parts.spot(label, x, y, w, h)
	if words.wrap then
		label.TextWrapped = true
		label.TextYAlignment = words.alignY or Enum.TextYAlignment.Top
	end
	label.TextTruncate = Enum.TextTruncate.AtEnd
	text.set(content)
	return label
end

-- kind "primary" (gold), "secondary" or "danger"
function Parts.button(parent: Instance, content: string, kind: string, x: number, y: number, w: number, h: number, press: () -> ()): TextButton
	local button = Core.button(parent, content, kind, Vector2.new(w, h))
	button.root.ZIndex = 4
	button.root.Position = UDim2.fromOffset(x, y)
	button.button.Activated:Connect(press)
	return button.button
end

function Parts.panel(parent: Instance, name: string, x: number, y: number, w: number, h: number): GuiObject
	local plate = Core.plate(parent, name, { radius = if h < 100 then 12 else 18, glass = 0.34, glow = false })
	Parts.spot(plate.root, x, y, w, h)
	return plate.root
end

function Parts.scroller(parent: Instance, name: string, x: number, y: number, w: number, h: number): ScrollingFrame
	local scroller = Instance.new("ScrollingFrame")
	scroller.Name = name
	scroller.BackgroundTransparency = 1
	scroller.BorderSizePixel = 0
	scroller.ScrollingDirection = Enum.ScrollingDirection.Y
	scroller.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroller.CanvasSize = UDim2.new()
	scroller.ScrollBarThickness = 4
	scroller.ScrollBarImageColor3 = C.silver
	scroller.ScrollBarImageTransparency = 0.4
	scroller.ZIndex = 2
	Parts.spot(scroller, x, y, w, h)
	scroller.Parent = parent
	return scroller
end

function Parts.meter(parent: Instance, x: number, y: number, w: number, h: number, share: number, colour: Color3)
	local track = Core.frame(parent, "Meter", 3)
	track.BackgroundTransparency = 0.45
	track.BackgroundColor3 = C.night
	Parts.spot(track, x, y, w, h)
	Core.corner(track)
	if share > 0 then
		local fill = Core.frame(track, "Fill", 4)
		fill.BackgroundTransparency = 0
		fill.BackgroundColor3 = colour
		fill.Size = UDim2.fromScale(math.min(share, 1), 1)
		Core.corner(fill)
	end
end

-- What a quest pays, as icon and words side by side.
function Parts.chips(parent: Instance, rewards: { any }, x: number, y: number, w: number, size: number, centred: boolean?, colour: Color3?)
	local row = Core.frame(parent, "Rewards", 3)
	Parts.spot(row, x, y, w, size + 8)
	local order = Instance.new("UIListLayout")
	order.FillDirection = Enum.FillDirection.Horizontal
	order.HorizontalAlignment = if centred then Enum.HorizontalAlignment.Center else Enum.HorizontalAlignment.Left
	order.Padding = UDim.new(0, size)
	order.SortOrder = Enum.SortOrder.LayoutOrder
	order.Parent = row
	for i, reward in rewards do
		local chip = Core.frame(row, "Reward", 3)
		chip.LayoutOrder = i
		chip.AutomaticSize = Enum.AutomaticSize.X
		chip.Size = UDim2.fromOffset(0, size + 8)
		local icon = Core.icon(chip, reward.icon, size + 3, colour or C.gold, 4)
		icon.AnchorPoint = Vector2.new(0, 0.5)
		icon.Position = UDim2.fromScale(0, 0.5)
		local words = Core.text(chip, "Text", { font = F.semibold, size = size, colour = colour or C.text, alignX = Enum.TextXAlignment.Left, z = 4 })
		words.label.Position = UDim2.fromOffset(size + 7, 0)
		words.label.Size = UDim2.fromOffset(0, size + 8)
		words.label.AutomaticSize = Enum.AutomaticSize.X
		words.set(reward.text)
	end
end

-- The tracking star: lit while tracked.
function Parts.star(parent: Instance, x: number, y: number, size: number, lit: boolean, press: () -> ()): TextButton
	local button = Instance.new("TextButton")
	button.Name = "Star"
	button.Text = ""
	button.BackgroundTransparency = 1
	button.ZIndex = 5
	Parts.spot(button, x, y, size, size)
	button.Parent = parent
	local star = Core.sprite(button, "star", size * 0.55, if lit then C.gold else C.silver, 6)
	star.Position = UDim2.fromScale(0.5, 0.5)
	star.ImageTransparency = if lit then 0 else 0.65
	button.Activated:Connect(press)
	Core.pressable(button, 1.15, 0.92)
	return button
end

return Parts
