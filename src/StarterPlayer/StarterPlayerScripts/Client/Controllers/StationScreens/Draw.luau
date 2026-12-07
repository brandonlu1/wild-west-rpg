--!strict
--[[
	Draw: the small drawing bits the station screens share (boxes, strokes,
	text, lines, brass studs), in pixels from the Ui Tokens. A private part
	of StationScreens; the HUD's trade badge uses it through Glyphs.
]]

local Ui = require(script:FindFirstAncestor("Client").Ui)

local Draw = {}

Draw.C = Ui.Tokens.colour
Draw.F = Ui.Tokens.font
Draw.MUTED = Color3.fromHex("CDBFA8") -- text on dark that isn't lit yet
Draw.ROCK = Color3.fromHex("4A3B30")
Draw.LOCKED = Color3.fromHex("5A4A3D")
Draw.LOCKED_TEXT = Color3.fromHex("E9DCC2")
Draw.GRID = Color3.fromHex("B9A77F")
Draw.LAMP = Color3.fromHex("FFF3C4")

function Draw.box(parent: Instance, name: string, x: number, y: number, w: number, h: number, colour: Color3?, z: number?): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BorderSizePixel = 0
	f.Position = UDim2.fromOffset(x, y)
	f.Size = UDim2.fromOffset(w, h)
	f.BackgroundColor3 = colour or Draw.C.ink
	f.BackgroundTransparency = if colour then 0 else 1
	f.ZIndex = z or 1
	f.Parent = parent
	return f
end

function Draw.stroke(gui: GuiObject, colour: Color3, thickness: number): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = colour
	s.Thickness = thickness
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = gui
	return s
end

function Draw.corner(gui: GuiObject, px: number?)
	local c = Instance.new("UICorner")
	c.CornerRadius = if px then UDim.new(0, px) else UDim.new(0.5, 0)
	c.Parent = gui
end

function Draw.text(parent: Instance, name: string, text: string, font: Font, size: number, colour: Color3, z: number?): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.BorderSizePixel = 0
	l.FontFace = font
	l.TextSize = size
	l.TextColor3 = colour
	l.Text = text
	l.RichText = true
	l.ZIndex = z or 1
	l.Parent = parent
	return l
end

-- A text label that sizes itself to its text, padded.
function Draw.tag(parent: Instance, name: string, text: string, font: Font, size: number, colour: Color3, z: number?): TextLabel
	local l = Draw.text(parent, name, text, font, size, colour, z)
	l.AutomaticSize = Enum.AutomaticSize.XY
	l.Size = UDim2.new()
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 5)
	pad.PaddingRight = UDim.new(0, 5)
	pad.PaddingTop = UDim.new(0, 2)
	pad.PaddingBottom = UDim.new(0, 2)
	pad.Parent = l
	return l
end

-- A straight line from a to b; dashed lines are dash, gap, dash...
function Draw.line(parent: Instance, a: Vector2, b: Vector2, thickness: number, colour: Color3, z: number?, dash: Vector2?)
	local span = b - a
	local length = span.Magnitude
	if length < 0.5 then
		return
	end
	local angle = math.deg(math.atan2(span.Y, span.X))
	local function piece(from: number, to: number)
		local mid = a + span.Unit * ((from + to) / 2)
		local f = Draw.box(parent, "Line", 0, 0, to - from, thickness, colour, z)
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.Position = UDim2.fromOffset(mid.X, mid.Y)
		f.Rotation = angle
	end
	if dash == nil then
		piece(0, length)
		return
	end
	local at = 0
	while at < length do
		piece(at, math.min(at + dash.X, length))
		at += dash.X + dash.Y
	end
end

-- The brass diamonds on a panel's four corners.
function Draw.studs(parent: GuiObject, z: number)
	local size = Ui.Tokens.size.stud
	for _, corner in { Vector2.new(0, 0), Vector2.new(1, 0), Vector2.new(0, 1), Vector2.new(1, 1) } do
		local stud = Draw.box(parent, "Stud", 0, 0, size, size, Draw.C.brass, z)
		stud.AnchorPoint = Vector2.new(0.5, 0.5)
		stud.Position = UDim2.fromScale(corner.X, corner.Y)
		stud.Rotation = 45
		Draw.stroke(stud, Draw.C.ink, 1)
	end
end

-- A flat drop shadow behind a box (the house style: ink, offset, no blur).
function Draw.shadow(box: GuiObject, offset: number, transparency: number)
	local s = Draw.box(box.Parent :: Instance, box.Name .. "Shadow", 0, 0, 0, 0, Draw.C.ink, box.ZIndex - 1)
	s.AnchorPoint = box.AnchorPoint
	s.Position = box.Position + UDim2.fromOffset(offset, offset)
	s.Size = box.Size
	s.BackgroundTransparency = transparency
end

return Draw
