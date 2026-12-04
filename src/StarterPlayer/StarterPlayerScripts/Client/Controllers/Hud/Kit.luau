--!strict
--[[
	Kit: the small drawing bits the HUD's parts share (frames, labels, lists,
	plates painted from a Skin row). A private part of Hud.
]]

local Ui = require(script:FindFirstAncestor("Client").Ui)

local Kit = {}

Kit.C = Ui.Tokens.colour
Kit.F = Ui.Tokens.font

function Kit.frame(parent: Instance, name: string, order: number?): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	f.AutomaticSize = Enum.AutomaticSize.XY
	f.Size = UDim2.new()
	f.LayoutOrder = order or 0
	f.Parent = parent
	return f
end

function Kit.label(parent: Instance, name: string, font: Font, size: number, colour: Color3, order: number?): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.FontFace = font
	l.TextSize = size
	l.TextColor3 = colour
	l.AutomaticSize = Enum.AutomaticSize.XY
	l.Size = UDim2.new()
	l.ZIndex = 2
	l.LayoutOrder = order or 0
	l.Text = ""
	l.Parent = parent
	return l
end

-- An ink outline round text that sits over the open world.
function Kit.outline(l: TextLabel, thickness: number?)
	local s = Instance.new("UIStroke")
	s.Color = Kit.C.ink
	s.Thickness = thickness or 1.5
	s.LineJoinMode = Enum.LineJoinMode.Miter
	s.Parent = l
end

function Kit.list(
	parent: Instance,
	horizontal: boolean,
	gap: number,
	align: Enum.HorizontalAlignment?,
	valign: Enum.VerticalAlignment?
): UIListLayout
	local l = Instance.new("UIListLayout")
	l.FillDirection = if horizontal then Enum.FillDirection.Horizontal else Enum.FillDirection.Vertical
	l.SortOrder = Enum.SortOrder.LayoutOrder
	l.Padding = UDim.new(0, gap)
	l.HorizontalAlignment = align or Enum.HorizontalAlignment.Left
	l.VerticalAlignment = valign or Enum.VerticalAlignment.Top
	l.Parent = parent
	return l
end

function Kit.pad(parent: Instance, x: number, y: number)
	local p = Instance.new("UIPadding")
	p.PaddingLeft = UDim.new(0, x)
	p.PaddingRight = UDim.new(0, x)
	p.PaddingTop = UDim.new(0, y)
	p.PaddingBottom = UDim.new(0, y)
	p.Parent = parent
end

-- A plate painted from a Skin row (Ui.Face) that grows to fit its content.
-- Returns the plate, its Body (put padding, a list and the content there:
-- on the plate itself they would move the paint too) and its Face
-- (face:set(state) for the row's states). `button` makes the plate a
-- TextButton, for plates that open something; `width` fixes its width and
-- lets it grow down only.
function Kit.plate(
	parent: Instance,
	name: string,
	row: string,
	order: number?,
	button: boolean?,
	width: number?
): (GuiObject, Frame, any)
	local host: GuiObject
	if button then
		local b = Instance.new("TextButton")
		b.Text = ""
		b.AutoButtonColor = false
		host = b
	else
		host = Instance.new("Frame")
	end
	host.Name = name
	host.BackgroundTransparency = 1
	host.BorderSizePixel = 0
	host.LayoutOrder = order or 0
	local face = Ui.Face.paint(host, row, 0)

	local body = Instance.new("Frame")
	body.Name = "Body"
	body.BackgroundTransparency = 1
	body.BorderSizePixel = 0
	body.ZIndex = 1
	body.Parent = host

	if width then
		host.AutomaticSize = Enum.AutomaticSize.Y
		host.Size = UDim2.fromOffset(width, 0)
		body.AutomaticSize = Enum.AutomaticSize.Y
		body.Size = UDim2.new(1, 0, 0, 0)
	else
		host.AutomaticSize = Enum.AutomaticSize.XY
		host.Size = UDim2.new()
		body.AutomaticSize = Enum.AutomaticSize.XY
		body.Size = UDim2.new()
	end
	host.Parent = parent
	return host, body, face
end

-- 12500 -> "12,500".
function Kit.commas(n: number): string
	if n < 0 then
		return "-" .. Kit.commas(-n)
	end
	local digits = tostring(math.floor(n))
	local out = ""
	for i = #digits, 1, -3 do
		local chunk = string.sub(digits, math.max(1, i - 2), i)
		out = if out == "" then chunk else chunk .. "," .. out
	end
	return out
end

-- Server text made safe to put inside RichText.
function Kit.escape(text: string): string
	return (
		string.gsub(text, "[&<>\"']", {
			["&"] = "&amp;",
			["<"] = "&lt;",
			[">"] = "&gt;",
			['"'] = "&quot;",
			["'"] = "&apos;",
		})
	)
end

-- A number from server data, or nil when it isn't one.
function Kit.num(value: any): number?
	return if type(value) == "number" and value == value then value else nil
end

return Kit
