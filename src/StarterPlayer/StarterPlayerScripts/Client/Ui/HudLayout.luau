--!strict
--[[
	HudLayout: where every HUD piece sits, in the HUD canvas's design pixels
	(PC drawn at 1920x1080, phones at 844x390 landscape). Pure data plus the
	groups that place it.

	  HudLayout.current()          the layout for this device, chosen once from
	                               UserInputService.PreferredInput (Touch: phone),
	                               which starts from the device's own inputs
	  HudLayout.screen(name, displayOrder) -> ScreenGui
	      a ScreenGui measured as the layouts are drawn: the whole screen,
	      Roblox's top bar included. Every gui holding groups uses one, so
	      the HUD, toasts, title cards and boss bars line up.
	  HudLayout.group(parent, anchor, layout?) -> Frame
	      a design-size frame pinned to a screen anchor ("topLeft", "top",
	      "topRight", "bottomLeft", "bottom", "bottomRight", "centre") and scaled
	      to the screen; pieces go in at their design positions, so a corner
	      piece keeps to its corner on any screen shape.

	Gamepads use the PC layout with gamepad buttons on the key caps. A later
	change of input swaps the key caps only (Hud follows PreferredInput for
	those live), so a phone that picks up a gamepad keeps its pad. The pad
	buttons are keyed by input action names.
]]

local UserInputService = game:GetService("UserInputService")

local HudLayout = {}

export type Box = { x: number, y: number, w: number, h: number }
export type Anchor = "topLeft" | "top" | "topRight" | "bottomLeft" | "bottom" | "bottomRight" | "centre"

local function box(x: number, y: number, w: number, h: number): Box
	return { x = x, y = y, w = w, h = h }
end

export type Layout = {
	name: string, -- "pc" | "phone"
	ref: Vector2,
	minScale: number,
	anchors: { [string]: Anchor },
	badge: Box,
	badgeRadius: number,
	hpIcon: Box,
	hp: Box,
	stIcon: Box,
	st: Box,
	xp: Box,
	effects: { x: number, y: number, size: number, gap: number },
	slots: { x: number?, y: number, size: number, gap: number, split: number, radius: number, edge: number, step: number? },
	ammo: Box?,
	compass: Box,
	ppd: number, -- compass pixels per degree
	chip: { x: number, y: number, h: number },
	money: Box,
	menu: { x: number, y: number, size: number, step: number, ids: { string } },
	quest: Box,
	questRows: number,
	toasts: { x: number, y: number, w: number, h: number, gap: number, most: number, slide: number },
	boss: Box,
	bossGap: number,
	title: { x: number, y: number, size: number },
	banner: { x: number, y: number, size: number },
	pad: { [string]: { x: number, y: number, size: number } },
	text: { [string]: number },
}

local PC: Layout = {
	name = "pc",
	ref = Vector2.new(1920, 1080),
	minScale = 0.7,
	anchors = {
		vitals = "bottomLeft",
		slots = "bottom",
		ammo = "bottomRight",
		compass = "top",
		money = "topRight",
		quest = "topRight",
		toasts = "topRight",
		moments = "top",
		pad = "bottomRight",
		padLeft = "bottomLeft",
	},
	badge = box(32, 966, 78, 78),
	badgeRadius = 22,
	hpIcon = box(123, 975, 20, 20),
	hp = box(152, 972, 300, 26),
	stIcon = box(124, 1009, 18, 18),
	st = box(152, 1012, 250, 12),
	xp = box(124, 1038, 328, 4),
	effects = { x = 152, y = 910, size = 36, gap = 12 },
	slots = { y = 982, size = 68, gap = 10, split = 26, radius = 16, edge = 4 },
	ammo = box(1652, 970, 236, 78),
	compass = box(750, 22, 420, 44),
	ppd = 2.6,
	chip = { x = 960, y = 76, h = 28 },
	money = box(1296, 28, 240, 56),
	menu = { x = 1560, y = 28, size = 56, step = 68, ids = { "inventory", "skills", "journal", "map", "settings" } },
	quest = box(1528, 116, 360, 122),
	questRows = 2,
	toasts = { x = 1568, y = 264, w = 320, h = 42, gap = 8, most = 2, slide = 26 }, -- p9: two at a time
	boss = box(600, 146, 720, 16),
	bossGap = 10,
	title = { x = 960, y = 300, size = 76 },
	banner = { x = 960, y = 292, size = 50 },
	pad = {},
	text = {
		badge = 30,
		badgeLabel = 10,
		hp = 15,
		slotIcon = 36,
		key = 13,
		count = 12,
		cd = 20,
		cardinal = 16,
		pin = 12,
		chip = 12,
		chipSub = 11,
		money = 20,
		menuIcon = 26,
		menuKey = 11,
		questTitle = 16,
		quest = 14,
		toast = 14,
		bossName = 20,
		bossPhase = 12,
		titleSub = 19,
		bannerSub = 16,
		ammoName = 12,
		ammoBig = 32,
		ammoSmall = 16,
		fxTime = 10,
	},
}

local PHONE: Layout = {
	name = "phone",
	ref = Vector2.new(844, 390),
	minScale = 0,
	anchors = {
		vitals = "topLeft",
		slots = "bottom",
		ammo = "bottomRight",
		compass = "top",
		money = "topRight",
		quest = "topRight",
		toasts = "top",
		moments = "top",
		pad = "bottomRight",
		padLeft = "bottomLeft",
	},
	badge = box(165, 8, 44, 44),
	badgeRadius = 14,
	hpIcon = box(216, 11, 13, 13),
	hp = box(233, 9, 132, 16),
	stIcon = box(216, 29, 12, 12),
	st = box(233, 31, 110, 7),
	xp = box(216, 45, 149, 3),
	effects = { x = 233, y = 58, size = 26, gap = 6 },
	slots = { x = 300, y = 308, size = 48, gap = 8, split = 0, radius = 12, edge = 3, step = 56 },
	ammo = nil,
	compass = box(372, 8, 200, 32),
	ppd = 1.6,
	chip = { x = 472, y = 44, h = 20 },
	money = box(580, 8, 116, 44),
	menu = { x = 705, y = 8, size = 44, step = 48, ids = { "inventory", "settings" } },
	quest = box(608, 58, 189, 52),
	questRows = 1,
	toasts = { x = 430, y = 66, w = 172, h = 26, gap = 6, most = 2, slide = 6 },
	boss = box(380, 28, 184, 7),
	bossGap = 6,
	title = { x = 422, y = 250, size = 24 },
	banner = { x = 422, y = 236, size = 20 },
	-- Clear of Roblox's own touch controls: the jump button (717,270,80,80),
	-- the thumbstick (70,190,170,170) and the top-left buttons (47,6,110,44).
	pad = {
		Fire = { x = 620, y = 196, size = 88 },
		Aim = { x = 540, y = 236, size = 64 },
		Brand = { x = 560, y = 156, size = 64 },
		Dash = { x = 640, y = 120, size = 64 },
		Roll = { x = 732, y = 150, size = 52 },
		Crouch = { x = 738, y = 214, size = 44 },
		Reload = { x = 614, y = 304, size = 52 },
		Burst = { x = 552, y = 306, size = 48 },
		Sprint = { x = 250, y = 196, size = 44 },
	},
	text = {
		badge = 18,
		badgeLabel = 7,
		hp = 11,
		slotIcon = 26,
		key = 10,
		count = 9,
		cd = 18,
		cardinal = 12,
		pin = 9,
		chip = 9,
		chipSub = 8,
		money = 13,
		menuIcon = 22,
		menuKey = 9,
		questTitle = 11,
		quest = 10,
		toast = 10,
		bossName = 11,
		bossPhase = 9,
		titleSub = 11,
		bannerSub = 10,
		ammoName = 9,
		ammoBig = 18,
		ammoSmall = 10,
		fxTime = 8,
		pad = 8,
		padCount = 16,
		padOf = 9,
	},
}

-- The pad buttons on the left of the screen go in the bottom-left group.
HudLayout.LEFT_PAD = { Sprint = true }

HudLayout.PC = PC
HudLayout.PHONE = PHONE

local ANCHOR_POINTS: { [Anchor]: Vector2 } = {
	topLeft = Vector2.new(0, 0),
	top = Vector2.new(0.5, 0),
	topRight = Vector2.new(1, 0),
	bottomLeft = Vector2.new(0, 1),
	bottom = Vector2.new(0.5, 1),
	bottomRight = Vector2.new(1, 1),
	centre = Vector2.new(0.5, 0.5),
}

local chosen: Layout? = nil

function HudLayout.current(): Layout
	if chosen == nil then
		chosen = if UserInputService.PreferredInput == Enum.PreferredInput.Touch then PHONE else PC
	end
	return chosen :: Layout
end

function HudLayout.isPhone(): boolean
	return HudLayout.current().name == "phone"
end

-- The screen-fit scale for `layout` on a screen of `size`.
function HudLayout.scaleFor(layout: Layout, size: Vector2): number
	if size.X <= 0 or size.Y <= 0 then
		return 1
	end
	return math.max(layout.minScale, math.min(size.X / layout.ref.X, size.Y / layout.ref.Y))
end

-- The canvas boards are whole screens with Roblox's own buttons drawn in, and
-- the layouts keep clear of them, so no inset is taken off here.
function HudLayout.screen(name: string, displayOrder: number): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.DisplayOrder = displayOrder
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.None
	return gui
end

function HudLayout.group(parent: Instance, anchor: Anchor, layout: Layout?): Frame
	local l = layout or HudLayout.current()
	local point = ANCHOR_POINTS[anchor]
	assert(point, `HudLayout.group: no anchor '{anchor}'`)
	local group = Instance.new("Frame")
	group.Name = anchor
	group.BackgroundTransparency = 1
	group.BorderSizePixel = 0
	group.AnchorPoint = point
	group.Position = UDim2.fromScale(point.X, point.Y)
	group.Size = UDim2.fromOffset(l.ref.X, l.ref.Y)
	local scale = Instance.new("UIScale")
	scale.Parent = group
	group.Parent = parent

	-- Fit to the ScreenGui this lands in (its size is the screen, minus any insets it keeps).
	local watched: RBXScriptConnection? = nil
	local function follow()
		if watched then
			watched:Disconnect()
			watched = nil
		end
		local screen = group:FindFirstAncestorWhichIsA("LayerCollector")
		if screen == nil then
			return
		end
		local function fit()
			scale.Scale = HudLayout.scaleFor(l, screen.AbsoluteSize)
		end
		watched = screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
		fit()
	end
	group.AncestryChanged:Connect(follow)
	group.Destroying:Connect(function()
		if watched then
			watched:Disconnect()
		end
	end)
	follow()
	return group
end

return HudLayout
