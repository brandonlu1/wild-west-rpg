--!strict
--[[
	Glass.Pane: the menu window's glass in its layers, at any size: shadow,
	glow, glass, colour pools, two folds, the edge light, the header band, the
	twinkle and the rim. The shell's window is built on it, and so are the
	popups that are that window, smaller (Controllers/Notices).

	  Pane.build(root, spec)   fills `root` (sized by the caller) with the
	                           layers, at ZIndex 1 and 2; content goes above
]]

local Core = require(script.Parent.Core)

local Pane = {}

local C = Core.C
local art = Core.Art.window

export type Spec = {
	size: Vector2,
	radius: number, -- the big corners; the art's small corners follow
	edge: number, -- the edge light's inset
	folds: Vector2,
	lineY: number?, -- the header band's bottom; without it, no band
	twinkle: { x: number, y: number, size: number }?,
	solid: boolean?, -- over the menu: the item card's fill, so the bag doesn't read through
}

-- The canvas's layer strengths (alpha).
local GLOW_A = 0.16
local SHADOW_A = 0.45
local GLASS_A = 0.52
local SOLID_A = 0.95 -- the inventory card's (Satchel/Card)
local POOL_TL, POOL_BR = 0.24, 0.15
local FOLD_A = 0.3
local EDGE_A = 0.26
local BAND_TOP, BAND_LINE = 0.12, 0.04
local BAND_FADE = 0.04 -- of the pane's height, under the line
local TWINKLE_A = 0.85
local TWINKLE_SHARE = 0.75 -- of its spot's size
local RIM_A = 0.7

local function slice(parent: Instance, kind: string, radius: number, colour: Color3, transparency: number, z: number, inset: number?): ImageLabel
	return Core.slice(parent, art :: any, kind, radius, colour, transparency, z, inset)
end

function Pane.build(root: GuiObject, spec: Spec)
	local w, h = spec.size.X, spec.size.Y
	local r = spec.radius
	assert(r > spec.edge, "Glass.Pane: the edge light sits inside the corners")
	slice(root, "glow", r, C.black, 1 - SHADOW_A, 1).Name = "Shadow"
	slice(root, "glow", r, C.silver, 1 - GLOW_A, 1).Name = "Glow"
	slice(root, "fill", r, C.glass, 1 - (if spec.solid then SOLID_A else GLASS_A), 1).Name = "Glass"

	local pools = slice(root, "fill", r, C.tone, 0, 1)
	pools.Name = "Pools"
	Core.gradient(
		pools,
		nil,
		NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1 - POOL_TL),
			NumberSequenceKeypoint.new(0.36, 1),
			NumberSequenceKeypoint.new(0.64, 1),
			NumberSequenceKeypoint.new(1, 1 - POOL_BR),
		}),
		math.deg(math.atan2(h, w))
	)

	for i = 1, 2 do
		local fold = Core.atlasImage(root, "Fold", Core.Art.folds, 1)
		fold.ImageColor3 = C.toneLight
		fold.ImageTransparency = 1 - FOLD_A
		fold.Size = UDim2.fromOffset(spec.folds.X, spec.folds.Y)
		if i == 2 then
			fold.AnchorPoint = Vector2.new(1, 1)
			fold.Position = UDim2.fromScale(1, 1)
			fold.Rotation = 180
		end
	end

	local inner = r - spec.edge
	slice(root, "rim", inner, C.toneLight, Core.rimTransparency(EDGE_A, inner / art.big, 1), 1, spec.edge).Name = "Edge"

	local lineY = spec.lineY
	if lineY then
		local band = slice(root, "fill", r, C.tone, 0, 1)
		band.Name = "Band"
		local lineAt = math.clamp(lineY / h, 0.01, 0.9)
		Core.gradient(
			band,
			nil,
			NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1 - BAND_TOP),
				NumberSequenceKeypoint.new(lineAt, 1 - BAND_LINE),
				NumberSequenceKeypoint.new(math.min(0.99, lineAt + BAND_FADE), 1),
				NumberSequenceKeypoint.new(1, 1),
			}),
			90
		)
	end

	local twinkle = spec.twinkle
	if twinkle then
		local sprite = Core.sprite(root, "twinkle", twinkle.size * TWINKLE_SHARE, C.white, 1)
		sprite.ImageTransparency = 1 - TWINKLE_A
		sprite.Position = UDim2.fromOffset(twinkle.x, twinkle.y)
	end

	slice(root, "rim", r, C.silver, Core.rimTransparency(RIM_A, r / art.big, 1.5), 2).Name = "Rim"
end

return Pane
