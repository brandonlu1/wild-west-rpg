--!strict
--[[
	Trees: a station's skill tree drawn into its area, as on the Trade
	Screens Mock, from Shared/Screens/TradeLayouts. Each returns where it put
	every skill, so the picked one's focus ring can move without a redraw.
	  Trees.shaft      Mining: the mine itself. Each depth is a tunnel off
	                   the shaft with its level on the gauge down the left;
	                   a dashed line marks the player's level.
	  Trees.blueprint  a bench: a blueprint on squared paper, the recipe line
	                   across the middle, lines between linked skills.
	A private part of StationScreens.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TradeLayouts = require(ReplicatedStorage.Shared.Screens.TradeLayouts)
local Draw = require(script.Parent.Draw)
local Glyphs = require(script.Parent.Glyphs)
local Nodes = require(script.Parent.Nodes)

local C, F = Draw.C, Draw.F

local Trees = {}

export type Context = {
	tradeName: string,
	level: number,
	rows: { [string]: Nodes.Row }, -- every skill of the tree
	select: (id: string) -> (),
	compact: boolean,
}
export type Spot = { at: Vector2, square: boolean }

local NODE_Z = 5
local LABEL_Z = 9
local GAUGE_SHARE = 0.07 -- of the area's width, the level gauge down the left
local SHAFT_LEFT, SHAFT_SPAN = 0.12, 0.86 -- where spot x 0 and 1 fall, as shares of the width
local SHAFT_TOP = 28 -- px above the first tunnel
local SHAFT_BOTTOM = 30 -- px below the last tunnel
local PAST_LAST_DEPTH = 0.4 -- of a depth's height, the "you are here" line below the last depth
local HERE_LABEL_X = 0.09 -- share of the width the "you are here" words start at
local ROCK_CHIPS = 34
local ROCK_SEED = 7 -- the same rock every time
local GRID = 16 -- px between blueprint grid lines
local DASH = Vector2.new(7, 5) -- a dashed line's dash and gap

local function drawSpot(area: Frame, ctx: Context, id: string, spot: Spot, glyph: Glyphs.Painter, side: Nodes.LabelSide, style: Nodes.LabelStyle, size: Vector2)
	local row = ctx.rows[id]
	Nodes.draw(area, {
		row = row,
		at = spot.at,
		square = spot.square,
		glyph = glyph,
		onTap = function()
			ctx.select(id)
		end,
	}, NODE_Z)
	Nodes.label(area, row, ctx.tradeName, spot.at, side, style, size, LABEL_Z)
end

-- Shaft ------------------------------------------------------------------------

function Trees.shaft(area: Frame, size: Vector2, layout: TradeLayouts.Shaft, ctx: Context): { [string]: Spot }
	local aw, ah = size.X, size.Y
	area.BackgroundColor3 = C.inkSoft
	local rng = Random.new(ROCK_SEED)
	for _ = 1, ROCK_CHIPS do
		local chip = Draw.box(area, "Rock", rng:NextNumber(0, aw), rng:NextNumber(0, ah), rng:NextInteger(6, 14), rng:NextInteger(4, 9), Draw.ROCK, 1)
		chip.Rotation = rng:NextNumber(-40, 40)
	end
	local gaugeW = aw * GAUGE_SHARE
	Draw.box(area, "Gauge", 0, 0, gaugeW, ah, C.ink, 2)

	local depths = layout.depths
	local rowH = (ah - SHAFT_TOP - SHAFT_BOTTOM) / math.max(1, #depths - 1)
	local function X(f: number): number
		return aw * (SHAFT_LEFT + f * SHAFT_SPAN)
	end
	local function Y(depth: number): number
		return SHAFT_TOP + (depth - 1) * rowH
	end
	local tunnel = if ctx.compact then 14 else 18
	for depth, level in depths do
		local bar = Draw.box(area, "Tunnel", gaugeW, Y(depth) - tunnel / 2, aw - gaugeW, tunnel, C.leather, 2)
		bar.BackgroundTransparency = 0.15
		local tag = Draw.text(area, "Depth", `Lv{level}`, F.number, 11, if ctx.level >= level then C.sun else Draw.MUTED, 3)
		tag.AnchorPoint = Vector2.new(0.5, 0.5)
		tag.Position = UDim2.fromOffset(gaugeW / 2, Y(depth))
		tag.Size = UDim2.fromOffset(gaugeW, 14)
	end
	local shaftW = if ctx.compact then 10 else 14
	Draw.box(area, "Shaft", X(0.5) - shaftW / 2, 0, shaftW, ah, C.leather, 2)

	-- you are here: between the depths round the player's level
	local hereY = Y(1) - rowH / 2
	for depth = #depths, 1, -1 do
		if ctx.level >= depths[depth] then
			local nextLevel = depths[depth + 1]
			local share = if nextLevel then (ctx.level - depths[depth]) / (nextLevel - depths[depth]) else PAST_LAST_DEPTH
			hereY = Y(depth) + share * rowH
			break
		end
	end
	hereY = math.clamp(hereY, 6, ah - 18)
	Draw.line(area, Vector2.new(gaugeW, hereY), Vector2.new(aw, hereY), 2, C.sun, 3, DASH)
	local here = Draw.text(area, "Here", `YOU ARE HERE: LV {ctx.level}`, F.number, 11, C.sun, 3)
	here.AutomaticSize = Enum.AutomaticSize.XY
	here.Size = UDim2.new()
	here.Position = UDim2.fromOffset(aw * HERE_LABEL_X, hereY + 4)

	local spots = {}
	for id, place in layout.spots do
		local spot = { at = Vector2.new(X(place.x), Y(place.depth)), square = false }
		spots[id] = spot
		drawSpot(area, ctx, id, spot, Glyphs.lantern, if place.x >= 0.5 then "right" else "left", "dark", size)
	end
	return spots
end

-- Blueprint ----------------------------------------------------------------------

function Trees.blueprint(area: Frame, size: Vector2, layout: TradeLayouts.Blueprint, ctx: Context): { [string]: Spot }
	local aw, ah = size.X, size.Y
	area.BackgroundColor3 = C.paperShade
	for x = GRID, aw, GRID do
		Draw.box(area, "GridX", x, 0, 1, ah, Draw.GRID, 1)
	end
	for y = GRID, ah, GRID do
		Draw.box(area, "GridY", 0, y, aw, 1, Draw.GRID, 1)
	end
	local spots = {}
	for id, place in layout.spots do
		spots[id] = { at = Vector2.new(place.x * aw, place.y * ah), square = place.square == true }
	end
	for _, link in layout.links do
		local a, b = link[1], link[2]
		if ctx.rows[a].rank > 0 and ctx.rows[b].rank > 0 then
			Draw.line(area, spots[a].at, spots[b].at, 4, C.brassDeep, 2)
		else
			Draw.line(area, spots[a].at, spots[b].at, 2, C.ink, 2, DASH)
		end
	end
	if not ctx.compact then
		local mark = Draw.text(area, "Pattern", `PATTERN No. 4 · {string.upper(ctx.tradeName)}`, F.heading, 12, C.leather, 2)
		mark.AutomaticSize = Enum.AutomaticSize.XY
		mark.Size = UDim2.new()
		mark.AnchorPoint = Vector2.new(1, 1)
		mark.Position = UDim2.fromOffset(aw - 10, ah - 6)
	end
	for id, spot in spots do
		drawSpot(area, ctx, id, spot, Glyphs.anvil, if spot.square then "below" else "right", "paper", size)
	end
	return spots
end

return Trees
