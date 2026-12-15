--!strict
-- Where the trade window's pieces sit, in HudLayout's design pixels (PC drawn at 1920x1080,
-- phones at 844x390 landscape), centred on the screen.

export type Grid = { cols: number, rows: number, tile: number, gap: number, radius: number }

export type Layout = {
	window: Vector2,
	radius: number,
	edge: number,
	folds: Vector2,
	pad: number,
	lineY: number, -- the header band's line
	title: number,
	close: number, -- the menu shell's close button: its side and corner (ScreenController/Shell)
	closeRadius: number,
	offers: {
		y: number,
		h: number,
		gap: number, -- between the two panels, where the swap mark sits
		mark: number,
		inset: number, -- a panel's own padding
		head: number, -- a panel's header row
		grid: Grid,
	},
	bag: { y: number, head: number, h: number, grid: Grid },
	footer: { y: number, h: number, button: Vector2 },
	text: { kicker: number, status: number, info: number, button: number },
}

local PC: Layout = {
	window = Vector2.new(1180, 768),
	radius = 28,
	edge = 6,
	folds = Vector2.new(0.42, 0.62),
	pad = 32,
	lineY = 76,
	title = 30,
	close = 52,
	closeRadius = 14,
	offers = {
		y = 96,
		h = 296,
		gap = 64,
		mark = 30,
		inset = 18,
		head = 30,
		grid = { cols = 4, rows = 2, tile = 104, gap = 12, radius = 14 },
	},
	bag = { y = 416, head = 30, h = 216, grid = { cols = 10, rows = 2, tile = 96, gap = 12, radius = 14 } },
	footer = { y = 684, h = 56, button = Vector2.new(300, 56) },
	text = { kicker = 19, status = 15, info = 17, button = 18 },
}

local PHONE: Layout = {
	window = Vector2.new(816, 374),
	radius = 16,
	edge = 4,
	folds = Vector2.new(0.42, 0.62),
	pad = 14,
	lineY = 48,
	title = 18,
	close = 44,
	closeRadius = 12,
	offers = {
		y = 54,
		h = 132,
		gap = 28,
		mark = 16,
		inset = 8,
		head = 18,
		grid = { cols = 4, rows = 2, tile = 44, gap = 6, radius = 9 },
	},
	bag = { y = 194, head = 16, h = 100, grid = { cols = 15, rows = 2, tile = 44, gap = 6, radius = 9 } },
	footer = { y = 318, h = 44, button = Vector2.new(220, 44) },
	text = { kicker = 13, status = 11, info = 12, button = 14 },
}

return { pc = PC, phone = PHONE } :: { [string]: Layout }
