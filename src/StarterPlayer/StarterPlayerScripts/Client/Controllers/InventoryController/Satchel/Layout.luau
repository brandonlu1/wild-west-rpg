--!strict
-- Where the inventory page's pieces sit in the menu shell's content area (1504x700 on PC,
-- 720x240 on phones): the numbers of the inventory page canvas.

export type Box = { x: number, y: number, w: number, h: number }

export type Layout = {
	toolbar: { h: number, search: Box, sort: Box, filter: Box, test: Box?, chip: Box, sortLabel: boolean, bagName: boolean },
	grid: { box: Box, cols: number, cell: number, gap: number, radius: number },
	doll: {
		x: number,
		slot: number,
		radius: number,
		top: number,
		step: number,
		leftX: number, -- from the doll's left edge
		rightX: number,
		names: boolean, -- the slot's name under it
		avatar: Box, -- from the doll's top-left
		turns: { y: number, size: number }?, -- the turn buttons; phones only drag
		stats: Box,
		level: boolean,
	},
	card: { beside: boolean, box: Box, title: number, text: number, row: number, button: number, perLine: number },
}

local function box(x: number, y: number, w: number, h: number): Box
	return { x = x, y = y, w = w, h = h }
end

local PC: Layout = {
	toolbar = {
		h = 52,
		search = box(0, 0, 300, 52),
		sort = box(310, 0, 104, 52),
		filter = box(424, 0, 130, 52),
		test = box(564, 0, 104, 52),
		chip = box(680, 0, 236, 52),
		sortLabel = true,
		bagName = true,
	},
	grid = { box = box(0, 68, 916, 632), cols = 8, cell = 104, gap = 12, radius = 14 },
	doll = {
		x = 944,
		slot = 88,
		radius = 14,
		top = 24,
		step = 116,
		leftX = 16,
		rightX = 456,
		names = true,
		avatar = box(112, 16, 336, 550),
		turns = { y = 576, size = 44 },
		stats = box(16, 640, 528, 60),
		level = true,
	},
	card = { beside = true, box = box(0, 68, 320, 0), title = 20, text = 14, row = 30, button = 44, perLine = 3 },
}

local PHONE: Layout = {
	toolbar = {
		h = 44,
		search = box(0, 0, 236, 44),
		sort = box(242, 0, 48, 44),
		filter = box(0, 0, 0, 0), -- the filter shows over the search box instead
		chip = box(296, 0, 132, 44),
		sortLabel = false,
		bagName = false,
	},
	grid = { box = box(0, 50, 428, 190), cols = 7, cell = 56, gap = 6, radius = 9 },
	doll = {
		x = 442,
		slot = 44,
		radius = 9,
		top = 0,
		step = 49,
		leftX = 6,
		rightX = 228,
		names = false,
		avatar = box(56, 0, 166, 208),
		stats = box(56, 210, 166, 30),
		level = false,
	},
	card = { beside = false, box = box(442, 0, 278, 240), title = 14, text = 11, row = 17, button = 44, perLine = 2 },
}

return { pc = PC, phone = PHONE } :: { [string]: Layout }
