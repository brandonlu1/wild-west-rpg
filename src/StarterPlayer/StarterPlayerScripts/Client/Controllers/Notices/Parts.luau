--!strict
--[[
	Parts: the pieces the popups share, every one from the menu shell's kit
	(Ui.Glass), as on the "Popups, restyled from the shell" canvas. A private
	part of Notices.

	  Parts.text(parent, name, style, size, z?) -> Core.Text
	      a line in one of the canvas's text styles, as tall as its line
	  Parts.fit(parent, name, style, size, room, z?) -> Fit
	      a line `room` px wide that shrinks to fit (a long quest's name)
	  Parts.show(label, style, text, at)   words at text size `at`
	  Parts.fitter(label, style, size, least?) -> Fitter
	      shows words on a label, shrinking them to fit a room when given one
	  Parts.measure(label, size) -> number?   its words' width (yields)
	  Parts.shrunk(size, width, room, least?) -> number   the size that fits
	  Parts.share(boxes, area, gap, vertical)   lays boxes out evenly
	  Parts.window(root, frame, spec)   the menu's window at popup size
	      (Glass.Pane) in `root`, with its title and line
	  Parts.stage(parent, layout, z?) -> Stage
	      an item on show: a light in its rarity, a floor ring, its render
	  Parts.stat(parent, sizes, z?) -> Stat   a dark box: icon, label, value
	  Parts.hint(parent, size, words, key?, keyFirst, z?) -> Frame
	      a quiet line with a key badge ("In your bag [Tab]")
	  Parts.timer(parent, z?) -> Timer   the gold line an invite runs down
	  Parts.item(key) -> Shown   what popups show of a Tables/Items key
	  Parts.rarity(name?) -> Color3
	  Parts.toLocal(group, point)   a screen point in a HudLayout group's pixels
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")

local Browse = require(ReplicatedStorage.Shared.Inventory.Browse)
local Guns = require(ReplicatedStorage.Shared.Tables.Guns)
local Items = require(ReplicatedStorage.Shared.Tables.Items)
local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local GlassArt = require(UiFolder.GlassArt)
local HudLayout = require(UiFolder.HudLayout)
local ItemArt = require(UiFolder.ItemArt)
local ItemIcons = require(UiFolder.ItemIcons)
local Pane = require(UiFolder.Glass.Pane)
local Tile = require(UiFolder.Glass.Tile)
local Tokens = require(UiFolder.Tokens)

local Parts = {}

local C = Core.C
local F = Core.F
local plateArt = GlassArt.plate

export type Style = "title" | "kicker" | "big" | "name" | "label" | "meta" | "say" | "sub" | "count" | "value" | "gain" | "hint"
type StyleSpec = { font: Font, colour: Color3, tracking: number?, caps: boolean?, shadow: number?, line: number? }

-- The canvas's text classes: Cinzel (RomanAntique here, its lowercase as small capitals) for
-- titles, Inter (Builder Sans) for the rest. `line` is the line height per text size.
local STYLES: { [Style]: StyleSpec } = {
	title = { font = F.display, colour = C.title, tracking = 0.1, caps = true, shadow = 0.55, line = 1.3 },
	kicker = { font = F.display, colour = C.gold, tracking = 0.24, caps = true },
	big = { font = F.display, colour = C.title, tracking = 0.08, caps = true, shadow = 0.55 },
	name = { font = F.display, colour = C.title, caps = true, line = 1.15 },
	label = { font = F.display, colour = C.toneLight, tracking = 0.14, caps = true },
	meta = { font = F.semibold, colour = C.toneLight, line = 1.2 },
	say = { font = F.semibold, colour = C.title, line = 1.25 },
	sub = { font = F.body, colour = C.toneLight, line = 1.3 },
	count = { font = F.bold, colour = C.white, shadow = 0.4 },
	value = { font = F.bold, colour = C.white },
	gain = { font = F.bold, colour = C.gold, shadow = 0.3 },
	hint = { font = F.semibold, colour = C.toneLight },
}

local DEFAULT_RARITY = "Common"
local FIT_LEAST = 0.5 -- a line shrinks no smaller than this share of its size, then cuts off
local FIT_SLACK = 0.97 -- small capitals and tracking round per size, so leave a little room
local STAGE_RADIUS = 14
local STAGE_FILL_A = 0.03
local STAGE_RIM_A = 0.14
local STAGE_LIGHT_A = 0.24
local STAGE_LIGHT = Vector2.new(0.88, 0.94) -- of the stage: radial-gradient(58% 62%), gone by 76%
local FLOOR_SHADE_A = 0.6
local FLOOR_RING_A = 0.34
local STAGE_ICON = 0.6 -- of the picture's shorter side, for an item with no render yet
local PIP = 5 -- a pip's side; turned 45 degrees it is about the canvas's 10 px diamond
local MOST_PIPS = 0
for _, n in Tile.RARITY_PIPS do
	MOST_PIPS = math.max(MOST_PIPS, n)
end
local PIP_STEP = 9
local PIPS_FROM = Vector2.new(17, 17) -- the right-hand pip's centre, from the stage's top right
local STAT_RADIUS = 14
local STAT_FILL_A = 0.24
local STAT_RIM_A = 0.18
local STAT_GAP = 8
local HINT_GAP = 8
local HINT_KEY = 1.85 -- the key badge's height per text size (24 at 13)
local TIMER_H = 3
local TIMER_TRACK_A = 0.2
local TIMER_GOLD = ColorSequence.new({
	ColorSequenceKeypoint.new(0, C.goldDeep),
	ColorSequenceKeypoint.new(0.7, C.gold),
	ColorSequenceKeypoint.new(1, C.goldHi),
})

-- A reward's or a stat's icon colour.
export type Tone = "plain" | "gold" | "steel" | "heart"
Parts.TONES = table.freeze({ plain = C.silverHi, gold = C.gold, steel = C.steel, heart = C.heart }) :: { [Tone]: Color3 }

function Parts.lineHeight(style: Style, size: number): number
	return math.ceil(size * (STYLES[style].line or 1))
end

function Parts.text(parent: Instance, name: string, style: Style, size: number, z: number?): Core.Text
	local s = STYLES[style]
	local t = Core.text(parent, name, {
		font = s.font,
		size = size,
		colour = s.colour,
		tracking = s.tracking,
		caps = s.caps,
		shadow = s.shadow,
		z = z,
	})
	t.label.Size = UDim2.new(1, 0, 0, Parts.lineHeight(style, size))
	return t
end

-- A line as wide as its words, for a row laid out by a UIListLayout.
function Parts.word(parent: Instance, name: string, style: Style, size: number, order: number, z: number?): Core.Text
	local t = Parts.text(parent, name, style, size, z)
	t.label.AutomaticSize = Enum.AutomaticSize.X
	t.label.Size = UDim2.fromOffset(0, Parts.lineHeight(style, size))
	t.label.LayoutOrder = order
	return t
end

-- Shows `text` on a label made in `style` at text size `at`, its tracking and capitals scaled to it.
function Parts.show(label: TextLabel, style: Style, text: string, at: number)
	local spec = STYLES[style]
	local spaced = (spec.tracking or 0) > 0 or spec.caps == true -- as Core.text decides
	label.TextSize = at
	label.Text = if spaced then Core.styled(text, spec.font, at, spec.tracking or 0, spec.caps == true) else text
end

-- How wide `label`'s words are at `size` (its font, rich text and all), from TextService. It
-- yields; nil, with a warning, when they couldn't be measured.
function Parts.measure(label: TextLabel, size: number): number?
	local params = Instance.new("GetTextBoundsParams")
	params.Text = label.Text
	params.RichText = label.RichText
	params.Font = label.FontFace
	params.Size = size
	local ok, bounds = pcall(TextService.GetTextBoundsAsync, TextService, params)
	if not ok then
		warn(`Notices: couldn't measure "{label.Text}" to fit it: {bounds}`)
		return nil
	end
	return bounds.X
end

-- The text size at which words `width` px wide at `size` fit `room` px, no smaller than
-- `least` (FIT_LEAST if nil) of `size`: past that the line cuts off.
function Parts.shrunk(size: number, width: number, room: number, least: number?): number
	if width <= room then
		return size
	end
	return math.max(math.floor(size * room * FIT_SLACK / width), math.ceil(size * (least or FIT_LEAST)))
end

-- Shows words on a line, and given a room shrinks them to fit it.
export type Fitter = (text: string, room: number?) -> ()

-- Shows text on `label` in `style` at `size`, keeping its tracking and capitals. Given a room
-- it shrinks once TextService has measured the words (a fade-in hides the swap), no smaller
-- than `least` of `size`; past that the label cuts off. The newest call owns the label.
function Parts.fitter(label: TextLabel, style: Style, size: number, least: number?): Fitter
	local asked = 0
	return function(text: string, room: number?)
		asked += 1
		local mine = asked
		Parts.show(label, style, text, size)
		if room == nil then
			return
		end
		task.spawn(function()
			local width = Parts.measure(label, size)
			if width == nil or mine ~= asked then
				return
			end
			local fits = Parts.shrunk(size, width, room, least)
			if fits < size then
				Parts.show(label, style, text, fits)
			end
		end)
	end
end

export type Fit = { label: TextLabel, set: (text: string) -> () }

-- A line `room` px wide that shrinks to fit (Parts.fitter). The caller places it.
function Parts.fit(parent: Instance, name: string, style: Style, size: number, room: number, z: number?): Fit
	local label = Parts.text(parent, name, style, size, z).label
	label.Size = UDim2.fromOffset(room, Parts.lineHeight(style, size))
	label.TextTruncate = Enum.TextTruncate.AtEnd
	local fitTo = Parts.fitter(label, style, size)
	return {
		label = label,
		set = function(text: string)
			fitTo(text, room)
		end,
	}
end

-- Lays `boxes` side by side (or one over another) across `area`, sharing it evenly with `gap`
-- between them, on whole pixels.
function Parts.share(boxes: { GuiObject }, area: HudLayout.Box, gap: number, vertical: boolean)
	local count = #boxes
	if count == 0 then
		return
	end
	local along = if vertical then area.h else area.w
	local each = (along - (count - 1) * gap) / count
	for i, b in boxes do
		local from = math.round((i - 1) * (each + gap))
		local size = math.round((i - 1) * (each + gap) + each) - from
		if vertical then
			b.Position = UDim2.fromOffset(area.x, area.y + from)
			b.Size = UDim2.fromOffset(area.w, size)
		else
			b.Position = UDim2.fromOffset(area.x + from, area.y)
			b.Size = UDim2.fromOffset(size, area.h)
		end
	end
end

function Parts.rarity(name: string?): Color3
	local colour = (Tokens.colour :: any)[name or DEFAULT_RARITY]
	return if typeof(colour) == "Color3" then colour else (Tokens.colour :: any)[DEFAULT_RARITY]
end

export type WindowSpec = { w: number, h: number, pad: number, lineY: number?, title: string?, solid: boolean? }

-- The window's title sits in the header band, over a plain line (no star: the shell's star marks
-- its tabs, and a popup has none).
function Parts.window(root: GuiObject, frame: HudLayout.PopupFrame, spec: WindowSpec): Core.Text?
	Pane.build(root, {
		size = Vector2.new(spec.w, spec.h),
		radius = frame.radius,
		edge = frame.edge,
		folds = frame.folds,
		lineY = spec.lineY,
		solid = spec.solid,
	})
	local lineY = spec.lineY
	if lineY == nil then
		return nil
	end
	local rule = Core.rule(root, "Line", 1.5, nil, nil, 3)
	rule.root.AnchorPoint = Vector2.new(0, 0.5)
	rule.root.Position = UDim2.fromOffset(spec.pad, lineY)
	rule.layout(spec.w - 2 * spec.pad)
	if spec.title == nil then
		return nil
	end
	local title = Parts.text(root, "Title", "title", frame.title, 3)
	title.label.TextXAlignment = Enum.TextXAlignment.Left
	title.label.AnchorPoint = Vector2.new(0, 0.5)
	title.label.Position = UDim2.fromOffset(spec.pad, lineY / 2)
	title.label.Size = UDim2.fromOffset(spec.w - 2 * spec.pad, Parts.lineHeight("title", frame.title))
	title.set(spec.title :: string)
	return title
end

export type Shown = {
	key: string,
	name: string,
	rarity: string,
	colour: Color3,
	kind: string, -- "Pistol", "Material", "Head"
	art: string?, -- its render (Ui.ItemArt)
	icon: string, -- its line icon, shown while it has no render
	pips: number,
	def: Items.Item?,
}

-- A gun says its class, gear the slot it goes in (as the bag's card does), the rest its kind.
local function kindOf(def: Items.Item): string
	local gun = def.gun and Guns[def.gun]
	if gun then
		return gun.class
	end
	if def.slot then
		return Browse.label(def.slot) .. if def.kind == "Cosmetic" then " look" else ""
	end
	return def.kind
end

-- An unknown key (a retired item) shows as its key, as the bag shows it.
function Parts.item(key: string): Shown
	local def = Items[key]
	local icon = ItemIcons.of(key, def)
	local rarity = if def then def.rarity else DEFAULT_RARITY
	return {
		key = key,
		name = if def then def.name else key,
		rarity = rarity,
		colour = Parts.rarity(rarity),
		kind = if def then kindOf(def) else "Item",
		art = ItemArt.of(key),
		icon = icon,
		pips = Tile.RARITY_PIPS[rarity] or 1,
		def = def,
	}
end

export type Stage = { root: Frame, show: (shown: Shown) -> () }

-- The inventory doll's stage, as the canvas draws it under an item: faint silver glass with a
-- light in the item's rarity, a dark floor with a thin ring in that rarity, the render over it.
function Parts.stage(parent: Instance, layout: HudLayout.Stage, z: number?): Stage
	local zz = z or 3
	local b = layout.box
	local root = Core.frame(parent, "Stage", zz)
	root.Position = UDim2.fromOffset(b.x, b.y)
	root.Size = UDim2.fromOffset(b.w, b.h)
	Core.slice(root, plateArt, "fill", STAGE_RADIUS, C.silver, 1 - STAGE_FILL_A, zz)
	local light = Core.atlasImage(root, "Light", GlassArt.floorShade, zz)
	light.AnchorPoint = Vector2.new(0.5, 0.5)
	light.Position = UDim2.fromScale(0.5, 0.5)
	light.Size = UDim2.fromScale(STAGE_LIGHT.X, STAGE_LIGHT.Y)
	light.ImageTransparency = 1 - STAGE_LIGHT_A
	local rim = Core.slice(root, plateArt, "rim", STAGE_RADIUS, C.silver, 0, zz)
	rim.ImageTransparency = Core.rimTransparency(STAGE_RIM_A, STAGE_RADIUS / plateArt.big, 1)

	local f = layout.floor
	local function floorPart(name: string, rect: any, colour: Color3, alpha: number): ImageLabel
		local i = Core.atlasImage(root, name, rect, zz)
		i.AnchorPoint = Vector2.new(0.5, 1)
		i.Position = UDim2.new(0.5, 0, 1, -f.bottom)
		i.Size = UDim2.fromOffset(f.w, f.h)
		i.ImageColor3 = colour
		i.ImageTransparency = 1 - alpha
		return i
	end
	floorPart("Shade", GlassArt.floorShade, C.black, FLOOR_SHADE_A)
	local ring = floorPart("Ring", GlassArt.floorRing, C.silver, FLOOR_RING_A)

	local a = layout.art
	local art = Core.image(root, "Art", zz)
	art.ScaleType = Enum.ScaleType.Fit
	art.Position = UDim2.fromOffset(a.x, a.y)
	art.Size = UDim2.fromOffset(a.w, a.h)
	local icon = Core.icon(root, "parts", math.round(math.min(a.w, a.h) * STAGE_ICON), C.silverHi, zz)
	icon.Position = UDim2.fromOffset(a.x + a.w / 2, a.y + a.h / 2)

	local pips: { Frame } = {}
	for i = 1, MOST_PIPS do
		local pip = Core.frame(root, "Pip" .. i, zz)
		pip.AnchorPoint = Vector2.new(0.5, 0.5)
		pip.Size = UDim2.fromOffset(PIP, PIP)
		pip.Position = UDim2.new(1, -PIPS_FROM.X - (i - 1) * PIP_STEP, 0, PIPS_FROM.Y)
		pip.Rotation = 45
		pip.BackgroundTransparency = 0
		table.insert(pips, pip)
	end

	local function show(shown: Shown)
		light.ImageColor3 = shown.colour
		ring.ImageColor3 = shown.colour
		art.Visible = shown.art ~= nil
		art.Image = shown.art or ""
		icon.Visible = shown.art == nil
		if shown.art == nil then
			Core.setIcon(icon, shown.icon)
		end
		for i, pip in pips do
			pip.Visible = i <= shown.pips
			pip.BackgroundColor3 = shown.colour
		end
	end

	return { root = root, show = show }
end

export type Stat = { root: Frame, set: (icon: string?, label: string?, value: string, tone: Tone?) -> () }

-- A reward or a number on a dark box: icon, quiet label, bold value, centred. The caller sizes it.
function Parts.stat(parent: Instance, sizes: HudLayout.StatSizes, z: number?): Stat
	local zz = z or 3
	local root = Core.frame(parent, "Stat", zz)
	Core.slice(root, plateArt, "fill", STAT_RADIUS, C.black, 1 - STAT_FILL_A, zz)
	local rim = Core.slice(root, plateArt, "rim", STAT_RADIUS, C.silver, 0, zz)
	rim.ImageTransparency = Core.rimTransparency(STAT_RIM_A, STAT_RADIUS / plateArt.big, 1)
	local row = Core.fill(root, "Row", zz + 1)
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, sizes.gap or STAT_GAP)
	list.Parent = row
	local holder = Core.frame(row, "IconHolder", zz + 1)
	holder.Size = UDim2.fromOffset(sizes.icon, sizes.icon)
	holder.LayoutOrder = 1
	local icon = Core.icon(holder, "coin", sizes.icon, C.gold, zz + 1)
	local label = Parts.word(row, "Label", "sub", sizes.label, 2, zz + 1)
	local value = Parts.word(row, "Value", "value", sizes.value, 3, zz + 1)

	local function set(iconName: string?, labelText: string?, valueText: string, tone: Tone?)
		holder.Visible = iconName ~= nil
		if iconName then
			Core.setIcon(icon, iconName)
			icon.ImageColor3 = Parts.TONES[tone or "plain"]
		end
		label.label.Visible = labelText ~= nil and labelText ~= ""
		label.set(labelText or "")
		value.set(valueText)
	end

	return { root = root, set = set }
end

-- A row as wide as its words; the caller places it (AnchorPoint and Position).
function Parts.hint(parent: Instance, size: number, words: string, key: string?, keyFirst: boolean, z: number?): Frame
	local zz = z or 3
	local keyH = math.round(size * HINT_KEY)
	local row = Core.frame(parent, "Hint", zz)
	row.AutomaticSize = Enum.AutomaticSize.X
	row.Size = UDim2.fromOffset(0, keyH)
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, HINT_GAP)
	list.Parent = row
	Parts.word(row, "Words", "hint", size, 2, zz).set(words)
	if key then
		Core.keyBadge(row, key, keyH, size, zz + 1).LayoutOrder = if keyFirst then 1 else 3
	end
	return row
end

export type Timer = { root: Frame, set: (left: number) -> () }

-- A thin track the caller places; set(left) shows how much time is left (0..1).
function Parts.timer(parent: Instance, z: number?): Timer
	local track = Core.frame(parent, "Timer", z)
	track.BackgroundColor3 = C.silver
	track.BackgroundTransparency = 1 - TIMER_TRACK_A
	track.Size = UDim2.new(1, 0, 0, TIMER_H)
	Core.corner(track)
	local left = Core.frame(track, "Left", z)
	left.BackgroundColor3 = C.white
	left.BackgroundTransparency = 0
	left.Size = UDim2.fromScale(1, 1)
	Core.corner(left)
	Core.gradient(left, TIMER_GOLD)
	return {
		root = track,
		set = function(share: number)
			left.Size = UDim2.fromScale(math.clamp(share, 0, 1), 1)
		end,
	}
end

-- A point on the screen (absolute pixels) in a HudLayout group's design pixels.
function Parts.toLocal(group: Frame, point: Vector2): Vector2
	local scale = group:FindFirstChildOfClass("UIScale")
	local k = if scale then scale.Scale else 1
	return (point - group.AbsolutePosition) / k
end

return Parts
