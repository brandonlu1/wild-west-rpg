--!strict
--[[
	Glyphs: the station screens' little drawn icons (no uploaded art), each
	laid out on a UNITS-square grid scaled to `size` pixels, as on the Trade
	Screens Mock: pick (Mining), anvil (the benches), lock, lantern; and the
	trade badge (the glyph on ink in a sun ring), which the HUD's level badge
	swaps to as well.
	TODO: move these into Ui.Icons (Skin.icons) once the UI kit can change again.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ProfessionsTable = require(ReplicatedStorage.Shared.Tables.Professions)
local Draw = require(script.Parent.Draw)

local Glyphs = {}

local UNITS = 24 -- the grid each glyph is drawn on

export type Painter = (parent: GuiObject, size: number, colour: Color3, z: number) -> Frame

local function holder(parent: GuiObject, size: number, z: number): Frame
	local f = Draw.box(parent, "Glyph", 0, 0, size, size, nil, z)
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromScale(0.5, 0.5)
	return f
end

-- a rectangle from (x1, y1) to (x2, y2) in grid units
local function rect(f: Frame, size: number, x1: number, y1: number, x2: number, y2: number, colour: Color3, z: number): Frame
	local u = size / UNITS
	return Draw.box(f, "Bit", x1 * u, y1 * u, (x2 - x1) * u, (y2 - y1) * u, colour, z)
end

local function stroke(f: Frame, size: number, a: Vector2, b: Vector2, width: number, colour: Color3, z: number)
	local u = size / UNITS
	Draw.line(f, a * u, b * u, width * u, colour, z)
end

-- a ring drawn as a stroked box, from (x, y), d units across
local function ring(f: Frame, size: number, x: number, y: number, d: number, width: number, colour: Color3, z: number)
	local u = size / UNITS
	local r = Draw.box(f, "Ring", x * u, y * u, d * u, d * u, nil, z)
	Draw.corner(r)
	Draw.stroke(r, colour, math.max(1, width * u))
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
	local u = size / UNITS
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
	local u = size / UNITS
	ring(f, size, 10, 1.5, 4, 1.6, colour, z)
	rect(f, size, 8.5, 5.5, 15.5, 8, colour, z) -- the cap
	local glass = rect(f, size, 8, 8, 16, 17.5, colour, z)
	Draw.corner(glass, math.max(1, math.floor(1.5 * u)))
	local glow = rect(f, size, 9.6, 9.5, 14.4, 16, Draw.LAMP, z + 1)
	Draw.corner(glow, math.max(1, math.floor(2 * u)))
	rect(f, size, 11.2, 11.5, 12.8, 15, Draw.C.sun, z + 2) -- the flame
	rect(f, size, 7, 17.5, 17, 20, colour, z) -- the base
	return f
end

-- A bench trade's anvil; Mining's pick.
function Glyphs.forTrade(trade: string): Painter
	local info = ProfessionsTable.INFO[trade :: ProfessionsTable.Id]
	return if info and info.bench then Glyphs.anvil else Glyphs.pick
end

-- The trade's glyph on an ink disc in a sun ring, `size` across.
function Glyphs.badge(parent: GuiObject, trade: string, size: number, ringWidth: number, z: number): Frame
	local disc = Draw.box(parent, "TradeBadge", 0, 0, size, size, Draw.C.ink, z)
	Draw.corner(disc)
	Draw.stroke(disc, Draw.C.sun, ringWidth)
	Glyphs.forTrade(trade)(disc, math.floor(size / 2), Draw.C.sun, z + 1)
	return disc
end

return Glyphs
