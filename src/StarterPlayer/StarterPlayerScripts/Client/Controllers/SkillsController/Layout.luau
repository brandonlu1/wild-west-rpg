--!strict
-- Where the Skills page's pieces sit in the menu shell's content area (1504x700 on PC,
-- 720x240 on phones), and how big they are. PC shows every column side by side under a
-- strip with the points and the worn skills; phones show one column, picked from a rail.

export type Box = { x: number, y: number, w: number, h: number }

export type Rows = {
	head: number, -- the column's heading (0: none, the rail names it)
	title: number,
	about: number,
	pad: number, -- inside the column, around the rows
	row: number, -- a stat's row; a skill's is a line taller, as its words wrap
	gap: number, -- between rows
	icon: number, -- a stat's icon disc; a skill's is a little smaller
	indent: number, -- how far a skill's row sits in from its stat's
	name: number, -- text sizes
	line: number,
	button: number, -- the + and - buttons (square)
	learn: number, -- a skill's wide button
	pip: number,
	reset: Vector2?, -- the heading's reset button (phones: under the rail)
}

export type Strip = {
	box: Box,
	big: number, -- the points number
	title: number,
	hint: number,
	slot: number, -- a worn slot (square)
	slotGap: number,
	stacked: boolean, -- phones: points above the slots, in a narrow side column
}

export type Layout = {
	phone: boolean,
	columns: Box, -- where the columns go
	columnGap: number,
	later: number, -- a column with nothing to learn yet is this wide (PC)
	rows: Rows,
	strip: Strip,
	rail: { box: Box, tab: number, gap: number, respec: number }?, -- phones: the column picker
}

local function box(x: number, y: number, w: number, h: number): Box
	return { x = x, y = y, w = w, h = h }
end

local PC: Layout = {
	phone = false,
	columns = box(0, 92, 1504, 608),
	columnGap = 16,
	later = 170,
	rows = {
		head = 74,
		title = 22,
		about = 14,
		pad = 14,
		row = 82,
		gap = 8,
		icon = 50,
		indent = 30,
		name = 19,
		line = 15,
		button = 48,
		learn = 92,
		pip = 8,
		reset = Vector2.new(124, 32),
	},
	strip = {
		box = box(0, 0, 1504, 76),
		big = 44,
		title = 18,
		hint = 14,
		slot = 56,
		slotGap = 10,
		stacked = false,
	},
	rail = nil,
}

local PHONE: Layout = {
	phone = true,
	columns = box(104, 0, 420, 240),
	columnGap = 0,
	later = 420,
	rows = {
		head = 0,
		title = 0,
		about = 0,
		pad = 6,
		row = 50,
		gap = 4,
		icon = 32,
		indent = 22,
		name = 12,
		line = 10,
		button = 40,
		learn = 64,
		pip = 5,
		reset = nil,
	},
	strip = {
		box = box(532, 0, 188, 240),
		big = 26,
		title = 11,
		hint = 10,
		slot = 32,
		slotGap = 7,
		stacked = true,
	},
	rail = { box = box(0, 0, 96, 240), tab = 44, gap = 4, respec = 44 },
}

return { pc = PC, phone = PHONE } :: { [string]: Layout }
