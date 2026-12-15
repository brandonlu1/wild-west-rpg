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

	`notices` is where the popups over the HUD sit (Controllers/Notices), as
	drawn on the "Popups, restyled from the shell" canvas
	(https://claude.ai/artifact/3bFq7GzCpsjUaiPfuXtDg4), in the same pixels.
	The pick-up feed sits higher than drawn on PC, clear of the status effects
	row, and a phone's XP gain stays under the level badge for the same reason;
	a phone's pick-ups and invites sit lower than drawn, clear of that gain, and
	its quest and find windows take the level-up window's span, clear of the
	zone chip, the pick-ups and the tracker (the find window shorter for it).

	The pieces drawn after the first HUD (the clock, live events, the minimap,
	the posse, a run's objective, the tool wheel, the spyglass) are as on the
	"HUD, the remaining pieces" canvas
	(https://claude.ai/artifact/1fpLzKq5qv9APKfwBYfNvh), in the same pixels,
	but for PC's top right: the canvas drew the minimap top left and money
	and the menu buttons top right, and the user moved the minimap there
	with only the tracked quest under it (2026-12-14: "dont show the things
	in the top right, except the quest thing which would be under the map").
	So PC opens the hub's tabs by key, its money joins the pick-ups, and its
	tucked invites wait in a bag of their own; the toasts and invites stack
	under the quest as they did.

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

-- Where the popups sit, in design pixels, pinned by the layout's anchors (feed, the vitals' XP
-- line, money, toasts, ask, event, moments, window). Boxes inside a popup are in its own pixels.

-- A popup that is the menu's window, smaller (Glass.Pane): its corners, edge light, folds, title size.
export type PopupFrame = { radius: number, edge: number, folds: Vector2, title: number }
-- An item on show: the stage in its window, the picture in the stage, the floor ring (its size
-- and how far it sits off the stage's bottom).
export type Stage = { box: Box, art: Box, floor: { w: number, h: number, bottom: number } }
-- A stat box's text sizes, and the room between its icon, label and value.
export type StatSizes = { label: number, value: number, icon: number, gap: number? }
-- A big moment's window, by look (Shared/Notices/Words): banner (a level, skill, place,
-- renown, or a quest that gave no item), reward (a quest that gave an item), find. Each line is
-- a y and a text size; `pad` is the line's margin each side.
export type MomentLayout = {
	box: Box,
	pad: number,
	lineY: number?,
	solid: boolean, -- the item card's fill (phones, where the world behind is busy and small)
	kicker: { y: number, size: number },
	title: { y: number, size: number }, -- a find's is the item's name
	label: { y: number, size: number }?, -- "Rewards"
	rewards: Box?, -- the reward row
	gap: number, -- between rewards
	words: boolean, -- a reward with an icon shows its label too ("Max health"); else icon and value
	sub: number?, -- the line in the rewards' place when there are none (a place, renown)
	tile: { share: number, inset: number, radius: number, gap: number }?, -- the item's share of the row
	stage: Stage?, -- a find
	meta: { y: number, size: number }?,
	hint: { y: number, size: number, key: string? }?, -- "In your bag", with the bag's key on PC
	stat: StatSizes, -- a reward's
}
-- A moment in a fight, or with the HUD quiet: one plate line. `fit` sizes it to its words,
-- centred on `box` (PC); else it is `box`, its kicker and title over its rewards.
export type CompactLayout = {
	box: Box,
	fit: boolean,
	radius: number,
	pad: number,
	gap: number,
	kicker: number,
	title: number,
	sub: number,
}
-- An invite: who asks, what for, two answers and the time left.
export type Ask = {
	x: number,
	y: number,
	w: number,
	h: number,
	radius: number,
	padTop: number,
	padSide: number,
	head: number,
	headRadius: number,
	headGap: number,
	lineGap: number,
	label: number,
	name: number,
	sub: number, -- 0: no line under the name
	buttonsY: number,
	buttonH: number,
	buttonGap: number,
	buttonText: number,
	keys: boolean,
	yesShare: number, -- the yes button's share of the row
	timerInset: number,
	timerBottom: number,
	slide: number, -- px it slides in from, + from the right
}
export type Notices = {
	frame: PopupFrame,
	-- pick-ups, a row each, stacking up from `bottom` (newest lowest)
	feed: {
		x: number,
		bottom: number,
		w: number,
		row: number,
		gap: number,
		most: number,
		slide: number,
		radius: number,
		tile: number,
		tileRadius: number,
		inset: number,
		padLeft: number,
		padRight: number,
		gapIn: number,
		name: number,
		sub: number,
		count: number,
		kind: boolean, -- "Rare · Material"; else the rarity alone
	},
	toasts: {
		x: number,
		y: number,
		w: number,
		h: number,
		gap: number,
		most: number,
		slide: number,
		radius: number,
		font: number,
		icon: number,
		padLeft: number,
		padRight: number,
		gapIn: number,
	},
	xpText: { x: number, top: number, w: number, font: number, rise: number, centred: boolean }, -- "+380 XP" by the XP line
	purse: { x: number, y: number, h: number, gap: number, font: number, icon: number }?, -- money chips under the money plate; without them money joins the pick-ups
	ask: Ask,
	-- the badge counting tucked invites on the Inventory button, or, with no menu (PC), on a bag
	-- of their own at `bag`, shown while any wait
	tucked: { size: number, font: number, bag: Box? },
	-- a world event across the top (PC); a phone shows it as the invite's card, one answer
	event: {
		box: Box,
		tile: number,
		inset: number,
		pad: number,
		padRight: number,
		gap: number,
		lineGap: number,
		label: number,
		title: number,
		sub: number,
		hint: number,
	}?,
	moments: { banner: MomentLayout, reward: MomentLayout, find: MomentLayout },
	compact: CompactLayout,
	-- the sell confirm
	sell: {
		box: Box,
		pad: number,
		lineY: number,
		stage: Stage,
		words: { x: number, y: number, w: number, name: number, meta: number, gap: number, centred: boolean },
		stats: Box,
		most: number,
		statGap: number,
		stat: StatSizes,
		buttons: Box,
		stacked: boolean, -- one over the other (phones), the yes one `yesH` tall
		yesH: number,
		yesShare: number,
		buttonGap: number,
		buttonText: number,
		keys: boolean,
	},
	dim: number, -- how dark the world goes behind the window
}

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
	money: Box?, -- none on PC
	menu: { x: number, y: number, size: number, step: number, ids: { string } }?, -- none on PC: keys open the tabs
	quest: Box,
	questRows: number,
	boss: Box,
	bossGap: number,
	title: { x: number, y: number, size: number },
	banner: { x: number, y: number, size: number },
	pad: { [string]: { x: number, y: number, size: number } },
	text: { [string]: number },
	notices: Notices,
	-- a live world event's chip under the zone chip, centred on chip.x
	event: { y: number, h: number, icon: number, gap: number, padLeft: number, padRight: number },
	minimap: Box?, -- PC only: a phone has the Map a tap away
	-- PC: a row each, `w` wide and `size` tall; phones: round heads `size` across, side by side
	posse: { x: number, y: number, size: number, gap: number, w: number?, rows: boolean },
	-- a run's card in the tracked quest's place: its pads, the title's and the time line's y, the step rows
	objective: { pad: number, head: number, line: number, first: number, step: number, rows: number, bar: number },
	-- the tools round the screen's middle, the pointed one's name on the hub
	wheel: { x: number, y: number, radius: number, tile: number, hub: number, icon: number, hubIcon: number },
	-- the spyglass's round view, the reading under it (`gap` below the glass), the reticle's gap
	-- and the key hints' row (keyboards and gamepads)
	lens: { x: number, y: number, radius: number, gap: number, readH: number, readPad: number, reticle: number, hintY: number },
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
		quest = "topRight",
		toasts = "topRight",
		moments = "top",
		pad = "bottomRight",
		padLeft = "bottomLeft",
		feed = "bottomLeft",
		ask = "topRight",
		bag = "topRight",
		event = "top",
		window = "centre",
		minimap = "topRight",
		posse = "topLeft",
		middle = "centre", -- the tool wheel and the spyglass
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
	money = nil,
	menu = nil,
	quest = box(1528, 272, 360, 122), -- under the minimap
	questRows = 2,
	boss = box(600, 146, 720, 16),
	bossGap = 10,
	title = { x = 960, y = 300, size = 76 },
	banner = { x = 960, y = 292, size = 50 },
	pad = {},
	event = { y = 114, h = 40, icon = 18, gap = 10, padLeft = 12, padRight = 16 },
	minimap = box(1660, 28, 228, 228), -- square, as the minimap is round
	posse = { x = 32, y = 340, size = 52, gap = 8, w = 228, rows = true },
	objective = { pad = 16, head = 15, line = 42, first = 54, step = 30, rows = 2, bar = 3 },
	wheel = { x = 960, y = 520, radius = 210, tile = 76, hub = 158, icon = 36, hubIcon = 34 },
	lens = { x = 960, y = 470, radius = 340, gap = 22, readH = 86, readPad = 20, reticle = 10, hintY = 980 },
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
		menuIcon = 26,
		menuKey = 11,
		questTitle = 16,
		quest = 14,
		bossName = 20,
		bossPhase = 12,
		titleSub = 19,
		bannerSub = 16,
		ammoName = 12,
		ammoBig = 32,
		ammoSmall = 16,
		fxTime = 10,
		eventName = 13,
		eventWhere = 13,
		eventTime = 15,
		mapMark = 11,
		posseName = 14,
		posseFar = 11,
		posseTime = 11,
		objectiveTime = 17,
		wheelName = 19,
		wheelBlurb = 12,
		wheelCount = 13,
		hint = 13,
		lensKicker = 12,
		lensName = 22,
		lensSub = 13,
	},
	notices = {
		frame = { radius = 40, edge = 10, folds = Vector2.new(250, 172), title = 26 },
		feed = {
			x = 32,
			bottom = 896,
			w = 340,
			row = 64,
			gap = 8,
			most = 3,
			slide = 24,
			radius = 14,
			tile = 52,
			tileRadius = 14,
			inset = 4,
			padLeft = 6,
			padRight = 18,
			gapIn = 12,
			name = 16,
			sub = 13,
			count = 20,
			kind = true,
		},
		toasts = {
			x = 1529,
			y = 408,
			w = 358,
			h = 48,
			gap = 8,
			most = 2,
			slide = 26,
			radius = 14,
			font = 15,
			icon = 22,
			padLeft = 14,
			padRight = 18,
			gapIn = 10,
		},
		xpText = { x = 462, top = 1030, w = 150, font = 16, rise = 14, centred = false },
		purse = nil,
		ask = {
			x = 1529,
			y = 528,
			w = 358,
			h = 150,
			radius = 14,
			padTop = 14,
			padSide = 16,
			head = 56,
			headRadius = 14,
			headGap = 12,
			lineGap = 6,
			label = 12,
			name = 17,
			sub = 13,
			buttonsY = 84,
			buttonH = 44,
			buttonGap = 10,
			buttonText = 13,
			keys = true,
			yesShare = 1.2 / 2.2,
			timerInset = 16,
			timerBottom = 8,
			slide = 30,
		},
		tucked = { size = 22, font = 12, bag = box(1612, 28, 56, 56) }, -- the bag left of the minimap, 12 px off its circle
		event = {
			box = box(620, 112, 680, 88),
			tile = 64,
			inset = 6,
			pad = 10,
			padRight = 20,
			gap = 16,
			lineGap = 7,
			label = 12,
			title = 22,
			sub = 13,
			hint = 13,
		},
		moments = {
			banner = {
				box = box(640, 170, 640, 252),
				pad = 40,
				lineY = 142,
				solid = false,
				kicker = { y = 40, size = 15 },
				title = { y = 70, size = 56 },
				rewards = box(40, 162, 560, 54),
				gap = 12,
				words = true,
				sub = 16,
				stat = { label = 13, value = 18, icon = 18 },
			},
			reward = {
				box = box(600, 150, 720, 318),
				pad = 40,
				lineY = 134,
				solid = false,
				kicker = { y = 40, size = 15 },
				title = { y = 72, size = 42 },
				label = { y = 152, size = 12 },
				rewards = box(40, 176, 640, 100),
				gap = 10,
				words = true,
				tile = { share = 1.7 / 2.7, inset = 10, radius = 14, gap = 12 },
				stat = { label = 13, value = 18, icon = 18 },
			},
			find = {
				box = box(690, 116, 540, 452),
				pad = 40,
				solid = false,
				kicker = { y = 34, size = 15 },
				title = { y = 336, size = 28 },
				stage = { box = box(28, 66, 484, 250), art = box(40, 18, 404, 210), floor = { w = 200, h = 30, bottom = 14 } },
				meta = { y = 376, size = 14 },
				hint = { y = 406, size = 13, key = "Tab" },
				gap = 0,
				words = false,
				stat = { label = 13, value = 18, icon = 18 },
			},
		},
		compact = { box = box(640, 276, 640, 44), fit = true, radius = 14, pad = 20, gap = 12, kicker = 12, title = 18, sub = 14 },
		sell = {
			box = box(660, 222, 600, 636),
			pad = 32, -- the title's and line's margin (the window's own)
			lineY = 72,
			stage = { box = box(28, 96, 544, 270), art = box(56, 26, 432, 200), floor = { w = 300, h = 38, bottom = 18 } },
			words = { x = 0, y = 388, w = 600, name = 26, meta = 14, gap = 10, centred = true },
			stats = box(28, 462, 544, 56),
			most = 3,
			statGap = 10,
			stat = { label = 13, value = 18, icon = 18 },
			buttons = box(28, 552, 544, 56),
			stacked = false,
			yesH = 56,
			yesShare = 1.45 / 2.45,
			buttonGap = 12,
			buttonText = 13,
			keys = true,
		},
		dim = 0.55,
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
		feed = "topLeft",
		ask = "topLeft", -- an invite covers the pick-ups
		event = "top",
		window = "centre",
		minimap = "topLeft",
		posse = "topLeft",
		middle = "centre",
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
		Dodge = { x = 640, y = 120, size = 64 },
		Crouch = { x = 738, y = 214, size = 44 },
		Reload = { x = 614, y = 304, size = 52 },
		Burst = { x = 552, y = 306, size = 48 },
		Sprint = { x = 250, y = 196, size = 44 },
	},
	event = { y = 70, h = 26, icon = 12, gap = 6, padLeft = 8, padRight = 10 },
	minimap = nil,
	-- under Roblox's top-left buttons
	posse = { x = 12, y = 58, size = 30, gap = 10, w = nil, rows = false },
	objective = { pad = 10, head = 8, line = 25, first = 31, step = 30, rows = 1, bar = 2 },
	wheel = { x = 422, y = 186, radius = 96, tile = 44, hub = 84, icon = 22, hubIcon = 18 },
	lens = { x = 422, y = 176, radius = 118, gap = 8, readH = 52, readPad = 12, reticle = 5, hintY = 364 },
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
		eventName = 9,
		eventWhere = 8,
		eventTime = 10,
		mapMark = 9,
		posseName = 10,
		posseFar = 8,
		posseTime = 8,
		objectiveTime = 11,
		wheelName = 11,
		wheelBlurb = 8,
		wheelCount = 8,
		hint = 9,
		lensKicker = 8,
		lensName = 13,
		lensSub = 9,
	},
	notices = {
		frame = { radius = 26, edge = 7, folds = Vector2.new(150, 104), title = 18 },
		-- under the XP gain (to y 70), over the thumbstick (70, 190): an invite takes this spot
		feed = {
			x = 12,
			bottom = 168,
			w = 196,
			row = 44,
			gap = 6,
			most = 2,
			slide = 12,
			radius = 12,
			tile = 36,
			tileRadius = 10,
			inset = 3,
			padLeft = 4,
			padRight = 12,
			gapIn = 8,
			name = 12,
			sub = 10,
			count = 14,
			kind = false,
		},
		toasts = {
			x = 322,
			y = 70,
			w = 200,
			h = 36,
			gap = 6,
			most = 2,
			slide = 6,
			radius = 14,
			font = 12,
			icon = 16,
			padLeft = 10,
			padRight = 14,
			gapIn = 8,
		},
		xpText = { x = 155, top = 56, w = 64, font = 12, rise = 4, centred = true },
		purse = nil,
		ask = {
			x = 12,
			y = 74,
			w = 196,
			h = 109,
			radius = 12,
			padTop = 8,
			padSide = 8,
			head = 36,
			headRadius = 10,
			headGap = 8,
			lineGap = 4,
			label = 9,
			name = 13,
			sub = 0,
			buttonsY = 52,
			buttonH = 44, -- the touch minimum
			buttonGap = 6,
			buttonText = 11,
			keys = false,
			yesShare = 0.5,
			timerInset = 10,
			timerBottom = 5,
			slide = -6, -- from the left, the side it sits on
		},
		tucked = { size = 18, font = 10 },
		event = nil,
		moments = {
			banner = {
				box = box(242, 70, 360, 150),
				pad = 24,
				lineY = 80,
				solid = true,
				kicker = { y = 18, size = 11 },
				title = { y = 36, size = 34 },
				rewards = box(20, 92, 320, 40),
				gap = 8,
				words = false,
				sub = 13,
				stat = { label = 13, value = 18, icon = 18 },
			},
			reward = {
				-- the banner's span: clear of the pick-ups (to x 208), tracker (from 608), zone chip (to y 64)
				box = box(242, 70, 360, 214),
				pad = 28,
				lineY = 84,
				solid = true,
				kicker = { y = 20, size = 11 },
				title = { y = 40, size = 26 },
				rewards = box(24, 100, 312, 92),
				gap = 8,
				words = false,
				tile = { share = 1.6 / 2.6, inset = 8, radius = 12, gap = 8 },
				stat = { label = 13, value = 18, icon = 18 },
			},
			find = {
				box = box(242, 70, 360, 234), -- the banner's span, ending above the hotbar (from y 308)
				pad = 20,
				solid = true,
				kicker = { y = 14, size = 11 },
				title = { y = 158, size = 21 },
				stage = { box = box(16, 32, 328, 118), art = box(24, 6, 280, 106), floor = { w = 124, h = 18, bottom = 8 } },
				meta = { y = 186, size = 12 },
				hint = { y = 205, size = 12 },
				gap = 0,
				words = false,
				stat = { label = 13, value = 18, icon = 18 },
			},
		},
		compact = { box = box(306, 228, 232, 52), fit = false, radius = 12, pad = 12, gap = 7, kicker = 10, title = 14, sub = 11 },
		sell = {
			box = box(142, 22, 560, 346),
			pad = 20,
			lineY = 46,
			stage = { box = box(16, 60, 250, 270), art = box(14, 70, 222, 120), floor = { w = 170, h = 26, bottom = 22 } },
			words = { x = 282, y = 74, w = 262, name = 21, meta = 12, gap = 7, centred = false },
			stats = box(282, 146, 262, 40),
			most = 2,
			statGap = 8,
			stat = { label = 11, value = 18, icon = 16, gap = 5 },
			buttons = box(282, 230, 262, 100),
			stacked = true,
			yesH = 46,
			yesShare = 0.5,
			buttonGap = 10,
			buttonText = 13,
			keys = false,
		},
		dim = 0.55,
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
