--!strict
--[[
	Render: draws one surface from its Spec (Shared/Screens) and its data,
	plainly. A private part of ScreenController, not a controller.

	The look is a stand-in on purpose (user, 2026-12-03: "dont try to make it
	look good since we will more than likely change the entire UI and
	layout"). What matters here is that every field shows and every button
	sends the right intent with the right arguments.

	  Render.body(parent, spec, data, ctx) -> handle
	      parent   the Frame to fill (a panel's content, or a hud box)
	      ctx      { press(action, row?), compact: boolean?, keep: {[key]=text}?,
	                 scroll: Vector2? (where the last drawing was scrolled to),
	                 devNote: string? (how it opens; Studio and the owner only) }
	  handle.setMessage(text, bad?)   the line under the buttons
	  handle.inputs()                 { [key] = text typed so far }
	  handle.scrollPosition() -> Vector2?  nil for a compact body
	  handle.destroy()
	  Render.argsFor(action, row, data, inputs) -> payload?, problem?   problem
	      is a sentence for the message line
]]

local Ui = require(script:FindFirstAncestor("Client").Ui)

local Render = {}

local Surfaces = Ui.Surfaces
local Tokens = Ui.Tokens
local C = Tokens.colour

local function show(value: any): string
	local kind = type(value)
	if kind == "number" then
		if value == math.floor(value) then
			return string.format("%d", value)
		end
		return string.format("%.2f", value)
	elseif kind == "boolean" then
		return if value then "yes" else "no"
	elseif kind == "table" then
		local parts = {}
		for _, v in value do
			table.insert(parts, show(v))
		end
		return table.concat(parts, ", ")
	elseif value == nil then
		return "-"
	end
	return tostring(value)
end
Render.show = show

local function label(parent: Instance, text: string, size: number, colour: Color3, order: number, font: Font?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.FontFace = font or Tokens.font.body
	l.TextSize = size
	l.TextColor3 = colour
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextYAlignment = Enum.TextYAlignment.Top
	l.TextWrapped = true
	l.RichText = false
	l.AutomaticSize = Enum.AutomaticSize.Y
	l.Size = UDim2.fromScale(1, 0)
	l.LayoutOrder = order
	l.ZIndex = 3
	l.Text = text
	l.Parent = parent
	return l
end

local function list(parent: Instance, horizontal: boolean, gap: number): UIListLayout
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = if horizontal then Enum.FillDirection.Horizontal else Enum.FillDirection.Vertical
	layout.Padding = UDim.new(0, gap)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.VerticalAlignment = if horizontal then Enum.VerticalAlignment.Center else Enum.VerticalAlignment.Top
	layout.Parent = parent
	return layout
end

local function frame(parent: Instance, name: string, order: number): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	f.LayoutOrder = order
	f.ZIndex = 3
	f.Parent = parent
	return f
end

local function smallButton(parent: Instance, text: string, kind: string, order: number, width: number?)
	local b = Surfaces.button(parent, {
		text = text,
		kind = kind :: any,
		size = Vector2.new(width or math.clamp(#text * 9 + 28, 70, 170), 30),
		layoutOrder = order,
	})
	b.label.TextScaled = true
	b.label.TextWrapped = true
	b.button.ZIndex = 3
	for _, d in b.button:GetDescendants() do
		if d:IsA("GuiObject") then
			d.ZIndex += 3
		end
	end
	return b
end
Render.smallButton = smallButton

-- What one argument of a button gets: the row's field, then a text box with
-- that key (if anything is typed), then the screen's data. Numbers typed in
-- a box are converted.
function Render.argsFor(action: any, row: any, data: any, inputs: { [string]: string }): ({ [string]: any }?, string?)
	local payload = {}
	for name, kind in action.args or {} do
		local value: any
		if row ~= nil and row[name] ~= nil then
			value = row[name]
		elseif inputs[name] ~= nil and inputs[name] ~= "" then
			value = inputs[name]
			if kind == "number" then
				value = tonumber(value)
				if value == nil or value ~= value or math.abs(value) == math.huge then
					return nil, `"{name}" needs a number.`
				end
			elseif kind == "boolean" then
				value = value == "true" or value == "yes"
			end
		else
			value = data[name]
		end
		if type(value) ~= kind then
			return nil, `Fill in "{name}" first.`
		end
		payload[name] = value
	end
	return payload, nil
end

function Render.body(parent: Frame, spec: any, data: any, ctx: any)
	local compact = ctx.compact == true
	local textSize = if compact then 13 else 15
	local inputs: { [string]: TextBox } = {}
	local made: { Instance } = {}

	-- top to bottom: the blocks, then the footer (buttons and a message line)
	local body: GuiObject
	if compact then
		body = frame(parent, "Body", 1)
		body.AutomaticSize = Enum.AutomaticSize.Y
		body.Size = UDim2.fromScale(1, 0)
	else
		local scroll = Instance.new("ScrollingFrame")
		scroll.Name = "Body"
		scroll.BackgroundTransparency = 1
		scroll.BorderSizePixel = 0
		scroll.Size = UDim2.new(1, 0, 1, -40)
		scroll.CanvasSize = UDim2.new()
		scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
		scroll.ScrollBarThickness = 6
		scroll.ScrollBarImageColor3 = C.ink
		scroll.ZIndex = 3
		scroll.Parent = parent
		body = scroll
		local pad = Instance.new("UIPadding")
		pad.PaddingRight = UDim.new(0, 10)
		pad.Parent = scroll
	end
	table.insert(made, body)
	list(body, false, if compact then 2 else 6)

	local order = 0
	local function nextOrder(): number
		order += 1
		return order
	end

	local message: TextLabel? = nil

	local function press(action: any, row: any)
		ctx.press(action, row)
	end

	local function rowButtons(holder: Instance, actions: { any }, row: any)
		for i, action in actions do
			local b = smallButton(holder, action.label, if action.confirm then "danger" else "secondary", i)
			b.button.Activated:Connect(function()
				press(action, row)
			end)
		end
	end

	if ctx.devNote then
		label(body, ctx.devNote, textSize - 3, C.inkSoft, nextOrder(), Tokens.font.flavour)
	end

	for _, block in spec.blocks do
		local kind = block.kind
		local value = if block.key then data[block.key] else nil
		local title = block.label or block.key
		if kind == "text" then
			label(body, if block.label then `{block.label}: {show(value)}` else show(value), textSize, C.ink, nextOrder())
		elseif kind == "stat" then
			label(body, `{title}: {show(value)}`, textSize, C.ink, nextOrder(), Tokens.font.number)
		elseif kind == "note" then
			label(body, block.text, textSize - 2, C.inkSoft, nextOrder(), Tokens.font.flavour)
		elseif kind == "bar" then
			local max = data[block.max] or 0
			label(body, `{title}: {show(value)} / {show(max)}`, textSize, C.ink, nextOrder(), Tokens.font.number)
			local track = frame(body, "Bar", nextOrder())
			track.BackgroundTransparency = 0
			track.BackgroundColor3 = C.ink
			track.Size = UDim2.new(1, 0, 0, if compact then 6 else 10)
			local fill = frame(track, "Fill", 0)
			fill.BackgroundTransparency = 0
			fill.BackgroundColor3 = C.sun
			local f = if type(value) == "number" and type(max) == "number" and max > 0 then math.clamp(value / max, 0, 1) else 0
			fill.Size = UDim2.fromScale(f, 1)
		elseif kind == "input" then
			local box = Instance.new("TextBox")
			box.Name = block.key or "Input"
			box.BackgroundColor3 = C.white
			box.BorderSizePixel = 0
			box.ClearTextOnFocus = false
			box.FontFace = Tokens.font.body
			box.TextSize = textSize
			box.TextColor3 = C.ink
			box.PlaceholderText = block.label or block.key or ""
			box.Text = (ctx.keep and block.key and ctx.keep[block.key]) or ""
			box.TextXAlignment = Enum.TextXAlignment.Left
			box.Size = UDim2.new(1, 0, 0, 30)
			box.LayoutOrder = nextOrder()
			box.ZIndex = 3
			box.Parent = body
			local pad = Instance.new("UIPadding")
			pad.PaddingLeft = UDim.new(0, 8)
			pad.Parent = box
			if block.key then
				inputs[block.key] = box
			end
		elseif kind == "toggle" then
			local on = value == true
			local row = frame(body, "Toggle", nextOrder())
			row.Size = UDim2.new(1, 0, 0, 32)
			list(row, true, 10)
			local b = smallButton(row, if on then "On" else "Off", if on then "primary" else "secondary", 1, 70)
			label(row, title, textSize, C.ink, 2).Size = UDim2.new(1, -80, 0, 0)
			b.button.Activated:Connect(function()
				press({ intent = block.intent, label = title, args = { key = "string", value = "boolean" } }, { key = block.key, value = not on })
			end)
		elseif kind == "list" then
			local rows = if type(value) == "table" then value else {}
			local fields = block.show or {}
			label(body, `{title} ({table.concat(fields, " | ")})`, textSize, C.inkSoft, nextOrder(), Tokens.font.heading)
			if #rows == 0 then
				label(body, "(none)", textSize, C.inkSoft, nextOrder())
			end
			for _, row in rows do
				local line = frame(body, "Row", nextOrder())
				line.BackgroundTransparency = 0.6
				line.BackgroundColor3 = C.paperShade
				line.AutomaticSize = Enum.AutomaticSize.Y
				line.Size = UDim2.fromScale(1, 0)
				local pad = Instance.new("UIPadding")
				pad.PaddingLeft = UDim.new(0, 6)
				pad.PaddingTop = UDim.new(0, 3)
				pad.PaddingBottom = UDim.new(0, 3)
				pad.Parent = line
				local parts = {}
				for _, field in fields do
					table.insert(parts, show(row[field]))
				end
				local actions = block.actions or {}
				local buttonsWidth = if #actions > 0 then math.min(#actions * 100, 300) else 0
				local words = label(line, table.concat(parts, "  |  "), textSize, C.ink, 1)
				words.Size = UDim2.new(1, -buttonsWidth - 6, 0, 0)
				if #actions > 0 then
					local holder = frame(line, "Buttons", 2)
					holder.AnchorPoint = Vector2.new(1, 0)
					holder.Position = UDim2.fromScale(1, 0)
					holder.Size = UDim2.new(0, buttonsWidth, 0, 30)
					local l = list(holder, true, 4)
					l.HorizontalAlignment = Enum.HorizontalAlignment.Right
					rowButtons(holder, actions, row)
				end
			end
		end
	end

	-- footer: the screen's own buttons, then what the last press said
	local footer = frame(parent, "Footer", 2)
	table.insert(made, footer)
	if compact then
		footer.AutomaticSize = Enum.AutomaticSize.Y
		footer.Size = UDim2.fromScale(1, 0)
		list(footer, false, 2)
	else
		footer.AnchorPoint = Vector2.new(0, 1)
		footer.Position = UDim2.new(0, 0, 1, 6)
		footer.Size = UDim2.new(1, 0, 0, 40)
	end
	local actions = spec.actions or {}
	if #actions > 0 then
		local row = frame(footer, "Actions", 1)
		row.Size = UDim2.new(1, 0, 0, 30)
		list(row, true, 6)
		for i, action in actions do
			local kind = if action.confirm then "danger" elseif i == 1 then "primary" else "secondary"
			local b = smallButton(row, action.label, kind, i)
			b.button.Activated:Connect(function()
				press(action, nil)
			end)
		end
	end
	message = label(footer, "", 12, C.emberDeep, 2)
	if not compact and message then
		message.AnchorPoint = Vector2.new(0, 1)
		message.Position = UDim2.new(0, 0, 1, 0)
		message.AutomaticSize = Enum.AutomaticSize.None
		message.Size = UDim2.new(1, 0, 0, 12)
		message.TextYAlignment = Enum.TextYAlignment.Bottom
		local row = footer:FindFirstChild("Actions") :: Frame?
		if row then
			row.Position = UDim2.fromOffset(0, -6)
		end
	end
	if compact and message then
		message.Visible = false
	end

	if ctx.scroll and body:IsA("ScrollingFrame") then
		body.CanvasPosition = ctx.scroll -- set last: the canvas grows with the rows
	end

	local handle = {}
	function handle.scrollPosition(): Vector2?
		return if body:IsA("ScrollingFrame") then body.CanvasPosition else nil
	end
	function handle.setMessage(text: string, bad: boolean?)
		if message and not compact then
			message.Text = text
			message.TextColor3 = if bad then C.emberDeep else C.inkSoft
			message.Visible = text ~= ""
		end
	end
	function handle.inputs(): { [string]: string }
		local out = {}
		for key, box in inputs do
			out[key] = box.Text
		end
		return out
	end
	function handle.destroy()
		for _, inst in made do
			inst:Destroy()
		end
	end
	return handle
end

return Render
