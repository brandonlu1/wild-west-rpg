--!strict
--[[
	Glass.Tile: the glass square a bag item or a worn slot shows in, and the
	faint empty cell; popups show items in it too (Controllers/Notices). Built
	once and repainted, so a long bag doesn't churn Instances.

	  Tile.new(parent, size, radius) -> tile    placed by its centre; `size`
	                          is its side (a caller may widen root after)
	  tile.set(view)          paints it
	  tile.pressed(fn)        a click or tap
	  tile.root               the TextButton
	  Tile.RARITY_PIPS        how many diamonds each rarity shows
]]

local Core = require(script.Parent.Core)

local Tile = {}

local C = Core.C
local F = Core.F
local plateArt = Core.Art.plate

Tile.RARITY_PIPS = table.freeze({ Common = 1, Rare = 2, Epic = 3, Legendary = 4 }) :: { [string]: number }

export type View = {
	kind: "item" | "vacant" | "hollow", -- hollow: an empty bag cell
	icon: string?,
	art: string?, -- an image (an item's render, a headshot) shown instead of the icon
	inset: number?, -- px round that image (default: a share of the side)
	artRadius: number?, -- the image's own corners, for one that fills the tile (a headshot)
	tint: Color3?,
	rarity: Color3?,
	pips: number?,
	count: string?,
	note: string?, -- bottom left: a level it needs, or a hand's key
	noteBad: boolean?,
	locked: boolean?,
	look: boolean?, -- a cosmetic is worn over the gear here
	selected: boolean?,
	dim: boolean?,
	dull: boolean?, -- the picture greyed and faint (an item that didn't fit in the bag)
	solid: boolean?, -- dark glass behind it, for a tile on a see-through plate
	still: boolean?, -- a picture only: no hover, no click (popups)
}

export type Tile = {
	root: TextButton,
	set: (view: View) -> (),
	pressed: (fn: () -> ()) -> (),
}

local MOST_PIPS = 4
local ICON_SHARE = 0.54 -- of the tile's side
local ART_INSET = 0.08 -- of the tile's side, round an image
local ART_INSET_MIN = 3
local SOLID_A = 0.72
local DULL_A = 0.5
local DULL_TINT = Color3.fromRGB(150, 152, 156)
local SMALL_BELOW = 72 -- tiles this small (phones) use smaller marks

local RIM = { item = 0.5, vacant = 0.34, hollow = 0.12 }
local FILL = { item = 0.07, vacant = 0.04, hollow = 0.03 }

function Tile.new(parent: Instance, size: number, radius: number): Tile
	local small = size < SMALL_BELOW
	local mark = if small then 4 else 8
	local textSize = if small then 11 else 13

	local root = Instance.new("TextButton")
	root.Name = "Tile"
	root.Text = ""
	root.AutoButtonColor = false
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.Size = UDim2.fromOffset(size, size)
	root.AnchorPoint = Vector2.new(0.5, 0.5) -- so hover and press scale about the middle
	root.Parent = parent

	local glow = Core.slice(root, plateArt, "glow", radius, C.gold, 1, 1)
	local solid = Core.slice(root, plateArt, "fill", radius, C.glass, 1, 1)
	solid.Name = "Solid"
	local fill = Core.slice(root, plateArt, "fill", radius, C.silver, 1 - FILL.hollow, 1)
	local pool = Core.slice(root, plateArt, "fill", radius, C.silver, 1, 1)
	pool.Name = "Pool"
	Core.gradient(
		pool,
		nil,
		NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.4, 1),
			NumberSequenceKeypoint.new(1, 0),
		}),
		90
	)
	local rim = Core.slice(root, plateArt, "rim", radius, C.silver, 0, 2)

	local icon = Core.icon(root, "hat", math.floor(size * ICON_SHARE), C.silverHi, 3)
	local defaultInset = math.max(ART_INSET_MIN, math.round(size * ART_INSET))
	local art = Core.image(root, "Art", 3)
	art.ScaleType = Enum.ScaleType.Fit
	local artCorner = Core.corner(art, UDim.new(0, 0))

	local pips: { Frame } = {}
	for i = 1, MOST_PIPS do
		local pip = Core.frame(root, "Pip" .. i, 3)
		pip.AnchorPoint = Vector2.new(0.5, 0.5)
		pip.Size = UDim2.fromOffset(mark * 0.7, mark * 0.7)
		pip.Position = UDim2.new(1, -mark - (i - 1) * mark, 0, mark)
		pip.Rotation = 45
		pip.BackgroundTransparency = 0
		table.insert(pips, pip)
	end

	local function corner(name: string, alignX: Enum.TextXAlignment, x: number, anchorX: number)
		local t = Core.text(root, name, { font = F.bold, size = textSize, colour = C.white, alignX = alignX, shadow = 0.3, z = 4 })
		t.label.AnchorPoint = Vector2.new(anchorX, 1)
		t.label.Position = UDim2.new(anchorX, x, 1, -2)
		t.label.Size = UDim2.new(0.7, 0, 0, textSize + 4)
		return t
	end
	local count = corner("Count", Enum.TextXAlignment.Right, if small then -5 else -8, 1)
	local note = corner("Note", Enum.TextXAlignment.Left, if small then 5 else 8, 0)

	local lockSize = if small then 11 else 15
	local lock = Core.icon(root, "lock", lockSize, C.gold, 4)
	lock.Position = UDim2.fromOffset(lockSize, lockSize)
	local look = Core.sprite(root, "twinkle", if small then 10 else 14, C.goldHi, 4)
	look.Position = UDim2.new(0, lockSize, 1, -lockSize)

	local kind: string = "hollow"
	local rimColour, rimAlpha = C.silver, RIM.hollow
	local selected = false

	local function paintRim(hover: boolean)
		local bright = selected or (hover and kind ~= "hollow")
		rim.ImageColor3 = if selected then C.goldRim else rimColour
		rim.ImageTransparency = Core.rimTransparency(if bright then 0.95 else rimAlpha, radius / plateArt.big, if selected then 2 else 1.5)
	end

	Core.pressable(root, 1.04, 0.98, function(over)
		paintRim(over)
	end)

	local function set(view: View)
		kind = view.kind
		selected = view.selected == true
		local rarity = view.rarity
		rimColour = rarity or C.silver
		rimAlpha = RIM[view.kind]
		fill.ImageTransparency = 1 - FILL[view.kind]
		pool.ImageColor3 = rarity or C.silver
		pool.ImageTransparency = if rarity then 0.74 else 1
		glow.ImageTransparency = if selected then 0.5 else 1
		solid.ImageTransparency = if view.solid then 1 - SOLID_A else 1
		local answers = view.kind ~= "hollow" and not view.still
		root.Interactable = answers -- no click, hover or gamepad stop
		root.Selectable = answers

		art.Visible = view.art ~= nil
		if view.art then
			local inset = view.inset or defaultInset
			art.Position = UDim2.fromOffset(inset, inset)
			art.Size = UDim2.new(1, -2 * inset, 1, -2 * inset)
			art.Image = view.art
			artCorner.CornerRadius = UDim.new(0, view.artRadius or 0)
			art.ImageColor3 = if view.dull then DULL_TINT else C.white
			art.ImageTransparency = if view.dull then 1 - DULL_A else 0
		end
		icon.Visible = view.icon ~= nil and view.art == nil
		if view.icon and view.art == nil then
			Core.setIcon(icon, view.icon)
			icon.ImageColor3 = if view.dull then DULL_TINT else view.tint or (if view.kind == "vacant" then C.toneLight else C.silverHi)
			icon.ImageTransparency = if view.dim then 0.6 elseif view.dull then 1 - DULL_A elseif view.kind == "vacant" then 0.45 else 0
		end
		for i, pip in pips do
			pip.Visible = i <= (view.pips or 0)
			pip.BackgroundColor3 = rarity or C.silver
		end
		count.set(view.count or "")
		note.set(view.note or "")
		note.label.TextColor3 = if view.noteBad then C.warn else C.toneLight
		lock.Visible = view.locked == true
		look.Visible = view.look == true
		if not root.Interactable then
			(root:FindFirstChildOfClass("UIScale") :: UIScale).Scale = 1
		end
		paintRim(false)
	end

	set({ kind = "hollow" })
	return {
		root = root,
		set = set,
		pressed = function(fn: () -> ())
			root.Activated:Connect(fn)
		end,
	}
end

return Tile
