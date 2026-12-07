--!strict
--[[
	Trees: a station's skill tree drawn into its area, as on the Trade
	Screens Mock, from Shared/Screens/TradeLayouts.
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
	trade: string,
	tradeName: string,
	level: number,
	rows: { [string]: Nodes.Row },
	selected: string?,
	select: (id: string) -> (),
	compact: boolean,
}

local GAUGE_SHARE = 0.07 -- of the area's width, the level gauge down the left
local SHAFT_TOP = 28 -- px above the first tunnel
local SHAFT_BOTTOM = 30 -- px below the last tunnel
local ROCK_CHIPS = 34
local ROCK_SEED = 7 -- the same rock every time
local GRID = 16 -- px between blueprint grid lines

local function rowOf(ctx: Context, id: string): Nodes.Row
	return ctx.rows[id] or { skill = id, rank = 0, problem = "level too low" }
end

-- Shaft ------------------------------------------------------------------------

function Trees.shaft(area: Frame, size: Vector2, layout: TradeLayouts.Shaft, ctx: Context)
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
		return aw * 0.12 + f * aw * 0.86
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

	-- you are here: between the depths around the player's level
	local hereY = Y(1) - rowH * 0.5
	for depth = #depths, 1, -1 do
		if ctx.level >= depths[depth] then
			local nextLevel = depths[depth + 1]
			local share = if nextLevel then (ctx.level - depths[depth]) / (nextLevel - depths[depth]) else 0.4
			hereY = Y(depth) + share * rowH
			break
		end
	end
	hereY = math.clamp(hereY, 6, ah - 18)
	Draw.line(area, Vector2.new(gaugeW, hereY), Vector2.new(aw, hereY), 2, C.sun, 3, Vector2.new(6, 5))
	local here = Draw.text(area, "Here", `YOU ARE HERE: LV {ctx.level}`, F.number, 11, C.sun, 3)
	here.AutomaticSize = Enum.AutomaticSize.XY
	here.Size = UDim2.new()
	here.Position = UDim2.fromOffset(aw * 0.09, hereY + 4)

	for id, spot in layout.spots do
		local at = Vector2.new(X(spot.x), Y(spot.depth))
		local row = rowOf(ctx, id)
		Nodes.draw(area, {
			row = row,
			at = at,
			square = false,
			selected = ctx.selected == id,
			glyph = Glyphs.lantern,
			onTap = function()
				ctx.select(id)
			end,
		}, 5)
		Nodes.label(area, row, ctx.tradeName, at, if spot.x >= 0.5 then "right" else "left", "dark", size, 9)
	end
end

-- Blueprint ----------------------------------------------------------------------

function Trees.blueprint(area: Frame, size: Vector2, layout: TradeLayouts.Blueprint, ctx: Context)
	local aw, ah = size.X, size.Y
	area.BackgroundColor3 = C.paperShade
	for x = GRID, aw, GRID do
		Draw.box(area, "GridX", x, 0, 1, ah, Draw.GRID, 1)
	end
	for y = GRID, ah, GRID do
		Draw.box(area, "GridY", 0, y, aw, 1, Draw.GRID, 1)
	end
	local function P(id: string): Vector2
		local spot = layout.spots[id]
		return Vector2.new(spot.x * aw, spot.y * ah)
	end
	for _, link in layout.links do
		local a, b = link[1], link[2]
		local lit = rowOf(ctx, a).rank > 0 and rowOf(ctx, b).rank > 0
		if lit then
			Draw.line(area, P(a), P(b), 4, C.brassDeep, 2)
		else
			Draw.line(area, P(a), P(b), 2, C.ink, 2, Vector2.new(7, 5))
		end
	end
	if not ctx.compact then
		local mark = Draw.text(area, "Pattern", `PATTERN No. 4 · {string.upper(ctx.tradeName)}`, F.heading, 12, C.leather, 2)
		mark.AutomaticSize = Enum.AutomaticSize.XY
		mark.Size = UDim2.new()
		mark.AnchorPoint = Vector2.new(1, 1)
		mark.Position = UDim2.fromOffset(aw - 10, ah - 6)
	end
	for id, spot in layout.spots do
		local at = P(id)
		local row = rowOf(ctx, id)
		local square = spot.square == true
		Nodes.draw(area, {
			row = row,
			at = at,
			square = square,
			selected = ctx.selected == id,
			glyph = Glyphs.anvil,
			onTap = function()
				ctx.select(id)
			end,
		}, 5)
		Nodes.label(area, row, ctx.tradeName, at, if square then "below" else "right", "paper", size, 9)
	end
end

return Trees
