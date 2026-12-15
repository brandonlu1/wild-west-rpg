--!strict
--[[
	DialogueController.Buttons: the faces of the talk screen's buttons (the
	approved talk screen's ACCEPT and REJECT), drawn into a TextButton the
	caller sizes:
	  gold   gold glass with a white top edge and a gold glow (ACCEPT, BUY)
	  glass  dark glass with a silver rim that turns gold under the pointer
	         (REJECT, KEEP SHOPPING)
	  off    glass, faint rim and grey words: a refusal that says why
	  warn   ember glass with a light rim (a sale that can't be undone)

	  Buttons.face(button, label, radius) -> Face   label: the button's words
	  face.set(kind)
	  face.paint(hovered)
	  Buttons.INK   dark words on gold
]]

local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)

local C = Core.C
local ART = Core.Art.plate

export type Kind = "gold" | "glass" | "off" | "warn"

export type Face = {
	set: (kind: Kind) -> (),
	paint: (hovered: boolean) -> (),
}

local GLOW = 0.38 -- the gold glow
local SHINE = 0.6 -- the white top edge
local GLASS = 0.62
local RIM = 0.58
local OFF_RIM = 0.4
local OFF_WORDS = Color3.fromHex("a9adb4")
local WARN_GLOW = 0.4
local BRIGHTEN = 1.08 -- a coloured face under the pointer
local INK = Color3.fromHex("1d1609")
local WARN_INK = Color3.fromHex("fff4ee")
local GOLD = Core.stops({ { 0, "fff0c4" }, { 0.45, "f2d07c" }, { 1, "c99a45" } })
local EMBER = Core.stops({ { 0, "e0735f" }, { 1, "b8432f" } })
local EMBER_RIM = Color3.fromHex("f0a090")
-- The top highlight: the rim's top edge only, gone below the corner's curve.
local SHINE_FADE = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.22, 1),
	NumberSequenceKeypoint.new(1, 1),
})

local function brighten(sequence: ColorSequence, by: number): ColorSequence
	local keys = {}
	for i, key in sequence.Keypoints do
		local c = key.Value
		keys[i] = ColorSequenceKeypoint.new(key.Time, Color3.new(math.min(1, c.R * by), math.min(1, c.G * by), math.min(1, c.B * by)))
	end
	return ColorSequence.new(keys)
end
local GOLD_BRIGHT = brighten(GOLD, BRIGHTEN)
local EMBER_BRIGHT = brighten(EMBER, BRIGHTEN)

local Buttons = {}

Buttons.INK = INK

function Buttons.face(button: GuiButton, label: TextLabel, radius: number): Face
	local scale = radius / ART.big
	local edge = radius + 1
	local glow = Core.slice(button, ART, "glow", radius, C.gold, 1, 1)
	local outer = Core.slice(button, ART, "rim", edge, C.goldRim, 1, 1, -1)
	local glass = Core.slice(button, ART, "fill", radius, C.glass, 1 - GLASS, 1)
	local fill = Core.slice(button, ART, "fill", radius, C.white, 1, 2)
	local tint = Core.gradient(fill, GOLD, nil, 90)
	local shine = Core.slice(button, ART, "rim", radius, C.white, 1, 2)
	Core.gradient(shine, nil, SHINE_FADE, 90)
	local rim = Core.slice(button, ART, "rim", radius, C.silver, 1, 2)
	local kind: Kind = "glass"

	local function paint(hovered: boolean)
		local coloured = kind == "gold" or kind == "warn"
		glass.ImageTransparency = if coloured then 1 else 1 - GLASS
		fill.ImageTransparency = if coloured then 0 else 1
		shine.ImageTransparency = if kind == "gold" then Core.rimTransparency(SHINE, scale, 1) else 1
		outer.ImageTransparency = if coloured then Core.rimTransparency(1, edge / ART.big, 1) else 1
		outer.ImageColor3 = if kind == "warn" then EMBER_RIM else C.goldRim
		glow.ImageTransparency = if kind == "gold" then 1 - GLOW elseif kind == "warn" then 1 - WARN_GLOW else 1
		glow.ImageColor3 = if kind == "warn" then C.warn else C.gold
		if kind == "gold" then
			tint.Color = if hovered then GOLD_BRIGHT else GOLD
		elseif kind == "warn" then
			tint.Color = if hovered then EMBER_BRIGHT else EMBER
		end
		local lit = hovered and kind == "glass"
		rim.ImageTransparency = if coloured then 1
			else Core.rimTransparency(if lit then 1 elseif kind == "off" then OFF_RIM else RIM, scale, 1.5)
		rim.ImageColor3 = if lit then C.goldRim else C.silver
		label.TextColor3 = if kind == "gold" then INK
			elseif kind == "warn" then WARN_INK
			elseif kind == "off" then OFF_WORDS
			elseif lit then C.goldHi
			else C.silverHi
	end

	local hovered = false
	return {
		set = function(newKind: Kind)
			kind = newKind
			paint(hovered)
		end,
		paint = function(on: boolean)
			hovered = on
			paint(hovered)
		end,
	}
end

return Buttons
