--!strict
-- Where the Map page's pieces sit in the menu shell's content area (1504x700 on PC,
-- 720x240 on phones), and how big they are: the numbers of the Map page canvas.

export type Layout = {
	phone: boolean,
	chart: {
		w: number,
		h: number,
		sizes: { number }, -- zoom steps: how wide the whole territory is drawn, px
		start: number, -- the step the page opens on; below it the pins' names hide
		tag: number, -- pin name text
		land: number, -- land and water names text
		control: number, -- the zoom buttons' side
		controlGap: number,
		inset: number, -- the overlays' distance from the window's edges
		north: number,
		scale: boolean, -- the scale bar
	},
	side: {
		x: number,
		w: number,
		h: number,
		head: number, -- the list's heading text
		row: number,
		rowGap: number,
		chip: number,
		name: number,
		kind: number,
		far: number,
		cardReplacesList: boolean,
		card: { pad: number, head: number, title: number, meta: number, line: number, text: number, button: number },
	},
}

local PC: Layout = {
	phone = false,
	chart = {
		w = 1080,
		h = 700,
		sizes = { 700, 1080, 1600, 2400 },
		start = 2,
		tag = 14,
		land = 15,
		control = 44,
		controlGap = 8,
		inset = 12,
		north = 38,
		scale = true,
	},
	side = {
		x = 1096,
		w = 408,
		h = 700,
		head = 19,
		row = 48,
		rowGap = 6,
		chip = 32,
		name = 15,
		kind = 13,
		far = 14,
		cardReplacesList = false,
		card = { pad = 16, head = 40, title = 21, meta = 14, line = 30, text = 15, button = 44 },
	},
}

local PHONE: Layout = {
	phone = true,
	chart = {
		w = 472,
		h = 240,
		sizes = { 472, 900, 1400 },
		start = 2,
		tag = 11,
		land = 11,
		control = 44,
		controlGap = 6,
		inset = 6,
		north = 30,
		scale = false,
	},
	side = {
		x = 480,
		w = 240,
		h = 240,
		head = 14,
		row = 44,
		rowGap = 4,
		chip = 26,
		name = 12,
		kind = 10,
		far = 11,
		cardReplacesList = true,
		card = { pad = 9, head = 44, title = 15, meta = 11, line = 22, text = 12, button = 44 },
	},
}

return { pc = PC, phone = PHONE } :: { [string]: Layout }
