--!strict
-- Where the Skills page's pieces sit in the menu shell's content area (1504x700 on PC,
-- 720x240 on phones), and how big they are. Both show one tree at a time: PC picks it
-- from a bar of tabs under the strip with the points and worn skills; phones from a rail
-- down the left, with the points and worn skills down the right.

export type Box = { x: number, y: number, w: number, h: number }

export type Rows = {
	stacked: boolean, -- phones: the rank track sits under the words, not beside them
	height: number, -- a row
	gap: number, -- between rows
	pad: number, -- inside the panel, around the rows
	head: number, -- the panel's heading (0: none)
	about: number, -- the heading's text sizes
	hint: number,
	icon: number, -- the stat's disc
	name: number, -- text sizes
	line: number,
	text: number, -- the words' width beside the disc (PC; phones use what the button leaves)
	button: number, -- the + and - buttons (square)
	rankWidth: number, -- one rank's length on the rank bar
	bar: number, -- the rank bar's height (the HUD's health tube, split by notches)
	barGap: number, -- between a bar and the skill on it
	chip: Vector2, -- the skill on the track
	chipIcon: number,
	chipName: number,
	chipText: number, -- the skill's words under its name (0: none)
	tag: number,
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

export type Tabs = {
	box: Box,
	vertical: boolean, -- phones: a rail down the left
	gap: number,
	tab: number, -- a vertical tab's height (a horizontal one shares the width)
	respec: number, -- phones: the reset under the rail (0: in the panel's heading instead)
}

export type Layout = {
	phone: boolean,
	list: Box, -- where the shown tree's panel goes
	rows: Rows,
	strip: Strip,
	tabs: Tabs,
}

local function box(x: number, y: number, w: number, h: number): Box
	return { x = x, y = y, w = w, h = h }
end

local PC: Layout = {
	phone = false,
	list = box(0, 172, 1504, 528),
	rows = {
		stacked = false,
		height = 96,
		gap = 12,
		pad = 18,
		head = 58,
		about = 18,
		hint = 14,
		icon = 60,
		name = 20,
		line = 15,
		text = 300,
		button = 52,
		rankWidth = 104,
		bar = 18,
		barGap = 12,
		chip = Vector2.new(360, 64),
		chipIcon = 40,
		chipName = 15,
		chipText = 12,
		tag = 11,
		reset = Vector2.new(150, 34),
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
	tabs = { box = box(0, 92, 1504, 64), vertical = false, gap = 12, tab = 64, respec = 0 },
}

local PHONE: Layout = {
	phone = true,
	list = box(104, 0, 420, 240),
	rows = {
		stacked = true,
		height = 70,
		gap = 4,
		pad = 6,
		head = 0,
		about = 0,
		hint = 0,
		icon = 30,
		name = 12,
		line = 10,
		text = 0,
		button = 38,
		rankWidth = 30,
		bar = 10,
		barGap = 5,
		chip = Vector2.new(150, 24),
		chipIcon = 18,
		chipName = 11,
		chipText = 0,
		tag = 8,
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
	tabs = { box = box(0, 0, 96, 240), vertical = true, gap = 4, tab = 44, respec = 44 },
}

return { pc = PC, phone = PHONE } :: { [string]: Layout }
