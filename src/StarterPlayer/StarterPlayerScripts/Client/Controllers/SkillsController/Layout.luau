--!strict
-- Where the Skills page's pieces sit in the menu shell's content area (1504x700 on PC,
-- 720x240 on phones), and how big they are: the numbers of the page "Skills tab layout".
-- PC shows every column standing up; phones show one column lying on its side.

export type Box = { x: number, y: number, w: number, h: number }

export type Trees = {
	box: Box, -- where the columns go
	upright: boolean, -- climb upward (PC) or to the right (phones)
	columns: number, -- side by side; phones show one, picked from the rail
	gap: number,
	head: number, -- the column's heading strip (0: none)
	title: number,
	about: number,
	first: number, -- the first stat's centre, from the climb's start
	step: number, -- between one stat and the next
	lane: number, -- a branch's distance off the trunk
	lift: number, -- how far up the climb a branch sits from its stat
	stat: number, -- node sizes
	skill: number,
	hit: number, -- the smallest tap target
	label: number,
	pip: number,
}

export type Side = {
	box: Box,
	points: number, -- the points strip's height
	big: number, -- the points number's text
	small: number,
	card: { pad: number, title: number, meta: number, text: number, status: number, button: number, gap: number },
	worn: { y: number, slot: number, gap: number, names: boolean },
	respec: Box?, -- PC: under the slots; phones put it under the rail
}

export type Layout = {
	phone: boolean,
	trees: Trees,
	side: Side,
	rail: { box: Box, tab: number, gap: number, respec: number }?, -- phones: the column picker
}

local function box(x: number, y: number, w: number, h: number): Box
	return { x = x, y = y, w = w, h = h }
end

local PC: Layout = {
	phone = false,
	trees = {
		box = box(0, 0, 1080, 700),
		upright = true,
		columns = 4,
		gap = 16,
		head = 84,
		title = 22,
		about = 13,
		first = 104,
		step = 150,
		lane = 78,
		lift = 62,
		stat = 68,
		skill = 60,
		hit = 68,
		label = 14,
		pip = 7,
	},
	side = {
		box = box(1096, 0, 408, 700),
		points = 76,
		big = 40,
		small = 13,
		card = { pad = 18, title = 24, meta = 14, text = 16, status = 14, button = 44, gap = 10 },
		worn = { y = 532, slot = 72, gap = 12, names = true },
		respec = box(0, 656, 408, 44),
	},
	rail = nil,
}

local PHONE: Layout = {
	phone = true,
	trees = {
		box = box(104, 0, 360, 240),
		upright = false,
		columns = 1,
		gap = 0,
		head = 0,
		title = 0,
		about = 0,
		first = 54,
		step = 112,
		lane = 64,
		lift = 40,
		stat = 46,
		skill = 40,
		hit = 44,
		label = 10,
		pip = 5,
	},
	side = {
		box = box(472, 0, 248, 240),
		points = 22,
		big = 16,
		small = 10,
		card = { pad = 9, title = 16, meta = 11, text = 12, status = 11, button = 44, gap = 4 },
		worn = { y = 196, slot = 44, gap = 7, names = false },
		respec = nil,
	},
	rail = { box = box(0, 0, 96, 240), tab = 44, gap = 4, respec = 44 },
}

return { pc = PC, phone = PHONE } :: { [string]: Layout }
