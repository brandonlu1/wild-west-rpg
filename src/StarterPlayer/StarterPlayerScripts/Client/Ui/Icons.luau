--!strict
--[[
	Icons: puts an icon into a holder frame, from its Skin.icons row.

	  { image = "rbxassetid://..." }   the picture (fit inside the holder)
	  { draw = "pistols" }             a shape drawn here from flat blocks
	  no row                           the name's initials in the impact font

	Drawn shapes are lists of blocks on a 100 x 100 grid, centred, each with a
	fill colour and an ink outline, so they scale with the holder and match
	the rest of the UI. They are stand-ins: an image row replaces one.

	Icons.paint returns the frame it made; painting again into the same holder
	replaces the old icon.
]]

local Skin = require(script.Parent.Skin)
local Tokens = require(script.Parent.Tokens)

local Icons = {}

-- { x, y, w, h, rotation, colour, group? } with x, y the block's centre.
-- Each group gets its own outline: blocks in one group merge into one shape,
-- a later group sits on top of an earlier one with its outline intact.
type Block = { number | string }

local SHAPES: { [string]: { Block } } = {}

local function revolver(out: { Block }, dx: number, dy: number, body: string, metal: string, group: number)
	for _, b in {
		{ 70 + dx, 37 + dy, 50, 11, 0, metal }, -- barrel
		{ 40 + dx, 40 + dy, 24, 20, 0, body }, -- frame
		{ 46 + dx, 40 + dy, 16, 18, 0, metal }, -- cylinder
		{ 30 + dx, 62 + dy, 15, 32, 22, body }, -- grip, raked back
		{ 30 + dx, 29 + dy, 9, 8, -30, metal }, -- hammer
		{ 46 + dx, 55 + dy, 10, 9, 0, metal }, -- trigger guard
	} do
		table.insert(b, group)
		table.insert(out, b)
	end
end

-- Two revolvers, one behind the other (the dual pistols).
SHAPES.pistols = {}
revolver(SHAPES.pistols, -8, -12, "leather", "brass", 1)
revolver(SHAPES.pistols, 4, 10, "wood", "paper", 2)

-- The long guns (2026-12-02), drawn level, muzzle to the right, on a slight
-- tilt: the lever-action rifle (long barrel over its magazine tube, brass
-- receiver, the lever loop) and the side-by-side double (two short fat
-- barrels, the forend).
SHAPES.rifle = {
	{ 16, 58, 26, 14, -12, "wood", 1 }, -- stock
	{ 36, 52, 18, 13, -6, "brass", 1 }, -- receiver
	{ 66, 47, 52, 6, -6, "paperShade", 1 }, -- barrel
	{ 62, 53, 40, 5, -6, "paperShade", 1 }, -- magazine tube
	{ 54, 52, 18, 8, -6, "leather", 2 }, -- forend
	{ 36, 63, 12, 9, 0, "paperShade", 3 }, -- lever loop
}
SHAPES.shotgun = {
	{ 18, 60, 28, 16, -12, "wood", 1 }, -- stock
	{ 38, 53, 16, 15, -6, "paperShade", 1 }, -- action
	{ 63, 46, 40, 8, -6, "inkSoft", 1 }, -- top barrel
	{ 63, 54, 40, 8, -6, "inkSoft", 1 }, -- bottom barrel
	{ 54, 58, 18, 7, -6, "leather", 2 }, -- forend
}

SHAPES.dash = {
	{ 22, 32, 30, 7, 0, "paper" }, -- speed lines
	{ 18, 50, 38, 7, 0, "paper" },
	{ 22, 68, 30, 7, 0, "paper" },
	{ 52, 40, 30, 11, 45, "sun" }, -- first chevron
	{ 52, 60, 30, 11, -45, "sun" },
	{ 74, 40, 30, 11, 45, "brass" }, -- second chevron
	{ 74, 60, 30, 11, -45, "brass" },
}

SHAPES.dustDevil = {
	{ 52, 18, 76, 11, -4, "paper" }, -- the funnel, wide at the top, swaying
	{ 56, 32, 60, 11, -4, "paperShade" },
	{ 48, 46, 46, 11, -4, "paper" },
	{ 54, 60, 32, 11, -4, "paperShade" },
	{ 47, 74, 20, 11, -4, "paper" },
	{ 52, 86, 10, 9, 0, "sun" },
	{ 18, 72, 8, 8, 45, "sun" }, -- grit
	{ 84, 58, 7, 7, 45, "brass" },
}

SHAPES.star = { -- an 8-point sheriff's star: two squares turned 45 apart
	{ 50, 50, 62, 62, 0, "brass" },
	{ 50, 50, 62, 62, 45, "brass" },
	{ 50, 50, 26, 26, 45, "sun" },
}

SHAPES.close = {
	{ 50, 50, 70, 14, 45, "textOnInk" },
	{ 50, 50, 70, 14, -45, "textOnInk" },
}

local function block(parent: Instance, b: Block, z: number, ink: boolean)
	local f = Instance.new("Frame")
	f.BorderSizePixel = 0
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromScale((b[1] :: number) / 100, (b[2] :: number) / 100)
	f.Size = UDim2.fromScale((b[3] :: number) / 100, (b[4] :: number) / 100)
	f.Rotation = b[5] :: number
	f.BackgroundColor3 = Tokens.colourOf(b[6] :: string)
	f.ZIndex = z
	if ink then
		local stroke = Instance.new("UIStroke")
		stroke.Color = Tokens.colour.ink
		stroke.Thickness = 2
		stroke.LineJoinMode = Enum.LineJoinMode.Miter
		stroke.Parent = f
	end
	f.Parent = parent
end

local function initials(name: string): string
	local out = ""
	for word in string.gmatch(name, "%a+") do
		out ..= string.upper(string.sub(word, 1, 1))
		if #out == 2 then
			break
		end
	end
	return if out == "" then "?" else out
end

function Icons.paint(holder: GuiObject, name: string): Frame
	local old = holder:FindFirstChild("Icon")
	if old then
		old:Destroy()
	end
	local root = Instance.new("Frame")
	root.Name = "Icon"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.ZIndex = holder.ZIndex
	local ratio = Instance.new("UIAspectRatioConstraint")
	ratio.Parent = root
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Position = UDim2.fromScale(0.5, 0.5)

	local row = Skin.icons[name]
	if row and row.image then
		local l = Instance.new("ImageLabel")
		l.BackgroundTransparency = 1
		l.Size = UDim2.fromScale(1, 1)
		l.Image = row.image
		l.ScaleType = Enum.ScaleType.Fit
		l.ImageColor3 = if row.colour then Tokens.colourOf(row.colour) else Color3.new(1, 1, 1)
		l.Parent = root
	elseif row and row.draw and SHAPES[row.draw] then
		-- Per group: outlines first, then the same blocks' fills over them,
		-- so overlapping blocks read as one shape with one outline.
		for _, b in SHAPES[row.draw] do
			local group = (b[7] or 1) :: number
			block(root, b, group * 2 - 1, true)
			block(root, b, group * 2, false)
		end
	else
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Size = UDim2.fromScale(1, 1)
		l.Text = initials(name)
		l.FontFace = Tokens.font.impact
		l.TextScaled = true
		l.TextColor3 = Tokens.colour.paper
		local stroke = Instance.new("UIStroke")
		stroke.Color = Tokens.colour.ink
		stroke.Thickness = 2
		stroke.Parent = l
		l.Parent = root
	end
	root.Parent = holder
	return root
end

return Icons
