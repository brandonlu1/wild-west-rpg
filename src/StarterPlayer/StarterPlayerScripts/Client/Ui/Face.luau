--!strict
--[[
	Face: paints one Skin row into a GuiObject.

	Face.paint(host, "slot") adds a Frame named after the part, filling the
	host, at ZIndex `z` (default 0) so the host's own content (ZIndex 1+) sits
	on top. face:set("lit") re-applies the row merged with that state; nil
	goes back to the plain row. Calling set with the state it already has does
	nothing, so it is cheap to call every frame.

	A drawn row builds Shadow, Body (with Lip and Rule inside) and Studs; an
	image row builds Shadow and Body as ImageLabels. Which pieces exist is
	decided once, from the row and all its states together, so a state can
	switch a piece on without rebuilding.
]]

local Skin = require(script.Parent.Skin)
local Tokens = require(script.Parent.Tokens)

local Face = {}
Face.__index = Face

export type Face = typeof(setmetatable(
	{} :: {
		part: string,
		row: Skin.Row,
		root: Frame,
		state: string?,
		pieces: { [string]: any },
	},
	Face
))

local function colour(name: string?, fallback: Color3): Color3
	if name == nil then
		return fallback
	end
	return Tokens.colourOf(name)
end

local function merged(row: Skin.Row, state: string?): Skin.Row
	local out = table.clone(row)
	out.states = nil
	local over = state and row.states and row.states[state]
	if over then
		for k, v in over do
			out[k] = v
		end
	end
	return out
end

-- True if the row or any of its states sets `field`.
local function ever(row: Skin.Row, field: string): boolean
	if row[field] ~= nil then
		return true
	end
	for _, over in row.states or {} do
		if over[field] ~= nil then
			return true
		end
	end
	return false
end

local function cornerOf(r: Skin.Row): UDim
	if r.corner == "round" then
		return UDim.new(0.5, 0)
	end
	return UDim.new(0, r.corner or 0)
end

local function frame(name: string, parent: Instance, z: number): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BorderSizePixel = 0
	f.BackgroundTransparency = 1
	f.Size = UDim2.fromScale(1, 1)
	f.ZIndex = z
	f.Parent = parent
	return f
end

local function image(name: string, parent: Instance, z: number): ImageLabel
	local l = Instance.new("ImageLabel")
	l.Name = name
	l.BorderSizePixel = 0
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.ZIndex = z
	l.Parent = parent
	return l
end

local function build(self: Face)
	local row = self.row
	local root = self.root
	local p = self.pieces
	if row.image then
		if ever(row, "shadow") then
			p.Shadow = image("Shadow", root, 0)
		end
		p.Body = image("Body", root, 1)
		return
	end
	if ever(row, "shadow") then
		p.Shadow = frame("Shadow", root, 0)
		p.ShadowCorner = Instance.new("UICorner")
		p.ShadowCorner.Parent = p.Shadow
	end
	local body = frame("Body", root, 1)
	p.Body = body
	p.Corner = Instance.new("UICorner")
	p.Corner.Parent = body
	if ever(row, "ink") then
		p.Stroke = Instance.new("UIStroke")
		p.Stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		p.Stroke.LineJoinMode = Enum.LineJoinMode.Miter
		p.Stroke.Parent = body
	end
	if ever(row, "lip") then
		p.Lip = frame("Lip", body, 1)
		p.Lip.AnchorPoint = Vector2.new(0, 1)
		p.Lip.Position = UDim2.fromScale(0, 1)
		p.LipCorner = Instance.new("UICorner")
		p.LipCorner.Parent = p.Lip
	end
	if ever(row, "rule") then
		p.Rule = frame("Rule", body, 2)
		p.Rule.AnchorPoint = Vector2.new(0.5, 0.5)
		p.Rule.Position = UDim2.fromScale(0.5, 0.5)
		p.RuleStroke = Instance.new("UIStroke")
		p.RuleStroke.Thickness = 1
		p.RuleStroke.Parent = p.Rule
	end
	if ever(row, "studs") then
		p.Studs = {}
		for i, at in { Vector2.new(0, 0), Vector2.new(1, 0), Vector2.new(0, 1), Vector2.new(1, 1) } do
			local s = frame("Stud" .. i, root, 3)
			s.AnchorPoint = Vector2.new(0.5, 0.5)
			s.Position = UDim2.fromScale(at.X, at.Y)
			s.Size = UDim2.fromOffset(Tokens.size.stud, Tokens.size.stud)
			s.Rotation = 45
			local stroke = Instance.new("UIStroke")
			stroke.Color = Tokens.colour.ink
			stroke.Thickness = 1.5
			stroke.Parent = s
			table.insert(p.Studs, s)
		end
	end
end

local function apply(self: Face, r: Skin.Row)
	local p = self.pieces
	local shadow = r.shadow or 0
	if r.image then
		local body = p.Body :: ImageLabel
		for _, l in { body, p.Shadow } do
			l.Image = r.image
			l.ScaleType = if r.slice then Enum.ScaleType.Slice else Enum.ScaleType.Stretch
			if r.slice then
				l.SliceCenter = r.slice
				l.SliceScale = r.sliceScale or 1
			end
		end
		body.ImageColor3 = colour(r.colour, Color3.new(1, 1, 1))
		body.ImageTransparency = r.alpha or 0
		if p.Shadow then
			p.Shadow.Visible = shadow > 0
			p.Shadow.Position = UDim2.fromOffset(shadow, shadow)
			p.Shadow.ImageColor3 = colour(r.shadowColour, Tokens.colour.ink)
			p.Shadow.ImageTransparency = r.shadowAlpha or 0.5
		end
		return
	end

	local corner = cornerOf(r)
	local body = p.Body :: Frame
	body.BackgroundColor3 = colour(r.fill, Tokens.colour.ink)
	body.BackgroundTransparency = if r.fill then (r.fillAlpha or 0) else 1
	p.Corner.CornerRadius = corner
	if p.Shadow then
		p.Shadow.Visible = shadow > 0
		p.Shadow.Position = UDim2.fromOffset(shadow, shadow)
		p.Shadow.BackgroundColor3 = colour(r.shadowColour, Tokens.colour.ink)
		p.Shadow.BackgroundTransparency = r.shadowAlpha or 0.5
		p.ShadowCorner.CornerRadius = corner
	end
	if p.Stroke then
		p.Stroke.Enabled = r.ink ~= nil
		p.Stroke.Color = colour(r.ink, Tokens.colour.ink)
		p.Stroke.Thickness = r.inkWidth or Tokens.size.ink
		-- Mitred joins keep small corners crisp but square off a round shape.
		p.Stroke.LineJoinMode = if r.corner == "round" then Enum.LineJoinMode.Round else Enum.LineJoinMode.Miter
	end
	if p.Lip then
		local lip = r.lip or 0
		p.Lip.Visible = lip > 0
		p.Lip.Size = UDim2.new(1, 0, 0, lip)
		p.Lip.BackgroundTransparency = 0
		p.Lip.BackgroundColor3 = colour(r.lipColour, Tokens.colour.ink)
		p.LipCorner.CornerRadius = corner
	end
	if p.Rule then
		local inset = r.ruleInset or 4
		p.Rule.Visible = r.rule ~= nil
		p.Rule.Size = UDim2.new(1, -inset * 2, 1, -inset * 2)
		p.RuleStroke.Color = colour(r.rule, Tokens.colour.ink)
	end
	if p.Studs then
		for _, s in p.Studs do
			s.Visible = r.studs ~= nil
			s.BackgroundTransparency = 0
			s.BackgroundColor3 = colour(r.studs, Tokens.colour.brass)
		end
	end
end

function Face.paint(host: GuiObject, part: string, z: number?): Face
	local root = frame(part, host, z or 0)
	local self = setmetatable({
		part = part,
		row = Skin.row(part),
		root = root,
		state = "\0", -- forces the first set
		pieces = {},
	}, Face)
	build(self)
	self:set(nil)
	return self
end

function Face.set(self: Face, state: string?)
	if state == self.state then
		return
	end
	if state ~= nil and (self.row.states == nil or self.row.states[state] == nil) then
		warn(`Ui.Face: {self.part} has no state {state}`)
	end
	self.state = state
	apply(self, merged(self.row, state))
end

return Face
