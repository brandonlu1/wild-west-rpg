--!strict
--[[
	DialogueController.Layout: where the talk screen's pieces sit, how big
	their words are, how long each step takes and how the plates look in each
	state, from the approved talk screen (user, 2026-12-14; the canvas's
	numbers are in fantasy-menu-shell scripts/screen_dialogue.py). Boxes are
	in the HUD canvas's design pixels (Ui.HudLayout: PC 1920x1080, phones
	844x390 landscape). Each piece is pinned to the screen anchor named in
	View, so it keeps to its edge on any screen shape.

	Text sizes are written as the canvas's CSS px and turned into Roblox
	TextSize, a font's whole line height, by words() and heading(), sized so
	capitals stand as tall as the canvas's. The canvas's words are Inter,
	drawn in the UI's Builder Sans (Core.F.body and its weights) as every
	other screen's are (user, 2026-12-14). Its headings are Cinzel, which
	Roblox lacks: Libre Baskerville Bold (Core.F.heading) stands in.
]]

local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local Pools = require(UiFolder.Glass.Pools)

local C = Core.C

export type Box = { x: number, y: number, w: number, h: number }
export type HeadingLetters = "capitals" | "smallCaps"
export type Choices = { x: number, w: number, h: number, gap: number, bottom: number, head: number, slide: number }
export type Text = {
	say: number,
	sayLine: number, -- the line's pitch in px (the canvas's line-height)
	role: number,
	name: number,
	platePad: number,
	next: number,
	choice: number,
	choiceLine: number, -- an answer's line pitch in px
	choiceLeft: number,
	choiceHead: number,
	kind: number,
	tag: number,
	tagHeight: number, -- the kind's tag box
	tagPad: number,
	quest: number,
	about: number,
	aboutLine: number,
	goal: number,
	reward: number,
	rewardIcon: number,
	rewardHeight: number,
	button: number,
	buttonHeight: number,
	cardPad: number,
	cardGap: number,
	stamp: number,
	bannerKind: number,
	bannerName: number,
	bannerSub: number,
	bannerGap: number,
	pillTalk: number,
	pillName: number,
	markGlyph: number,
	bubbleRadius: number,
}
export type Layout = {
	name: string,
	keycaps: boolean, -- key caps on the buttons (none on phones)
	pill: Vector2, -- the Talk prompt over a head
	pillLead: { cap: number, capFont: number, icon: number, words: number }, -- its key cap or talk icon, and where its words start
	marker: number, -- the ! or ? diamond's side
	markAbove: number, -- px from the Talk pill's top up to the diamond's middle
	bubble: Box,
	say: { left: number, top: number, right: number }, -- the line's inset in the bubble
	plate: { x: number, y: number, h: number }, -- the name plate over the bubble's corner
	next: Box,
	leave: Box,
	choices: Choices, -- bottom: of the last answer; head: gap above the first; slide: px they come in from
	quest: Box,
	questAbout: boolean, -- the quest's description; the phone's card leaves it to the line
	banner: Box,
	rise: number, -- how far the bubble rises as it comes in
	cap: { size: number, font: number },
	icons: { twinkle: number, chevron: number, cross: number, star: number }, -- their boxes' sides
	text: Text,
}

local function box(x: number, y: number, w: number, h: number): Box
	return { x = x, y = y, w = w, h = h }
end

-- TextSize per canvas px, so capitals stand as tall (2026-12-14): the canvas's Inter capitals are
-- 0.73 of a px in Chrome, Builder Sans's 0.556 of a TextSize (its font file: 0.70 of a 1.26
-- line); Libre Baskerville Bold's match Cinzel 700's at 1.11 (measured in Studio).
local CANVAS_CAP = 0.73
local BUILDER_SANS_CAP = 0.556
local WORDS_SIZE = CANVAS_CAP / BUILDER_SANS_CAP
local HEADING_SIZE = 1.11
-- Spacing (em of TextSize) that gives the canvas's word widths, measured against Chrome
-- (2026-12-14): Libre's capitals run a few % wider than Cinzel's, more at small sizes, while
-- Glass's small capitals (capitals at 0.8) run about a tenth narrower than Cinzel's lowercase.
local HEADING_WIDEN: { [HeadingLetters]: number } = { capitals = -0.04, smallCaps = 0.03 }

local function words(px: number): number
	return math.round(px * WORDS_SIZE)
end

local function heading(px: number): number
	return math.round(px * HEADING_SIZE)
end

local Layout = {}

Layout.PC = table.freeze({
	name = "pc",
	keycaps = true,
	pill = Vector2.new(236, 58),
	pillLead = { cap = 28, capFont = 16, icon = 22, words = 52 },
	marker = 34,
	markAbove = 28,
	bubble = box(380, 822, 1160, 212),
	say = { left = 56, top = 54, right = 56 },
	plate = { x = 412, y = 788, h = 64 },
	next = box(1340, 962, 176, 54),
	leave = box(1836, 32, 52, 52),
	choices = { x = 1296, w = 560, h = 62, gap = 12, bottom = 796, head = 40, slide = 28 },
	quest = box(1256, 398, 600, 398),
	questAbout = true,
	banner = box(700, 40, 520, 100),
	rise = 18,
	cap = { size = 26, font = 15 },
	icons = { twinkle = 18, chevron = 20, cross = 24, star = 12 },
	text = {
		say = words(28),
		sayLine = 42,
		role = words(12),
		name = heading(26),
		platePad = 26,
		next = heading(17),
		choice = words(21),
		choiceLine = 26.25,
		choiceLeft = 56,
		choiceHead = heading(14),
		kind = words(13),
		tag = words(11),
		tagHeight = 22,
		tagPad = 8,
		quest = heading(38),
		about = words(18),
		aboutLine = 27,
		goal = words(17),
		reward = words(15),
		rewardIcon = 18,
		rewardHeight = 38,
		button = heading(18),
		buttonHeight = 58,
		cardPad = 30,
		cardGap = 14,
		stamp = heading(34),
		bannerKind = words(12),
		bannerName = heading(30),
		bannerSub = words(14),
		bannerGap = 8,
		pillTalk = heading(16),
		pillName = words(13),
		markGlyph = words(20),
		bubbleRadius = 30,
	},
} :: Layout)

Layout.PHONE = table.freeze({
	name = "phone",
	keycaps = false,
	pill = Vector2.new(156, 44),
	pillLead = { cap = 0, capFont = 0, icon = 22, words = 44 },
	marker = 24,
	markAbove = 20,
	bubble = box(64, 262, 716, 118),
	say = { left = 20, top = 34, right = 136 },
	plate = { x = 84, y = 244, h = 38 },
	next = box(664, 326, 104, 44),
	leave = box(753, 8, 44, 44),
	choices = { x = 489, w = 308, h = 44, gap = 8, bottom = 246, head = 22, slide = 16 },
	quest = box(445, 70, 352, 176),
	questAbout = false,
	banner = box(247, 8, 350, 58),
	rise = 10,
	cap = { size = 0, font = 0 },
	icons = { twinkle = 12, chevron = 15, cross = 20, star = 9 },
	text = {
		say = words(15),
		sayLine = 22.5,
		role = words(9),
		name = heading(15),
		platePad = 14,
		next = heading(12),
		choice = words(13),
		choiceLine = 16.25,
		choiceLeft = 16,
		choiceHead = heading(10),
		kind = words(10),
		tag = words(9),
		tagHeight = 18,
		tagPad = 6,
		quest = heading(20),
		about = words(11),
		aboutLine = 16.5,
		goal = words(11),
		reward = words(10),
		rewardIcon = 12,
		rewardHeight = 22,
		button = heading(12),
		buttonHeight = 44,
		cardPad = 12,
		cardGap = 6,
		stamp = heading(18),
		bannerKind = words(9),
		bannerName = heading(17),
		bannerSub = words(10),
		bannerGap = 4,
		pillTalk = heading(12),
		pillName = words(10),
		markGlyph = words(13),
		bubbleRadius = 18,
	},
} :: Layout)

-- Seconds, from the canvas.
Layout.TIMES = table.freeze({
	enter = 0.8, -- the camera's move in
	leave = 0.6, -- and back: quicker than arriving
	bubbleIn = 0.26,
	choiceIn = 0.22,
	choiceStagger = 0.07,
	cardIn = 0.3,
	pickLock = 0.25, -- a key still held from the last line can't pick an answer
	stampIn = 0.22,
	acceptHold = 1.1, -- the ACCEPTED stamp shows before the townsperson answers
	banner = 2.8,
	bannerFade = 0.3,
	uiOut = 0.18,
	turn = 0.35, -- the townsperson turns to face you
	openGuard = 0.3, -- the talk key's own press can't also skip the first line
})

-- The canvas's px per TextSize (see the header), for its em-based sizes.
Layout.EM = table.freeze({ words = 1 / WORDS_SIZE, heading = 1 / HEADING_SIZE })

-- The canvas's letter-spacing (em of its px) as Core.styled's tracking (em of TextSize). Glass
-- spaces Builder Sans by a guessed space width, as on every screen (the TODO in Glass Core).
function Layout.wordsTracking(css: number): number
	return css / WORDS_SIZE
end

-- `letters` says what the heading words hold: capitals only (NEXT) or names drawn with small
-- capitals (Sheriff Hale), which need opposite corrections.
function Layout.headingTracking(css: number, letters: HeadingLetters): number
	return css / HEADING_SIZE + HEADING_WIDEN[letters]
end

-- The canvas's line box for words of TextSize `size` (its line-height `lineHeight` em): labels
-- this tall keep the canvas's rhythm, their letters reaching past as CSS lets them.
function Layout.lineBox(size: number, em: number, lineHeight: number?): number
	return math.round(size * em * (lineHeight or 1))
end

-- Gives top-aligned wrapping words (TextSize already set) the canvas's line-height `pitch` px.
-- CSS puts half of each line's leading above it and half below; Roblox starts the first line at
-- the top and ends the box at the last line's foot, so half the leading pads each end.
function Layout.lineHeight(label: TextLabel, pitch: number)
	label.LineHeight = pitch / label.TextSize
	-- UDim offsets are whole px: the top takes half the leading rounded and the bottom the rest,
	-- so the box still grows by the whole leading.
	local leading = math.round(pitch - label.TextSize)
	local top = math.round(leading / 2)
	local pad = Instance.new("UIPadding")
	pad.Name = "Leading"
	pad.PaddingTop = UDim.new(0, top)
	pad.PaddingBottom = UDim.new(0, leading - top)
	pad.Parent = label
end

Layout.STAMP_SCALE = 1.4 -- the stamp lands from this size
Layout.READY_PULSE = 1.8 -- seconds between NEXT's breaths once the line is typed
Layout.WAIT_ALPHA = 0.45 -- NEXT while the line still types

Layout.LABELS = table.freeze({
	talk = "TALK",
	next = "NEXT",
	goodbye = "GOODBYE",
	answers = "YOUR ANSWER",
	newQuest = "NEW QUEST",
	accept = "ACCEPT",
	reject = "REJECT",
	stamp = "ACCEPTED",
	accepted = "QUEST ACCEPTED",
	tracked = "Now tracked in your Quests",
})

-- How the talk screen's plates look in their states (the canvas's .dnx, .dch, .dqo, .dbn, .dtp).
Layout.LOOKS = table.freeze({
	-- A button under the pointer: only its rim turns gold.
	hover = Core.lookFrom("idle", { rim = C.goldRim, rimA = 1 }),
	-- NEXT once its line is typed: a gold rim, and its breath is its glow.
	ready = Core.lookFrom("idle", { rim = C.goldRim, rimA = 1, glowA = 0 }),
	prompt = Core.lookFrom("idle", { rim = C.goldRim, rimA = 1, glow = C.gold, glowA = 0.4 }),
	card = Core.lookFrom("idle", {
		rim = C.goldRim,
		rimA = 0.72,
		glow = C.gold,
		glowA = 0.24,
		pools = { Pools.radial("topLeft", Vector2.new(0.9, 0.6), 0.7, 0.16, C.gold), Core.POOL.toneLow },
	}),
	banner = Core.lookFrom("idle", { rim = C.goldRim, rimA = 1, glow = C.gold, glowA = 0.34 }),
})

-- A quest's kind (Tables.Quests) as the card's tag.
Layout.TAGS = table.freeze({ Story = "STORY", Side = "SIDE", ["Daily job"] = "JOB", Job = "JOB" })

function Layout.current(): Layout
	return if HudLayout.isPhone() then Layout.PHONE else Layout.PC
end

return Layout
