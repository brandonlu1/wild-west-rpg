--!strict
--[[
	Glass.Bars: the tube bars (health, stamina, XP, a boss), the cooldown
	sweep and the ring arc. Use them through Ui.Glass.

	A tube's fill is a 9-slice the width of its value, so its rounded right
	end matches the canvas's without clipping. set() takes the true value and
	step() draws it: a hit flashes and leaves a pale trail that drains after a
	moment, a heal sweeps up with a green sheen.
]]

local Core = require(script.Parent.Core)

local Bars = {}

local C = Core.C
local T = Core.T
local art = Core.Art.plate

local TRACK_GLASS = 0.72
local TRACK_RIM = 0.48
local TRACK_GLOW = 0.1
local TRACK_SHADOW = 0.35
local SILVER_TRACK = 0.2 -- the XP line's faint track
local FLASH_A = 0.55
local SHEEN_A = 0.8
local SHEEN = Color3.fromRGB(146, 236, 160)
local TRAIL_A = 0.9
local LOW_PULSE_A = 0.18
local LOW_PULSE_PERIOD = 1.1
local HIGHLIGHT_A = 0.42
local NOTCH_A = 0.7
local SWEEP_ALPHA = 0.66 -- night over a cooling button
local CHANGE = 1e-4

export type TubeOptions = {
	height: number,
	fill: ColorSequence,
	fillRotation: number?, -- 90 (top to bottom, the default) or 0 (left to right)
	trail: ColorSequence?, -- a hit leaves a trail (health, a boss)
	silverTrack: boolean?, -- the XP line's faint silver track instead of glass
	fillGlow: Color3?, -- a glow round the fill (XP)
	notches: { number }?,
	plain: boolean?, -- no hit flash, trail or heal sheen: for bars that move every frame (stamina) or only grow (XP)
	z: number?,
}

export type Tube = {
	root: Frame,
	set: (value: number, now: number) -> (),
	step: (now: number) -> (),
	setColours: (fill: ColorSequence) -> (),
	setBorder: (colour: Color3, alpha: number) -> (),
	setPulse: (on: boolean) -> (),
	value: () -> number,
}

-- A tube bar; the caller sizes and places root (its height should be options.height).
function Bars.tube(parent: Instance, name: string, options: TubeOptions): Tube
	local h = options.height
	local z = options.z or 1
	local root = Core.frame(parent, name, z)
	local silver = options.silverTrack == true
	local inset = if silver then 0 else 1
	local radius = h / 2
	local innerRadius = math.max(0.5, (h - 2 * inset) / 2)

	local rim: ImageLabel? = nil
	if silver then
		Core.slice(root, art, "fill", radius, C.silver, 1 - SILVER_TRACK, z).Name = "Track"
	else
		Core.slice(root, art, "glow", radius, C.black, 1 - TRACK_SHADOW, z).Name = "Shadow"
		Core.slice(root, art, "glow", radius, C.silver, 1 - TRACK_GLOW, z).Name = "Glow"
		Core.slice(root, art, "fill", radius, C.glass, 1 - TRACK_GLASS, z).Name = "Track"
		rim = Core.slice(root, art, "rim", radius, C.silver, Core.rimTransparency(TRACK_RIM, radius / art.big, 1), z + 1)
	end

	local inner = Core.fill(root, "Inner", z, inset)

	local trail: ImageLabel? = nil
	if options.trail then
		local t = Core.slice(inner, art, "fill", innerRadius, C.white, 1 - TRAIL_A, z)
		t.Name = "Trail"
		Core.gradient(t, options.trail, nil, 90)
		trail = t
	end

	local fill = Core.slice(inner, art, "fill", innerRadius, C.white, 0, z)
	fill.Name = "Fill"
	local fillGradient = Core.gradient(fill, options.fill, nil, options.fillRotation or 90)
	if options.fillGlow then
		Core.slice(fill, art, "glow", innerRadius, options.fillGlow, 0.4, z).Name = "FillGlow"
	end
	if h >= 8 then
		local shine = Core.frame(fill, "Highlight", z)
		shine.BackgroundTransparency = 1 - HIGHLIGHT_A
		shine.BackgroundColor3 = C.white
		shine.Position = UDim2.fromOffset(3, 2)
		shine.Size = UDim2.new(1, -6, 0, 1)
	end
	local flash = Core.slice(fill, art, "fill", innerRadius, C.white, 1, z)
	flash.Name = "Flash"
	flash.Position, flash.Size = UDim2.new(), UDim2.fromScale(1, 1)
	local sheen = Core.slice(fill, art, "fill", innerRadius, SHEEN, 1, z)
	sheen.Name = "Sheen"
	sheen.Position, sheen.Size = UDim2.new(), UDim2.fromScale(1, 1)
	Core.gradient(sheen, nil, NumberSequence.new(0.6, 0), 0)

	for _, at in options.notches or {} do
		local notch = Core.frame(inner, "Notch", z + 1)
		notch.BackgroundTransparency = 1 - NOTCH_A
		notch.BackgroundColor3 = C.night
		notch.AnchorPoint = Vector2.new(0.5, 0)
		notch.Position = UDim2.fromScale(at, 0)
		notch.Size = UDim2.new(0, 2, 1, 0)
	end

	local value = 1
	local healFrom, healAt = 1, -math.huge
	local trailFrom, hurtAt = 1, -math.huge
	local pulse = false

	local function shownAt(now: number): number
		local age = now - healAt
		if age < T.heal then
			return healFrom + (value - healFrom) * Core.easeOut(age / T.heal)
		end
		return value
	end

	local function trailAt(now: number): number
		local t = (now - hurtAt - T.trailDelay) / T.trailDrain
		if t <= 0 then
			return trailFrom
		end
		return trailFrom + (value - trailFrom) * Core.easeOut(t)
	end

	local function set(v: number, now: number)
		local new = math.clamp(v, 0, 1)
		if options.plain then
			value = new
			return
		end
		if new < value - CHANGE then
			trailFrom = math.max(trailAt(now), shownAt(now))
			hurtAt = now
		elseif new > value + CHANGE then
			healFrom = shownAt(now)
			healAt = now
		end
		value = new
	end

	local function step(now: number)
		local shown = shownAt(now)
		fill.Visible = shown > CHANGE
		fill.Size = UDim2.fromScale(shown, 1)
		if trail then
			local t = math.max(trailAt(now), shown)
			trail.Visible = t > shown + CHANGE
			trail.Size = UDim2.fromScale(t, 1)
		end
		local hit = math.max(0, 1 - (now - hurtAt) / T.flash)
		local glow = if pulse then LOW_PULSE_A * (0.5 + 0.5 * math.sin(now * 2 * math.pi / LOW_PULSE_PERIOD)) else 0
		flash.ImageTransparency = 1 - math.min(1, FLASH_A * hit + glow)
		sheen.ImageTransparency = 1 - SHEEN_A * math.clamp(1.25 - (now - healAt) / T.heal, 0, 1)
	end

	return {
		root = root,
		set = set,
		step = step,
		setColours = function(colours: ColorSequence)
			fillGradient.Color = colours
		end,
		setBorder = function(colour: Color3, alpha: number)
			local r = rim
			if r then
				r.ImageColor3 = colour
				r.ImageTransparency = Core.rimTransparency(alpha, radius / art.big, 1)
			end
		end,
		setPulse = function(on: boolean)
			pulse = on
		end,
		value = function()
			return value
		end,
	}
end

-- The cooldown sweep --------------------------------------------------------

export type Sweep = { root: Frame, set: (remaining: number) -> () }

-- Opaque on the first half of the gradient, clear on the second: each half of
-- the button shows the dark side of a gradient turned by the angle left.
local HALF = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.5, 0),
	NumberSequenceKeypoint.new(0.5001, 1),
	NumberSequenceKeypoint.new(1, 1),
})

-- A dark wedge over a square (or, with `round`, circular) button for what is
-- left of a cooldown: set(remaining 0..1), from twelve o'clock clockwise.
function Bars.sweep(parent: Instance, radius: number, round: boolean, z: number?): Sweep
	local root = Core.fill(parent, "Sweep", z)
	local gradients: { UIGradient } = {}
	for i = 1, 2 do
		local half = Core.frame(root, if i == 1 then "Left" else "Right", z)
		half.ClipsDescendants = true
		half.Position = UDim2.fromScale(if i == 1 then 0 else 0.5, 0)
		half.Size = UDim2.fromScale(0.5, 1)
		local mask: GuiObject
		if round then
			local disc = Core.frame(half, "Mask", z)
			disc.BackgroundColor3 = C.night
			disc.BackgroundTransparency = 1 - SWEEP_ALPHA
			Core.corner(disc)
			mask = disc
		else
			mask = Core.slice(half, art, "fill", radius, C.night, 1 - SWEEP_ALPHA, z)
		end
		mask.Size = UDim2.fromScale(2, 1)
		mask.Position = UDim2.fromScale(if i == 1 then 0 else -1, 0)
		gradients[i] = Core.gradient(mask, nil, HALF, 0)
	end
	root.Visible = false
	local function set(remaining: number)
		if remaining <= 0 then
			root.Visible = false
			return
		end
		root.Visible = true
		local angle = math.clamp(remaining, 0, 1) * 360
		gradients[2].Rotation = math.min(angle, 180)
		gradients[1].Rotation = math.max(angle, 180)
	end
	return { root = root, set = set }
end

-- The arc ----------------------------------------------------------------------

export type Arc = { root: Frame, set: (share: number) -> (), setColour: (colour: Color3) -> () }

-- A ring `thickness` px wide just inside a round plate, drawn for `share`
-- (0..1) of the way round from twelve o'clock clockwise: a boost's time left,
-- a mate's health. The sweep's halves, with a ring's stroke in place of a fill.
function Bars.arc(parent: Instance, thickness: number, colour: Color3, z: number?): Arc
	local root = Core.fill(parent, "Arc", z)
	local gradients: { UIGradient } = {}
	local strokes: { UIStroke } = {}
	for i = 1, 2 do
		local half = Core.frame(root, if i == 1 then "Left" else "Right", z)
		half.ClipsDescendants = true
		half.Position = UDim2.fromScale(if i == 1 then 0 else 0.5, 0)
		half.Size = UDim2.fromScale(0.5, 1)
		-- The stroke is drawn outside its frame, so the frame sits one thickness in.
		local ring = Core.frame(half, "Ring", z)
		ring.Size = UDim2.new(2, -2 * thickness, 1, -2 * thickness)
		ring.Position = UDim2.new(if i == 1 then 0 else -1, thickness, 0, thickness)
		Core.corner(ring)
		local stroke = Core.stroke(ring, colour, thickness, 0)
		strokes[i] = stroke
		gradients[i] = Core.gradient(stroke, nil, HALF, 0)
	end
	local shown = -1
	local function set(share: number)
		local s = math.clamp(share, 0, 1)
		if math.abs(s - shown) < CHANGE then
			return
		end
		shown = s
		root.Visible = s > 0
		local angle = s * 360
		gradients[2].Rotation = math.min(angle, 180)
		gradients[1].Rotation = math.max(angle, 180)
	end
	return {
		root = root,
		set = set,
		setColour = function(c: Color3)
			for _, stroke in strokes do
				stroke.Color = c
			end
		end,
	}
end

return Bars
