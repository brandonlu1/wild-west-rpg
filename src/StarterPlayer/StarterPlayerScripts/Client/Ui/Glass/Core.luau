--!strict
--[[
	Glass.Core: the glass look's tokens and its small parts (style A of the
	fantasy menu canvas). Use it through Ui.Glass.

	Every picture is white (GlassArt) and tinted here. The 9-slice families
	are drawn at 2x with the big corners top-left and bottom-right, so one
	picture gives any radius: SliceScale = radius / big.
]]

local TweenService = game:GetService("TweenService")

local GlassArt = require(script.Parent.Parent.GlassArt)
local Pools = require(script.Parent.Pools)

local Core = {}

export type Family = typeof(GlassArt.plate)
export type Look = "idle" | "hover" | "selected" | "cast" | "warn"

local WHITE = Color3.new(1, 1, 1)
local TONE = Color3.fromHex("b8bcc2")

Core.Art = GlassArt

Core.C = {
	glass = Color3.fromHex("141518"),
	tone = TONE,
	toneLight = TONE:Lerp(WHITE, 0.45),
	silver = TONE:Lerp(WHITE, 0.6),
	silverHi = TONE:Lerp(WHITE, 0.85),
	gold = Color3.fromHex("f2d07c"),
	goldRim = Color3.fromHex("f7e2a6"),
	goldHi = Color3.fromHex("fff7de"),
	goldDeep = Color3.fromHex("c9a24e"),
	warn = Color3.fromHex("ff6159"),
	cream = Color3.fromHex("efe7d6"),
	onCream = Color3.fromHex("17181c"),
	focus = Color3.fromHex("9ad7ff"),
	steel = Color3.fromHex("8fc4ff"),
	sea = Color3.fromHex("8fd3c9"),
	venom = Color3.fromHex("a9d46e"),
	horse = Color3.fromHex("e0b97f"),
	heart = Color3.fromHex("ff6a60"),
	text = Color3.fromHex("eef0f3"),
	title = Color3.fromHex("f3f4f6"),
	body = Color3.fromHex("e6e8eb"),
	parchment = Color3.fromHex("f4efe6"),
	sub = Color3.fromHex("e8e2d4"),
	white = WHITE,
	black = Color3.new(0, 0, 0),
	night = Color3.fromRGB(5, 6, 9),
}
local C = Core.C

local function family(name: string, weight: Enum.FontWeight?): Font
	return Font.new(`rbxasset://fonts/families/{name}.json`, weight or Enum.FontWeight.Regular)
end

-- Inter, the canvases' words, is a Roblox-made font on the Creator Store.
local INTER = "rbxassetid://12187365364"

-- Libre Baskerville, a Roblox-made font on the Creator Store.
local LIBRE_BASKERVILLE = "rbxassetid://12187365769"

-- Roblox has no Cinzel, the canvases' headings: the shell's Roman Antique has its classical
-- capitals but one light, narrow weight; Libre Baskerville Bold is the nearest in weight and width
-- (the talk screen's). The shell's words are Builder Sans; the talk screen's are Inter.
Core.F = {
	display = family("RomanAntique"),
	heading = Font.new(LIBRE_BASKERVILLE, Enum.FontWeight.Bold),
	body = family("BuilderSans", Enum.FontWeight.Medium),
	semibold = family("BuilderSans", Enum.FontWeight.SemiBold),
	bold = family("BuilderSans", Enum.FontWeight.Bold),
	inter = Font.new(INTER, Enum.FontWeight.Medium),
	interSemibold = Font.new(INTER, Enum.FontWeight.SemiBold),
	interBold = Font.new(INTER, Enum.FontWeight.Bold),
	interHeavy = Font.new(INTER, Enum.FontWeight.ExtraBold),
}

-- The canvas's timings, in seconds.
Core.T = {
	flash = 0.17,
	trailDelay = 0.42,
	trailDrain = 0.42,
	heal = 0.65,
	hurt = 0.52,
	ready = 0.48,
	cast = 0.65,
	selRing = 0.45,
	badgeRing = 0.9,
	pop = 0.52,
	bossIn = 0.38,
	bannerIn = 0.38,
	bannerHold = 2.2,
	bannerShrink = 0.62,
	chipFlash = 0.9,
	titleIn = 0.32,
	titleOut = 0.45,
	toastIn = 0.26,
	toastLife = 3.3,
	toastFade = 0.34,
	staminaLinger = 2,
	open = 0.3,
	close = 0.18,
	dim = 0.25,
	slide = 0.32,
	hover = 0.12,
}

Core.OPEN = TweenInfo.new(Core.T.open, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
Core.CLOSE = TweenInfo.new(Core.T.close, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
Core.SLIDE = TweenInfo.new(Core.T.slide, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
Core.QUICK = TweenInfo.new(Core.T.hover, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

-- The plates' default strengths (alpha) from the canvas.
local GLASS_ALPHA = 0.52
local POOL_A, POOL_B = 0.26, 0.14
local EDGE_A = 0.24
local SHADOW_A = 0.34
-- A 1-pixel line drawn by a 9-slice rim keeps the rim picture's width (3 image px) times
-- the slice scale; wider lines get fainter so they read as thin as the canvas's.
local RIM_IMAGE_PX = GlassArt.plate.rim

-- The canvas's light pools: tone from the top-left and, fainter, the bottom-right; a chosen
-- plate's gold from the top-left.
Core.POOL = table.freeze({
	tone = Pools.radial("topLeft", Vector2.new(0.9, 1.3), 0.72, POOL_A, C.tone),
	toneLow = Pools.radial("bottomRight", Vector2.new(0.8, 1.2), 0.72, POOL_B, C.tone),
	gold = Pools.radial("topLeft", Vector2.new(1, 1.2), 0.7, POOL_A, C.gold),
})
local TONE_POOLS = { Core.POOL.tone, Core.POOL.toneLow }

-- What a plate shows: rim, glow, light pools (at most two) and a gold wash.
export type LookSpec = {
	rim: Color3,
	rimA: number,
	glow: Color3,
	glowA: number,
	pools: { Pools.Pool },
	wash: number,
}
export type LookChanges = {
	rim: Color3?,
	rimA: number?,
	glow: Color3?,
	glowA: number?,
	pools: { Pools.Pool }?,
	wash: number?,
}

local LOOKS: { [Look]: LookSpec } = {
	idle = { rim = C.silver, rimA = 0.64, glow = C.silver, glowA = 0.14, pools = TONE_POOLS, wash = 0 },
	hover = { rim = C.goldRim, rimA = 0.9, glow = C.gold, glowA = 0.36, pools = TONE_POOLS, wash = 0 },
	selected = { rim = C.goldRim, rimA = 0.9, glow = C.gold, glowA = 0.4, pools = { Core.POOL.gold }, wash = 0.09 },
	cast = { rim = C.steel, rimA = 0.8, glow = C.steel, glowA = 0.55, pools = TONE_POOLS, wash = 0 },
	warn = { rim = C.warn, rimA = 0.7, glow = C.warn, glowA = 0.4, pools = TONE_POOLS, wash = 0 },
}
Core.LOOKS = LOOKS

-- A named look with some parts changed, for a screen's own states.
function Core.lookFrom(base: Look, changes: LookChanges): LookSpec
	local from = LOOKS[base]
	assert(from, `Glass.lookFrom: no look '{base}'`)
	return table.freeze({
		rim = changes.rim or from.rim,
		rimA = changes.rimA or from.rimA,
		glow = changes.glow or from.glow,
		glowA = changes.glowA or from.glowA,
		pools = changes.pools or from.pools,
		wash = changes.wash or from.wash,
	})
end

function Core.easeOut(t: number): number
	local u = 1 - math.clamp(t, 0, 1)
	return 1 - u * u * u
end

function Core.tween(instance: Instance, info: TweenInfo, goal: { [string]: any }): Tween
	local t = TweenService:Create(instance, info, goal)
	t:Play()
	return t
end

-- Instances ---------------------------------------------------------------

function Core.frame(parent: Instance?, name: string, z: number?): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	f.ZIndex = z or 1
	f.Parent = parent
	return f
end

function Core.image(parent: Instance?, name: string, z: number?): ImageLabel
	local i = Instance.new("ImageLabel")
	i.Name = name
	i.BackgroundTransparency = 1
	i.BorderSizePixel = 0
	i.ZIndex = z or 1
	i.Parent = parent
	return i
end

-- A frame filling its parent, `inset` pixels in from each side (negative: out).
function Core.fill(parent: Instance?, name: string, z: number?, inset: number?): Frame
	local f = Core.frame(parent, name, z)
	local i = inset or 0
	f.Position = UDim2.fromOffset(i, i)
	f.Size = UDim2.new(1, -2 * i, 1, -2 * i)
	return f
end

-- Places a box given by its top-left corner and size, pivoting on its centre (so a UIScale
-- on it grows and shrinks in place).
function Core.place(item: GuiObject, x: number, y: number, w: number, h: number)
	item.AnchorPoint = Vector2.new(0.5, 0.5)
	item.Position = UDim2.fromOffset(x + w / 2, y + h / 2)
	item.Size = UDim2.fromOffset(w, h)
end

function Core.corner(parent: Instance, radius: UDim?): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = radius or UDim.new(1, 0)
	c.Parent = parent
	return c
end

function Core.stroke(parent: Instance, colour: Color3, thickness: number, transparency: number): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = colour
	s.Thickness = thickness
	s.Transparency = transparency
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

function Core.gradient(parent: Instance, colour: ColorSequence?, transparency: NumberSequence?, rotation: number?): UIGradient
	local g = Instance.new("UIGradient")
	if colour then
		g.Color = colour
	end
	if transparency then
		g.Transparency = transparency
	end
	g.Rotation = rotation or 0
	g.Parent = parent
	return g
end

-- Colour stops { {at, "rrggbb"}, ... } as a ColorSequence.
function Core.stops(list: { { any } }): ColorSequence
	local keys = {}
	for _, stop in list do
		table.insert(keys, ColorSequenceKeypoint.new(stop[1], Color3.fromHex(stop[2])))
	end
	return ColorSequence.new(keys)
end

-- 9-slice layers ----------------------------------------------------------

-- How faint a rim drawn at slice scale `scale` must be to read as a line `width` px wide.
function Core.rimTransparency(alpha: number, scale: number, width: number): number
	return 1 - alpha * math.min(1, width / (RIM_IMAGE_PX * scale))
end

-- One layer of a 9-slice family filling its parent: kind "fill" | "rim" | "glow". A glow
-- reaches outside its parent by the family's glow pad (scaled with the radius).
function Core.slice(
	parent: Instance,
	art: Family,
	kind: string,
	radius: number,
	colour: Color3,
	transparency: number,
	z: number?,
	inset: number?
): ImageLabel
	local scale = radius / art.big
	local i = Core.image(parent, kind, z)
	i.ScaleType = Enum.ScaleType.Slice
	i.SliceScale = scale
	i.ImageColor3 = colour
	i.ImageTransparency = transparency
	if kind == "glow" then
		i.Image = art.glow
		i.SliceCenter = Rect.new(art.glowCorner, art.glowCorner, art.glowCorner + art.mid, art.glowCorner + art.mid)
		local pad = art.glowPad * scale
		i.Position = UDim2.fromOffset(-pad, -pad)
		i.Size = UDim2.new(1, 2 * pad, 1, 2 * pad)
	else
		assert(kind == "fill" or kind == "rim", `Glass.slice: no layer kind '{kind}'`)
		i.Image = if kind == "rim" then art.rimImage else art.fill
		i.SliceCenter = Rect.new(art.big, art.big, art.big + art.mid, art.big + art.mid)
		local d = inset or 0
		i.Position = UDim2.fromOffset(d, d)
		i.Size = UDim2.new(1, -2 * d, 1, -2 * d)
	end
	return i
end

-- Atlas pictures -----------------------------------------------------------

type Rect = { x: number, y: number, w: number, h: number, sheet: string? }

local function atlasRect(i: ImageLabel, rect: Rect)
	i.Image = if rect.sheet then (GlassArt :: any)[rect.sheet] else GlassArt.atlas
	i.ImageRectOffset = Vector2.new(rect.x, rect.y)
	i.ImageRectSize = Vector2.new(rect.w, rect.h)
end

function Core.hasIcon(name: string): boolean
	return GlassArt.icons[name] ~= nil
end

function Core.setIcon(i: ImageLabel, name: string)
	local rect = GlassArt.icons[name]
	if rect == nil then
		error(`Glass: no icon '{name}' in GlassArt.icons`, 2)
	end
	atlasRect(i, rect)
end

-- An icon from the atlas, `size` px square, centred on its parent unless placed after.
function Core.icon(parent: Instance, name: string, size: number, colour: Color3, z: number?): ImageLabel
	local i = Core.image(parent, "Icon", z)
	Core.setIcon(i, name)
	i.AnchorPoint = Vector2.new(0.5, 0.5)
	i.Position = UDim2.fromScale(0.5, 0.5)
	i.Size = UDim2.fromOffset(size, size)
	i.ImageColor3 = colour
	return i
end

-- How much of a sprite's square its drawing fills (height), so sprites are sized by the star.
local SPRITE_FILL = { star = 0.86, twinkle = 0.75, cross = 0.9 }

-- A sprite (star, twinkle, cross) whose drawing is `height` px tall, centred on (x, y).
function Core.sprite(parent: Instance, name: string, height: number, colour: Color3, z: number?): ImageLabel
	local rect = GlassArt.sprites[name]
	if rect == nil then
		error(`Glass: no sprite '{name}' in GlassArt.sprites`, 2)
	end
	local i = Core.image(parent, name, z)
	atlasRect(i, rect)
	local side = height / (SPRITE_FILL[name] or 1)
	i.AnchorPoint = Vector2.new(0.5, 0.5)
	i.Size = UDim2.fromOffset(side, side)
	i.ImageColor3 = colour
	return i
end

function Core.atlasImage(parent: Instance, name: string, rect: { x: number, y: number, w: number, h: number }, z: number?): ImageLabel
	local i = Core.image(parent, name, z)
	atlasRect(i, rect)
	return i
end

-- Text ----------------------------------------------------------------------

-- Tracking is spaces between letters, sized from the font's space (em of TextSize, measured with
-- TextService, 2026-12-14).
local SPACE_EM: { [string]: { [Enum.FontWeight]: number } } = {
	[INTER] = {
		[Enum.FontWeight.Medium] = 0.221,
		[Enum.FontWeight.SemiBold] = 0.207,
		[Enum.FontWeight.Bold] = 0.194,
		[Enum.FontWeight.ExtraBold] = 0.179,
	},
	[LIBRE_BASKERVILLE] = { [Enum.FontWeight.Bold] = 0.217 },
}
-- TODO: Roman Antique (0.193) and Builder Sans (0.201 to 0.211) measure narrower too, so the
-- shell's tracking comes out 22 to 29% short of its canvases; its approved pages were tuned with
-- this guess, so moving them to measured widths waits on a design decision.
local GUESSED_SPACE_EM = 0.27

local function spaceEm(font: Font): number
	local weights = SPACE_EM[font.Family]
	if weights == nil then
		return GUESSED_SPACE_EM
	end
	local em = weights[font.Weight]
	if em == nil then
		error(`Glass: no space width measured for {font.Family} at {font.Weight}`, 3)
	end
	return em
end

-- Cinzel draws lowercase as small capitals; these are capitals at this size.
local SMALL_CAPS = 0.8
local ESCAPES = { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;", ['"'] = "&quot;", ["'"] = "&apos;" }

function Core.escape(text: string): string
	return (string.gsub(text, "[&<>\"']", ESCAPES))
end

-- RichText for `text` in `font` at `size` with letter spacing `tracking` (em, as CSS
-- letter-spacing) and, when `caps`, lowercase drawn as small capitals.
function Core.styled(text: string, font: Font, size: number, tracking: number, caps: boolean): string
	local gap = tracking * size
	local spacer = if gap >= 0.5 then `<font size="{math.max(1, math.round(gap / spaceEm(font)))}"> </font>` else ""
	local small = math.round(size * SMALL_CAPS)
	local out = {}
	for _, code in utf8.codes(text) do
		local ch = utf8.char(code)
		if #out > 0 then
			table.insert(out, spacer)
		end
		local safe = ESCAPES[ch] or ch
		if caps and string.match(ch, "^%l$") then
			table.insert(out, `<font size="{small}">{string.upper(safe)}</font>`)
		else
			table.insert(out, safe)
		end
	end
	return table.concat(out)
end

export type TextOptions = {
	font: Font,
	size: number,
	colour: Color3,
	tracking: number?,
	caps: boolean?,
	alignX: Enum.TextXAlignment?,
	alignY: Enum.TextYAlignment?,
	shadow: number?, -- a dark outline's transparency, for text over the open world
	z: number?,
}

export type Text = {
	label: TextLabel,
	set: (text: string) -> (),
}

-- A label whose text keeps its tracking and capitals (set() re-styles it).
function Core.text(parent: Instance, name: string, options: TextOptions): Text
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.BorderSizePixel = 0
	l.FontFace = options.font
	l.TextSize = options.size
	l.TextColor3 = options.colour
	l.TextXAlignment = options.alignX or Enum.TextXAlignment.Center
	l.TextYAlignment = options.alignY or Enum.TextYAlignment.Center
	l.ZIndex = options.z or 1
	local styled = (options.tracking or 0) > 0 or options.caps == true
	l.RichText = styled
	l.Text = ""
	if options.shadow then
		local s = Core.stroke(l, C.night, 1, options.shadow)
		s.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	end
	l.Parent = parent
	local function set(text: string)
		l.Text = if styled then Core.styled(text, options.font, options.size, options.tracking or 0, options.caps == true) else text
	end
	return { label = l, set = set }
end

-- Plates --------------------------------------------------------------------

export type PlateOptions = {
	radius: number, -- the big corners (top-left, bottom-right); the small ones follow the picture
	edge: number?, -- the inner edge line's inset (none when nil)
	glass: number?, -- the glass's opacity
	glow: boolean?, -- the outer glow and shadow (default on)
	button: boolean?, -- the host is a TextButton
	round: boolean?, -- a circle instead of the 9-slice shape
	z: number?,
}

export type Plate = {
	root: GuiObject,
	look: Frame,
	setLook: (look: Look | LookSpec) -> (),
	ring: (colour: Color3?, seconds: number?, grow: number?) -> (),
}

local POOL_LAYERS = 2
-- Re-lay pools only when the plate's shape changes, not on every frame of a hover's grow.
local POOL_ASPECT_STEP = 0.001

type PoolLayer = { gradient: UIGradient, paint: (colour: Color3) -> () }
local NO_POOL = NumberSequence.new(1) -- a pool layer's gradient until the plate has a size

-- A glass plate: shadow and glow, glass, light pools, an inner edge and a rim. Content goes
-- in the root at ZIndex 2 or more (the look is a ZIndex 1 child that draws first).
function Core.plate(parent: Instance?, name: string, options: PlateOptions): Plate
	local host: GuiObject
	if options.button then
		local b = Instance.new("TextButton")
		b.Text = ""
		b.AutoButtonColor = false
		b.BackgroundTransparency = 1
		b.BorderSizePixel = 0
		host = b
	else
		host = Core.frame(nil, name)
	end
	host.Name = name
	host.ZIndex = options.z or 1
	local look = Core.fill(host, "Look", 1)
	local art = GlassArt.plate
	local r = options.radius
	local scale = r / art.big
	local glassT = 1 - (options.glass or GLASS_ALPHA)

	local glow: ImageLabel? = nil
	local setRim: (Color3, number) -> ()
	local setWash: (number) -> ()
	-- Pool layers keep ImageTransparency 0 (faders scale it); their gradients draw the light.
	local poolLayers: { PoolLayer } = {}

	if options.round then
		local reach = GlassArt.roundGlow.w / GlassArt.roundGlowDisc
		if options.glow ~= false then
			for i, colour in { C.black, C.silver } do
				local g = Core.atlasImage(look, if i == 1 then "Shadow" else "Glow", GlassArt.roundGlow, 1)
				g.AnchorPoint = Vector2.new(0.5, 0.5)
				g.Position = UDim2.fromScale(0.5, 0.5)
				g.Size = UDim2.fromScale(reach, reach)
				g.ImageColor3 = colour
				g.ImageTransparency = if i == 1 then 1 - SHADOW_A else 1 - LOOKS.idle.glowA
				if i == 2 then
					glow = g
				end
			end
		end
		local disc = Core.fill(look, "Glass", 1)
		disc.BackgroundTransparency = glassT
		disc.BackgroundColor3 = C.glass
		Core.corner(disc)
		for i = 1, POOL_LAYERS do
			local layer = Core.fill(look, `Pool{i}`, 1)
			layer.BackgroundTransparency = 0
			Core.corner(layer)
			poolLayers[i] = {
				gradient = Core.gradient(layer, nil, NO_POOL),
				paint = function(colour)
					layer.BackgroundColor3 = colour
				end,
			}
		end
		local wash = Core.fill(look, "Wash", 1)
		wash.BackgroundColor3 = C.gold
		Core.corner(wash)
		if options.edge then
			local edge = Core.fill(look, "Edge", 1, options.edge)
			Core.corner(edge)
			Core.stroke(edge, C.toneLight, 1, 1 - EDGE_A)
		end
		local rimFrame = Core.fill(look, "Rim", 1)
		Core.corner(rimFrame)
		local stroke = Core.stroke(rimFrame, C.silver, 1.5, 0)
		setRim = function(colour, alpha)
			stroke.Color = colour
			stroke.Transparency = 1 - alpha
		end
		setWash = function(alpha)
			wash.BackgroundTransparency = 1 - alpha
		end
	else
		if options.glow ~= false then
			Core.slice(look, art, "glow", r, C.black, 1 - SHADOW_A, 1).Name = "Shadow"
			glow = Core.slice(look, art, "glow", r, C.silver, 1 - LOOKS.idle.glowA, 1)
		end
		Core.slice(look, art, "fill", r, C.glass, glassT, 1).Name = "Glass"
		for i = 1, POOL_LAYERS do
			local layer = Core.slice(look, art, "fill", r, C.tone, 0, 1)
			layer.Name = `Pool{i}`
			poolLayers[i] = {
				gradient = Core.gradient(layer, nil, NO_POOL),
				paint = function(colour)
					layer.ImageColor3 = colour
				end,
			}
		end
		local wash = Core.slice(look, art, "fill", r, C.gold, 1, 1)
		wash.Name = "Wash"
		if options.edge then
			local inner = math.max(1, r - options.edge)
			local edge = Core.slice(look, art, "rim", inner, C.toneLight, Core.rimTransparency(EDGE_A, inner / art.big, 1), 1, options.edge)
			edge.Name = "Edge"
		end
		local rim = Core.slice(look, art, "rim", r, C.silver, 0, 1)
		setRim = function(colour, alpha)
			rim.ImageColor3 = colour
			rim.ImageTransparency = Core.rimTransparency(alpha, scale, 1.5)
		end
		setWash = function(alpha)
			wash.ImageTransparency = 1 - alpha
		end
	end

	local pools: { Pools.Pool } = {}
	local laidAspect = -1
	local function layPools(force: boolean)
		local size = look.AbsoluteSize
		if size.X <= 0 or size.Y <= 0 then
			return
		end
		local aspect = size.X / size.Y
		if not force and math.abs(aspect - laidAspect) < POOL_ASPECT_STEP * aspect then
			return
		end
		laidAspect = aspect
		for i, layer in poolLayers do
			Pools.lay(layer.gradient, pools[i], size)
		end
	end
	look:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		layPools(false)
	end)

	local function setLook(choice: Look | LookSpec)
		local spec: LookSpec
		if type(choice) == "string" then
			local named = LOOKS[choice]
			assert(named, `Glass.plate: no look '{choice}'`)
			spec = named
		else
			spec = choice
		end
		assert(#spec.pools <= POOL_LAYERS, `Glass.plate: a look has at most {POOL_LAYERS} pools`)
		setRim(spec.rim, spec.rimA)
		pools = spec.pools
		for i, layer in poolLayers do
			local pool = pools[i]
			if pool then
				layer.paint(pool.colour)
			end
		end
		layPools(true)
		setWash(spec.wash)
		local g = glow
		if g then
			g.ImageColor3 = spec.glow
			g.ImageTransparency = 1 - spec.glowA
		end
	end

	-- A rim that grows and fades out from the plate (selection, level up, ready).
	local function ring(colour: Color3?, seconds: number?, grow: number?)
		local info = TweenInfo.new(seconds or Core.T.selRing, Enum.EasingStyle.Cubic)
		local burst: GuiObject
		if options.round then
			local f = Core.fill(host, "Ring", 3, -2)
			Core.corner(f)
			Core.tween(Core.stroke(f, colour or C.goldRim, 1.5, 0.1), info, { Transparency = 1 })
			burst = f
		else
			local i = Core.slice(host, art, "rim", r + 2, colour or C.goldRim, 0.1, 3, -2)
			i.Name = "Ring"
			Core.tween(i, info, { ImageTransparency = 1 })
			burst = i
		end
		local s = Instance.new("UIScale")
		s.Parent = burst
		Core.tween(s, info, { Scale = grow or 1.35 })
		task.delay(info.Time, function()
			burst:Destroy()
		end)
	end

	setLook("idle")
	host.Parent = parent
	return {
		root = host,
		look = look,
		setLook = setLook,
		ring = ring,
	}
end

-- Makes a button grow on hover and shrink when pressed (`onHover(on)` for colour changes).
function Core.pressable(button: GuiButton, hover: number?, press: number?, onHover: ((boolean) -> ())?): UIScale
	local scale = button:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")
	scale.Parent = button
	local over, down = false, false
	local function update()
		local target = if not button.Interactable
			then 1
			elseif down then (press or 0.96)
			elseif over then (hover or 1.05)
			else 1
		Core.tween(scale, Core.QUICK, { Scale = target })
	end
	button.MouseEnter:Connect(function()
		over = true
		update()
		if onHover then
			onHover(true)
		end
	end)
	button.MouseLeave:Connect(function()
		over, down = false, false
		update()
		if onHover then
			onHover(false)
		end
	end)
	button.MouseButton1Down:Connect(function()
		down = true
		update()
	end)
	button.MouseButton1Up:Connect(function()
		down = false
		update()
	end)
	return scale
end

-- A key badge ("Q", "Tab", "LB"): `height` px tall, at least as wide. Cream with dark ink unless
-- `face` and `ink` say otherwise (a dark one on a gold button).
function Core.keyBadge(
	parent: Instance,
	key: string,
	height: number,
	textSize: number,
	z: number?,
	face: Color3?,
	ink: Color3?
): Frame
	local badge = Core.frame(parent, "Key", z)
	local width = math.max(height, math.ceil((utf8.len(key) or #key) * textSize * 0.62 + textSize * 0.7))
	badge.Size = UDim2.fromOffset(width, height)
	local radius = math.min(8, height * 0.27)
	local shade = Core.slice(badge, GlassArt.plate, "fill", radius, C.black, 0.5, 1)
	shade.Position = UDim2.fromOffset(0, 1)
	Core.slice(badge, GlassArt.plate, "fill", radius, face or C.cream, 0, 1)
	local t = Core.text(badge, "Label", { font = Core.F.bold, size = textSize, colour = ink or C.onCream, z = 2 })
	t.label.Size = UDim2.fromScale(1, 1)
	t.set(key)
	return badge
end

-- A text button in the glass look: kind "primary" (gold), "secondary" or "danger".
-- `extra.key` puts a key badge before the words (popups' Y and N); `extra.textSize` sets
-- the words' size.
export type Button = { root: GuiObject, button: TextButton, label: TextLabel, plate: Plate }
export type ButtonExtra = { key: string?, textSize: number? }

local BUTTON_TEXT = { primary = C.gold, secondary = C.toneLight, danger = C.warn }
local BUTTON_LOOK: { [string]: Look } = { primary = "selected", secondary = "idle", danger = "warn" }
local BUTTON_KEY_GAP = 10
local BUTTON_KEY_HEIGHT = 1.85 -- the key badge's height per text size

function Core.button(parent: Instance, text: string, kind: string, size: Vector2, order: number?, extra: ButtonExtra?): Button
	local look = BUTTON_LOOK[kind]
	assert(look, `Glass.button: no kind '{kind}'`)
	local plate = Core.plate(parent, "Button", { radius = math.min(14, size.Y / 2), glass = 0.4, button = true })
	local host = plate.root :: TextButton
	host.Size = UDim2.fromOffset(size.X, size.Y)
	host.LayoutOrder = order or 0
	plate.setLook(look)
	local textSize = if extra and extra.textSize then extra.textSize else math.min(15, size.Y * 0.5)
	local key = extra and extra.key
	local holder: GuiObject = host
	if key then
		local row = Core.fill(host, "Words", 2)
		local list = Instance.new("UIListLayout")
		list.FillDirection = Enum.FillDirection.Horizontal
		list.HorizontalAlignment = Enum.HorizontalAlignment.Center
		list.VerticalAlignment = Enum.VerticalAlignment.Center
		list.SortOrder = Enum.SortOrder.LayoutOrder
		list.Padding = UDim.new(0, BUTTON_KEY_GAP)
		list.Parent = row
		Core.keyBadge(row, key, math.round(textSize * BUTTON_KEY_HEIGHT), textSize, 3).LayoutOrder = 1
		holder = row
	end
	local t = Core.text(holder, "Label", { font = Core.F.semibold, size = textSize, colour = BUTTON_TEXT[kind], z = 2 })
	if key then
		t.label.AutomaticSize = Enum.AutomaticSize.X
		t.label.Size = UDim2.fromScale(0, 1)
		t.label.LayoutOrder = 2
	else
		t.label.Size = UDim2.new(1, -12, 1, 0)
		t.label.Position = UDim2.fromOffset(6, 0)
		t.label.TextTruncate = Enum.TextTruncate.AtEnd
	end
	t.label.TextScaled = false
	t.set(text)
	Core.pressable(host, 1.04, 0.97, function(on)
		if kind == "secondary" then
			t.label.TextColor3 = if on then C.silverHi else C.toneLight
			plate.setLook(if on then "hover" else "idle")
		end
	end)
	return { root = host, button = host, label = t.label, plate = plate }
end

-- Lines -----------------------------------------------------------------------

-- Transparency along one piece [from, to] (0..1) of a line `alpha` strong whose ends fade
-- over `fade` of the whole line; the pieces of a split line share one fade.
function Core.lineFade(alpha: number, from: number, to: number, fade: number): NumberSequence
	local function at(u: number): number
		local k = math.clamp(math.min(u / fade, (1 - u) / fade), 0, 1)
		return 1 - alpha * k
	end
	local keys = { NumberSequenceKeypoint.new(0, at(from)) }
	for _, u in { fade, 1 - fade } do
		if u > from and u < to then
			table.insert(keys, NumberSequenceKeypoint.new((u - from) / (to - from), at(u)))
		end
	end
	table.insert(keys, NumberSequenceKeypoint.new(1, at(to)))
	return NumberSequence.new(keys)
end

export type Rule = { root: Frame, layout: (width: number, at: number?) -> () }

-- A thin silver rule with faded ends; with `star` (its height) a gold star sits on it with
-- `gap` px clear each side. layout(width, at) sizes it in design pixels, the star at `at`
-- (0..1, default the middle). The caller places root (AnchorPoint and Position).
function Core.rule(parent: Instance, name: string, thickness: number, star: number?, gap: number?, z: number?): Rule
	local holder = Core.frame(parent, name, z)
	local pieces: { Frame } = {}
	for i = 1, if star then 2 else 1 do
		local p = Core.frame(holder, "Line" .. i, z)
		p.BackgroundTransparency = 0
		p.BackgroundColor3 = C.silver
		p.AnchorPoint = Vector2.new(0, 0.5)
		Core.gradient(p)
		table.insert(pieces, p)
	end
	local mark = if star then Core.sprite(holder, "star", star, C.gold, z) else nil
	local function layout(width: number, at: number?)
		holder.Size = UDim2.fromOffset(width, math.max(thickness, star or 0))
		local spans = { { 0, 1 } }
		if mark and width > 0 then
			local centre = at or 0.5
			local clear = (gap or 0) / width
			spans = { { 0, math.max(0, centre - clear) }, { math.min(1, centre + clear), 1 } }
			mark.Position = UDim2.fromScale(centre, 0.5)
		end
		for i, p in pieces do
			local from, to = spans[i][1], spans[i][2]
			p.Visible = to > from
			p.Position = UDim2.fromScale(from, 0.5)
			p.Size = UDim2.new(to - from, 0, 0, thickness)
			if to > from then
				(p:FindFirstChildOfClass("UIGradient") :: UIGradient).Transparency = Core.lineFade(0.5, from, to, 0.16)
			end
		end
	end
	return { root = holder, layout = layout }
end

-- Fading groups ----------------------------------------------------------------

export type Fader = { set: (alpha: number) -> (), snapshot: () -> () }

local FADE_PROPS: { [string]: { string } } = {
	TextLabel = { "TextTransparency", "BackgroundTransparency" },
	TextButton = { "TextTransparency", "BackgroundTransparency" },
	ImageLabel = { "ImageTransparency", "BackgroundTransparency" },
	ImageButton = { "ImageTransparency", "BackgroundTransparency" },
	Frame = { "BackgroundTransparency" },
	UIStroke = { "Transparency" },
}

-- Fades a built group as one: snapshot() records how it looks now, set(alpha) scales every
-- part's opacity from that (1 is the snapshot). For groups whose parts don't change while
-- they fade; `exclude` (and what's in it) is left alone.
function Core.fader(root: Instance, exclude: Instance?): Fader
	local entries: { { instance: Instance, prop: string, base: number } } = {}
	local function snapshot()
		table.clear(entries)
		local all = root:GetDescendants()
		table.insert(all, root)
		for _, inst in all do
			local props = FADE_PROPS[inst.ClassName]
			local skip = exclude ~= nil and (inst == exclude or inst:IsDescendantOf(exclude))
			if props and not skip then
				for _, prop in props do
					local base = (inst :: any)[prop] :: number
					if base < 1 then
						table.insert(entries, { instance = inst, prop = prop, base = base })
					end
				end
			end
		end
	end
	local function set(alpha: number)
		for _, e in entries do
			(e.instance :: any)[e.prop] = 1 - (1 - e.base) * alpha
		end
	end
	snapshot()
	return { set = set, snapshot = snapshot }
end

return Core
