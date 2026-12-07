--!strict
--[[
	Glyphs: the station screens' little drawn icons (no uploaded art), each
	laid out on a 24-unit square scaled to `size` pixels, as on the Trade
	Screens Mock: pick (Mining), anvil (the benches), lock, lantern. The
	HUD's level badge draws the trade's glyph too (Glyphs.forTrade).
]]

local Draw = require(script.Parent.Draw)

local Glyphs = {}

type Painter = (parent: GuiObject, size: number, colour: Color3, z: number) -> Frame

local function holder(parent: GuiObject, size: number, z: number): Frame
	local f = Draw.box(parent, "Glyph", 0, 0, size, size, nil, z)
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromScale(0.5, 0.5)
	return f
end

-- a rectangle from (x1, y1) to (x2, y2) in glyph units
local function rect(f: Frame, size: number, x1: number, y1: number, x2: number, y2: number, colour: Color3, z: number): Frame
	local u = size / 24
	return Draw.box(f, "Bit", x1 * u, y1 * u, (x2 - x1) * u, (y2 - y1) * u, colour, z)
end

local function stroke(f: Frame, size: number, a: Vector2, b: Vector2, width: number, colour: Color3, z: number)
	local u = size / 24
	Draw.line(f, a * u, b * u, width * u, colour, z)
end

function Glyphs.pick(parent: GuiObject, size: number, colour: Color3, z: number): Frame
	local f = holder(parent, size, z)
	stroke(f, size, Vector2.new(3, 8), Vector2.new(12, 4.2), 2.6, colour, z)
	stroke(f, size, Vector2.new(12, 4.2), Vector2.new(21, 8), 2.6, colour, z)
	stroke(f, size, Vector2.new(12, 5), Vector2.new(12, 21), 3, colour, z)
	return f
end

function Glyphs.anvil(parent: GuiObject, size: number, colour: Color3, z: number): Frame
	local f = holder(parent, size, z)
	rect(f, size, 3, 6.5, 16, 11.5, colour, z) -- the face
	stroke(f, size, Vector2.new(15, 8.2), Vector2.new(21.5, 9.6), 3, colour, z) -- the horn
	rect(f, size, 9, 11.5, 14, 15.5, colour, z) -- the waist
	rect(f, size, 6, 15.5, 17, 19.5, colour, z) -- the foot
	return f
end

function Glyphs.lock(parent: GuiObject, size: number, colour: Color3, z: number): Frame
	local f = holder(parent, size, z)
	local u = size / 24
	local body = rect(f, size, 6, 11, 18, 20, colour, z)
	Draw.corner(body, math.max(1, math.floor(1.5 * u)))
	local shackle = Draw.box(f, "Shackle", 8.5 * u, 4.5 * u, 7 * u, 9 * u, nil, z)
	Draw.corner(shackle, math.floor(3.5 * u))
	Draw.stroke(shackle, colour, math.max(1, 2.2 * u))
	return f
end

-- A miner's lantern: ring, cap, glowing glass, base; `colour` is its iron.
function Glyphs.lantern(parent: GuiObject, size: number, colour: Color3, z: number): Frame
	local f = holder(parent, size, z)
	local u = size / 24
	local ring = Draw.box(f, "Ring", 10 * u, 1.5 * u, 4 * u, 4 * u, nil, z)
	Draw.corner(ring)
	Draw.stroke(ring, colour, math.max(1, 1.6 * u))
	rect(f, size, 8.5, 5.5, 15.5, 8, colour, z) -- the cap
	local glass = rect(f, size, 8, 8, 16, 17.5, colour, z)
	Draw.corner(glass, math.max(1, math.floor(1.5 * u)))
	local glow = rect(f, size, 9.6, 9.5, 14.4, 16, Draw.LAMP, z + 1)
	Draw.corner(glow, math.max(1, math.floor(2 * u)))
	rect(f, size, 11.2, 11.5, 12.8, 15, Draw.C.sun, z + 2) -- the flame
	rect(f, size, 7, 17.5, 17, 20, colour, z) -- the base
	return f
end

-- Mining's pick; every bench trade's anvil.
function Glyphs.forTrade(trade: string): Painter
	return if trade == "mining" then Glyphs.pick else Glyphs.anvil
end

return Glyphs
