--!strict
-- Where the Quests tab's pieces sit in the menu shell's content area (1504x700 on PC,
-- 720x240 on phones) and how big they are: the numbers of the Quests page canvas. The
-- job board's own sizes are here too.

export type Layout = {
	phone: boolean,
	w: number,
	h: number,
	gap: number,
	bar: number, -- the view tabs' height
	tabsW: number,
	tabText: number,
	info: number, -- the line beside the tabs
	list: { w: number, top: number, row: number, name: number, line: number, group: number, foot: number },
	detail: {
		top: number,
		pad: number,
		kind: number,
		title: number,
		about: number,
		aboutLines: number,
		goal: number, -- an objective's row height
		text: number,
		chip: number,
		button: Vector2,
		headings: boolean, -- "OBJECTIVES" and "REWARDS" over their blocks
	},
	daily: { top: number, foot: number, medal: number, title: number, text: number, button: number, about: boolean },
	feats: { top: number, rail: number, card: number, medal: number, name: number, text: number, side: number, cycle: number },
	-- the job board screen: a board of 3x2 posters and the sheet of the one picked
	board: {
		size: Vector2,
		head: number,
		pad: number,
		title: number,
		tag: number,
		name: number,
		text: number,
		sheet: Vector2,
		button: number,
	},
}

local PC: Layout = {
	phone = false,
	w = 1504,
	h = 700,
	gap = 16,
	bar = 52,
	tabsW = 560,
	tabText = 15,
	info = 15,
	list = { w = 560, top = 68, row = 76, name = 17, line = 14, group = 30, foot = 56 },
	detail = {
		top = 68,
		pad = 24,
		kind = 14,
		title = 32,
		about = 16,
		aboutLines = 2,
		goal = 30,
		text = 16,
		chip = 15,
		button = Vector2.new(180, 44),
		headings = true,
	},
	daily = { top = 68, foot = 48, medal = 76, title = 24, text = 15, button = 46, about = true },
	feats = { top = 68, rail = 220, card = 116, medal = 60, name = 18, text = 14, side = 116, cycle = 0 },
	board = {
		size = Vector2.new(1180, 700),
		head = 84,
		pad = 24,
		title = 36,
		tag = 15,
		name = 24,
		text = 16,
		sheet = Vector2.new(580, 500),
		button = 48,
	},
}

local PHONE: Layout = {
	phone = true,
	w = 720,
	h = 240,
	gap = 8,
	bar = 40,
	tabsW = 292,
	tabText = 12,
	info = 12,
	list = { w = 292, top = 46, row = 46, name = 14, line = 11, group = 22, foot = 0 },
	detail = {
		top = 0,
		pad = 12,
		kind = 11,
		title = 19,
		about = 12,
		aboutLines = 2,
		goal = 18,
		text = 12,
		chip = 12,
		button = Vector2.new(116, 34),
		headings = false,
	},
	daily = { top = 46, foot = 0, medal = 0, title = 14, text = 12, button = 34, about = false },
	feats = { top = 46, rail = 0, card = 84, medal = 38, name = 13, text = 11, side = 74, cycle = 132 },
	board = {
		size = Vector2.new(740, 340),
		head = 40,
		pad = 10,
		title = 20,
		tag = 11,
		name = 15,
		text = 12,
		sheet = Vector2.new(500, 320),
		button = 40,
	},
}

return { pc = PC, phone = PHONE }
