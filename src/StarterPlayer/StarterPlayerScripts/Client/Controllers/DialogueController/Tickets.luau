--!strict
--[[
	DialogueController.Tickets: a station's ticket window as a talk with its
	clerk (the approved train mock, tools/vfx/out/train-mock/screen_train.py,
	built on the shop counter's layout). The talk screen's camera, bubble and
	name plate stay; this adds:
	  the list    a DEPARTURES tab, the purse chip and a scroll list of glass
	              rows: where to, when it leaves (a countdown), the ticket
	  the pick    the line drawn from here to there on the bubble's left; the
	              stop's name over the clerk's line and its facts (leaves in,
	              ride time) under it
	  the buttons RIDE $5 in gold over SKIP TRIP $15 in glass, at the bubble's
	              right; a fare the purse can't cover says $X SHORT
	The server's World/Railway decides each sale; RIDE boards the next
	departure and SKIP TRIP fades straight to the far platform. Either way
	the talk ends (hooks.boarded) and the TrainRide controller takes over.

	It has the shop Counter's shape (Counter.Counter), so the talk drives
	either the same way:
	  Tickets.new(groups, layout, hooks) -> Counter
	  c.open(data, at)  c.update(data)  c.close()  c.move(step)
	  c.press()   the advance key: RIDE      c.step(now, alpha)
	  c.tab, c.back, c.refreshBag: nothing here
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local ClockWords = require(ReplicatedStorage.Shared.Util.ClockWords)
local Railway = require(ReplicatedStorage.Shared.Railway)
local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local Buttons = require(UiFolder.Glass.Buttons)
local Counter = require(script.Parent.Counter)
local Fade = require(script.Parent.Fade)
local Layout = require(script.Parent.Layout)
local Screen = require(script.Parent.Screen)

local C = Core.C
local F = Core.F
local ART = Core.Art.plate

export type Hooks = {
	say: (line: string) -> (),
	request: (intent: string, payload: { [string]: any }, done: (ok: boolean, err: string?) -> ()) -> (),
	boarded: () -> (), -- a ticket or a skip is bought: the talk ends, the ride begins
}

type Box = Layout.Box
type Look = {
	list: Box,
	head: number,
	tab: Vector2,
	chip: number,
	chipIcon: number,
	rowHeight: number,
	rowGap: number,
	thumb: number,
	rowName: number,
	rowNote: number,
	rowPrice: number,
	tabWords: number,
	chipWords: number,
	name: { x: number, y: number, h: number },
	nameSize: number,
	tag: number,
	facts: { x: number, y: number, h: number },
	factWords: number,
	factGap: number,
	route: Box, -- the line's drawing, where a shop shows the item
	stopLabel: number,
	dot: number,
	button: Box, -- SKIP TRIP; RIDE stands over it
	buttonGap: number,
	buttonWords: number,
}

local box = function(x: number, y: number, w: number, h: number): Box
	return { x = x, y = y, w = w, h = h }
end

-- The shop counter's numbers, with the mock's route drawing in the item's place.
local LOOKS: { pc: Look, phone: Look } = {
	pc = {
		list = box(1296, 96, 560, 700),
		head = 50,
		tab = Vector2.new(150, 50),
		chip = 37,
		chipIcon = 20,
		rowHeight = 92,
		rowGap = 10,
		thumb = 70,
		rowName = Layout.words(20),
		rowNote = Layout.words(14),
		rowPrice = Layout.words(20),
		tabWords = Layout.heading(15),
		chipWords = Layout.words(16),
		name = { x = 680, y = 860, h = 32 },
		nameSize = Layout.heading(24),
		tag = Layout.words(13),
		facts = { x = 680, y = 986, h = 22 },
		factWords = Layout.words(15),
		factGap = 24,
		route = box(406, 920, 240, 24),
		stopLabel = Layout.words(13),
		dot = 14,
		button = box(1236, 952, 280, 62),
		buttonGap = 12,
		buttonWords = Layout.heading(18),
	},
	phone = {
		list = box(489, 52, 308, 202),
		head = 40,
		tab = Vector2.new(110, 40),
		chip = 28,
		chipIcon = 14,
		rowHeight = 52,
		rowGap = 6,
		thumb = 40,
		rowName = Layout.words(13),
		rowNote = Layout.words(10),
		rowPrice = Layout.words(13),
		tabWords = Layout.heading(12),
		chipWords = Layout.words(11),
		name = { x = 214, y = 276, h = 20 },
		nameSize = Layout.heading(14),
		tag = Layout.words(9),
		facts = { x = 214, y = 352, h = 16 },
		factWords = Layout.words(11),
		factGap = 14,
		route = box(74, 318, 118, 16),
		stopLabel = Layout.words(9),
		dot = 10,
		button = box(600, 326, 168, 44),
		buttonGap = 6,
		buttonWords = Layout.heading(12),
	},
}

local LINES = {
	pick = "Next one to %s leaves in %s. Ride her along for %s, or pay %s and you're there before the whistle.",
	short = "That's %s for the seat, friend. You're %s short.",
	boarded = "All aboard. Find yourself a seat.",
	skipped = "Express it is. Mind the step.",
}
-- The server's refusals (World/Railway), in the clerk's words.
local REFUSALS: { [string]: string } = {
	["not at the window"] = "You've stepped away from the window.",
	["not from here"] = "That train doesn't leave from here.",
	riding = "You're already on board.",
	["no character"] = "Hold on, where'd you get to?",
	seated = "Stand up first, friend.",
	["not enough"] = "You're short on dollars for that one.",
	["not loaded"] = "Hold on, your things are still coming in.",
	timeout = "Sorry, didn't catch that. Say again?",
}
local LABELS = { tab = "DEPARTURES", ride = "RIDE  %s", skip = "SKIP TRIP  %s", short = "%s SHORT" }
local ROW_RADIUS = 14
local ROW_EDGE = 4
local CHIP_RADIUS = 10
local CHIP_GLASS = 0.62
local CHIP_RIM = 0.32
local TAB_RADIUS = 12
local BUTTON_RADIUS = 14
local BAR = 4
local LINE_THICK = 2
local TAB_TRACKING = Layout.headingTracking(0.16, "capitals")
local TAG_TRACKING = Layout.wordsTracking(0.16)
local NAME_TRACKING = Layout.headingTracking(0.03, "smallCaps")
local BUTTON_TRACKING = Layout.headingTracking(0.14, "capitals")
local BAD = Color3.fromHex("ff8c7a")
local DARK_DOT = Color3.fromHex("1b1c20")
local TAB_GOLD = Core.stops({ { 0, "fff0c4" }, { 0.45, "f2d07c" }, { 1, "c99a45" } })
local PICKED = Core.lookFrom("idle", { rim = C.goldRim, rimA = 1, glow = C.gold, glowA = 0.32 })

type Row = { route: string, to: string, name: string, leavesAt: number, ride: number, ticket: number, skip: number }
type Built = { root: GuiObject, note: Core.Text, setPicked: (on: boolean) -> () }

local Tickets = {}

local function money(n: number): string
	return `${math.floor(n)}`
end

local function rowsOf(data: any): { Row }
	local rows: { Row } = {}
	for _, entry in if type(data.departures) == "table" then data.departures else {} do
		if type(entry) == "table" and type(entry.route) == "string" and Railway.route(entry.route) then
			table.insert(rows, {
				route = entry.route,
				to = entry.to,
				name = entry.toName,
				leavesAt = entry.leavesAt,
				ride = entry.rideSeconds,
				ticket = entry.ticket,
				skip = entry.skip,
			})
		end
	end
	return rows
end

-- Seconds till `row` leaves; the timetable moves on once it has gone (the server sells the next).
local function waitFor(row: Row, now: number): number
	return if row.leavesAt > now then row.leavesAt - now else Railway.leavesAt(now) - now
end

function Tickets.new(groups: Screen.Groups, layout: Layout.Layout, hooks: Hooks): Counter.Counter
	local phone = layout.name == "phone"
	local look = if phone then LOOKS.phone else LOOKS.pc
	local list = look.list

	local side = Core.frame(groups.bottomRight, "Tickets", 6)
	side.Size = UDim2.fromScale(1, 1)
	local low = Core.frame(groups.bottom, "Tickets", 6)
	low.Size = UDim2.fromScale(1, 1)

	-- The tab and the purse ------------------------------------------------------------

	local head = Core.frame(side, "Head", 2)
	Core.place(head, list.x, list.y, list.w, look.head)
	local tab = Core.frame(head, "Departures", 2)
	Core.place(tab, 0, 0, look.tab.X, look.tab.Y)
	local tabFill = Core.slice(tab, ART, "fill", TAB_RADIUS, C.white, 0, 2)
	Core.gradient(tabFill, TAB_GOLD, nil, 90)
	Core.slice(tab, ART, "rim", TAB_RADIUS, C.goldRim, Core.rimTransparency(1, TAB_RADIUS / ART.big, 1), 3)
	local tabWords = Core.text(tab, "Words", { font = F.heading, size = look.tabWords, colour = Buttons.INK, tracking = TAB_TRACKING, z = 4 })
	tabWords.label.Size = UDim2.fromScale(1, 1)
	tabWords.set(LABELS.tab)

	local purse = Core.frame(head, "Purse", 2)
	purse.AnchorPoint = Vector2.new(1, 0.5)
	purse.Position = UDim2.new(1, 0, 0.5, 0)
	purse.AutomaticSize = Enum.AutomaticSize.X
	purse.Size = UDim2.fromOffset(0, look.chip)
	Core.slice(purse, ART, "fill", CHIP_RADIUS, C.glass, 1 - CHIP_GLASS, 1)
	Core.slice(purse, ART, "rim", CHIP_RADIUS, C.silver, Core.rimTransparency(CHIP_RIM, CHIP_RADIUS / ART.big, 1), 1)
	local inside = Core.frame(purse, "Inside", 2)
	inside.AutomaticSize = Enum.AutomaticSize.X
	inside.Size = UDim2.fromScale(0, 1)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, math.round(look.chipWords * 0.7))
	pad.PaddingRight = UDim.new(0, math.round(look.chipWords * 0.7))
	pad.Parent = inside
	local chipRow = Instance.new("UIListLayout")
	chipRow.FillDirection = Enum.FillDirection.Horizontal
	chipRow.VerticalAlignment = Enum.VerticalAlignment.Center
	chipRow.SortOrder = Enum.SortOrder.LayoutOrder
	chipRow.Padding = UDim.new(0, 6)
	chipRow.Parent = inside
	local coin = Core.icon(inside, "coin", look.chipIcon, C.gold, 3)
	coin.AnchorPoint = Vector2.zero
	coin.LayoutOrder = 1
	local purseWords = Core.text(inside, "Words", { font = F.bold, size = look.chipWords, colour = C.goldHi, z = 3 })
	purseWords.label.AutomaticSize = Enum.AutomaticSize.X
	purseWords.label.Size = UDim2.fromScale(0, 1)
	purseWords.label.LayoutOrder = 2

	-- The list -------------------------------------------------------------------------------

	local scroller = Instance.new("ScrollingFrame")
	scroller.Name = "List"
	scroller.BackgroundTransparency = 1
	scroller.BorderSizePixel = 0
	scroller.ScrollingDirection = Enum.ScrollingDirection.Y
	scroller.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroller.CanvasSize = UDim2.new()
	scroller.ScrollBarThickness = BAR
	scroller.ScrollBarImageColor3 = C.gold
	scroller.Selectable = false
	scroller.ZIndex = 2
	local listTop = list.y + look.head + 8
	Core.place(scroller, list.x, listTop, list.w, list.y + list.h - listTop)
	scroller.Parent = side
	local rowList = Instance.new("UIListLayout")
	rowList.SortOrder = Enum.SortOrder.LayoutOrder
	rowList.Padding = UDim.new(0, look.rowGap)
	rowList.Parent = scroller
	local rowPad = Instance.new("UIPadding")
	rowPad.PaddingTop = UDim.new(0, 2)
	rowPad.PaddingBottom = UDim.new(0, 2)
	rowPad.PaddingLeft = UDim.new(0, 2)
	rowPad.Parent = scroller

	-- The pick, round the bubble --------------------------------------------------------------

	local routeBox = Core.frame(low, "Route", 3)
	Core.place(routeBox, look.route.x, look.route.y, look.route.w, look.route.h)

	local nameRow = Core.frame(low, "Name", 3)
	Core.place(nameRow, look.name.x, look.name.y, 520, look.name.h)
	local nameList = Instance.new("UIListLayout")
	nameList.FillDirection = Enum.FillDirection.Horizontal
	nameList.VerticalAlignment = Enum.VerticalAlignment.Bottom
	nameList.SortOrder = Enum.SortOrder.LayoutOrder
	nameList.Padding = UDim.new(0, math.round(look.nameSize * 0.6))
	nameList.Parent = nameRow
	local stopName = Core.text(nameRow, "Stop", {
		font = F.heading,
		size = look.nameSize,
		colour = C.silverHi,
		tracking = NAME_TRACKING,
		caps = true,
		alignY = Enum.TextYAlignment.Bottom,
		shadow = 0.6,
		z = 3,
	})
	stopName.label.AutomaticSize = Enum.AutomaticSize.X
	stopName.label.Size = UDim2.fromScale(0, 1)
	stopName.label.LayoutOrder = 1
	local stopTag = Core.text(nameRow, "Tag", {
		font = F.bold,
		size = look.tag,
		colour = C.gold,
		tracking = TAG_TRACKING,
		alignY = Enum.TextYAlignment.Bottom,
		z = 3,
	})
	stopTag.label.AutomaticSize = Enum.AutomaticSize.X
	stopTag.label.Size = UDim2.new(0, 0, 1, -math.round(look.nameSize * 0.12))
	stopTag.label.LayoutOrder = 2
	stopTag.set("MAIN LINE")

	local facts = Core.frame(low, "Facts", 3)
	Core.place(facts, look.facts.x, look.facts.y, look.button.x - look.facts.x - 16, look.facts.h)
	local factList = Instance.new("UIListLayout")
	factList.FillDirection = Enum.FillDirection.Horizontal
	factList.VerticalAlignment = Enum.VerticalAlignment.Center
	factList.SortOrder = Enum.SortOrder.LayoutOrder
	factList.Padding = UDim.new(0, look.factGap)
	factList.Parent = facts
	-- A fact: its name, then its value; returns the value's text.
	local function fact(name: string, order: number): Core.Text
		local f = Core.frame(facts, name, 3)
		f.AutomaticSize = Enum.AutomaticSize.X
		f.Size = UDim2.fromScale(0, 1)
		f.LayoutOrder = order
		local l = Instance.new("UIListLayout")
		l.FillDirection = Enum.FillDirection.Horizontal
		l.VerticalAlignment = Enum.VerticalAlignment.Center
		l.SortOrder = Enum.SortOrder.LayoutOrder
		l.Padding = UDim.new(0, math.round(look.factWords * 0.5))
		l.Parent = f
		local texts: { Core.Text } = {}
		for i, part in { { font = F.body, colour = C.toneLight }, { font = F.bold, colour = C.text } } do
			local t = Core.text(f, `Part{i}`, { font = part.font, size = look.factWords, colour = part.colour, shadow = 0.6, z = 3 })
			t.label.AutomaticSize = Enum.AutomaticSize.X
			t.label.Size = UDim2.fromScale(0, 1)
			t.label.LayoutOrder = i
			texts[i] = t
		end
		texts[1].set(name)
		return texts[2]
	end
	local leavesValue = fact("Leaves in", 1)
	local rideValue = fact("Ride", 2)

	-- RIDE over SKIP TRIP, both in the bubble's right corner, clear of the clerk's line.
	local function actionButton(name: string, y: number): (TextButton, Core.Text, Buttons.Face)
		local b = Instance.new("TextButton")
		b.Name = name
		b.Text = ""
		b.AutoButtonColor = false
		b.BackgroundTransparency = 1
		b.ZIndex = 4
		Core.place(b, look.button.x, y, look.button.w, look.button.h)
		b.Parent = low
		local words = Core.text(b, "Words", { font = F.heading, size = look.buttonWords, colour = C.silverHi, tracking = BUTTON_TRACKING, z = 5 })
		words.label.Size = UDim2.fromScale(1, 1)
		return b, words, Buttons.face(b, words.label, BUTTON_RADIUS)
	end
	local rideButton, rideWords, rideFace = actionButton("Ride", look.button.y - look.button.h - look.buttonGap)
	local skipButton, skipWords, skipFace = actionButton("Skip", look.button.y)
	local rideKind: Buttons.Kind = "off"
	local skipKind: Buttons.Kind = "off"
	Core.pressable(rideButton, 1.04, 0.96, function(on)
		rideFace.paint(on and rideKind ~= "off")
	end)
	Core.pressable(skipButton, 1.04, 0.96, function(on)
		skipFace.paint(on and skipKind ~= "off")
	end)

	local sideFade = Fade.new(side)
	local lowFade = Fade.new(low)

	-- State ----------------------------------------------------------------------------------

	local data: any = nil
	local rows: { Row } = {}
	local built: { Built } = {}
	local picked: string? = nil
	local busy = false
	local openAt: number? = nil
	local closing = false
	local lastSecond = -1

	local function current(): Row?
		for _, row in rows do
			if row.route == picked then
				return row
			end
		end
		return nil
	end

	local function dollars(): number
		return if data and type(data.dollars) == "number" then data.dollars else 0
	end

	local function countdown(row: Row): string
		return ClockWords.countdown(waitFor(row, Workspace:GetServerTimeNow()))
	end

	-- The line from here to the stop: a rail, a dot at each station, the ends named.
	local function drawRoute(row: Row)
		for _, child in routeBox:GetChildren() do
			child:Destroy()
		end
		local route = Railway.route(row.route)
		if route == nil then
			return
		end
		local stops = Railway.stops(route)
		local rail = Core.frame(routeBox, "Rail", 3)
		rail.AnchorPoint = Vector2.new(0, 0.5)
		rail.Position = UDim2.fromScale(0, 0.5)
		rail.Size = UDim2.new(1, 0, 0, LINE_THICK)
		rail.BackgroundColor3 = C.silver
		rail.BackgroundTransparency = 0.55
		for i, id in stops do
			local share = if #stops > 1 then (i - 1) / (#stops - 1) else 0
			local last = i == #stops
			local size = if last then math.round(look.dot * 1.3) else look.dot
			local dot = Core.frame(routeBox, id, 4)
			dot.AnchorPoint = Vector2.new(0.5, 0.5)
			dot.Position = UDim2.fromScale(share, 0.5)
			dot.Size = UDim2.fromOffset(size, size)
			dot.BackgroundColor3 = if last then C.gold elseif i == 1 then C.silverHi else DARK_DOT
			dot.BackgroundTransparency = 0
			Core.corner(dot, UDim.new(0.5, 0))
			Core.stroke(dot, if last then C.gold else C.silverHi, 2, 0)
			if i == 1 or last then
				local station = Railway.station(id)
				local label = Core.text(routeBox, `{id}Name`, {
					font = F.semibold,
					size = look.stopLabel,
					colour = if last then C.goldHi else C.toneLight,
					alignX = if last then Enum.TextXAlignment.Right else Enum.TextXAlignment.Left,
					shadow = 0.6,
					z = 4,
				})
				label.label.AnchorPoint = Vector2.new(if last then 1 else 0, 0)
				label.label.Position = UDim2.new(share, 0, 1, 6)
				label.label.Size = UDim2.fromOffset(look.route.w, look.stopLabel)
				label.set(if station then station.name else id)
			end
		end
	end

	type Verdict = { kind: Buttons.Kind, label: string }
	local function rideVerdict(row: Row?): Verdict
		if row == nil then
			return { kind = "off", label = "" }
		end
		local short = row.ticket - dollars()
		if short > 0 then
			return { kind = "off", label = string.format(LABELS.short, money(short)) }
		end
		return { kind = "gold", label = string.format(LABELS.ride, money(row.ticket)) }
	end
	local function skipVerdict(row: Row?): Verdict
		if row == nil then
			return { kind = "off", label = "" }
		end
		local short = row.skip - dollars()
		if short > 0 then
			return { kind = "off", label = string.format(LABELS.short, money(short)) }
		end
		return { kind = "glass", label = string.format(LABELS.skip, money(row.skip)) }
	end

	local function lineFor(row: Row?): string
		if row == nil then
			return ""
		end
		if row.ticket > dollars() then
			return string.format(LINES.short, money(row.ticket), money(row.ticket - dollars()))
		end
		local station = Railway.station(row.to)
		return string.format(LINES.pick, if station then station.name else row.name, countdown(row), money(row.ticket), money(row.skip))
	end

	local function showPick(speak: boolean)
		local row = current()
		local ride, skip = rideVerdict(row), skipVerdict(row)
		lowFade.restyle(function()
			routeBox.Visible = row ~= nil
			nameRow.Visible = row ~= nil
			facts.Visible = row ~= nil
			if row then
				drawRoute(row)
				stopName.set(row.name)
				leavesValue.set(countdown(row))
				rideValue.set(ClockWords.countdown(row.ride))
			end
			rideKind, skipKind = ride.kind, skip.kind
			rideFace.set(ride.kind)
			skipFace.set(skip.kind)
			rideButton.Visible = ride.label ~= ""
			skipButton.Visible = skip.label ~= ""
			rideWords.set(ride.label)
			skipWords.set(skip.label)
		end)
		if speak and row then
			hooks.say(lineFor(row))
		end
	end

	local function paintRows()
		sideFade.restyle(function()
			for i, b in built do
				b.setPicked(rows[i].route == picked)
			end
		end)
	end

	local function pick(route: string)
		if picked == route then
			return
		end
		picked = route
		paintRows()
		showPick(true)
	end

	local function buildRow(row: Row, order: number): Built
		local plate = Core.plate(scroller, row.route, { radius = ROW_RADIUS, edge = ROW_EDGE, button = true, z = 2 })
		local root = plate.root :: TextButton
		root.Size = UDim2.fromOffset(list.w - BAR - 8, look.rowHeight)
		root.LayoutOrder = order
		root.Selectable = false
		local margin = math.round((look.rowHeight - look.thumb) / 2)
		local thumb = Core.frame(root, "Thumb", 2)
		Core.place(thumb, margin, margin, look.thumb, look.thumb)
		thumb.BackgroundColor3 = C.glass
		thumb.BackgroundTransparency = 0.3
		Core.corner(thumb, UDim.new(0.5, 0))
		local ring = Core.stroke(thumb, C.silver, 1, 0.6)
		local glyph = Core.icon(thumb, "town", math.round(look.thumb * 0.5), C.silverHi, 3)

		local price = Core.text(root, "Price", { font = F.bold, size = look.rowPrice, colour = C.goldHi, alignX = Enum.TextXAlignment.Right, z = 3 })
		price.label.AnchorPoint = Vector2.new(1, 0)
		price.label.Position = UDim2.new(1, -margin, 0, 0)
		price.label.AutomaticSize = Enum.AutomaticSize.X
		price.label.Size = UDim2.fromScale(0, 1)
		price.set(money(row.ticket))
		if row.ticket > dollars() then
			price.label.TextColor3 = BAD
		end

		local left = margin * 2 + look.thumb
		local words = Core.frame(root, "Words", 3)
		words.Position = UDim2.fromOffset(left, 0)
		words.Size = UDim2.new(1, -left - look.rowPrice * 4, 1, 0)
		local stack = Instance.new("UIListLayout")
		stack.SortOrder = Enum.SortOrder.LayoutOrder
		stack.VerticalAlignment = Enum.VerticalAlignment.Center
		stack.Padding = UDim.new(0, math.round(look.rowNote * 0.35))
		stack.Parent = words
		local name = Core.text(words, "Name", { font = F.semibold, size = look.rowName, colour = C.text, alignX = Enum.TextXAlignment.Left, z = 3 })
		name.label.Size = UDim2.new(1, 0, 0, Layout.lineBox(look.rowName, Layout.EM.words, 1.1))
		name.label.TextTruncate = Enum.TextTruncate.AtEnd
		name.label.LayoutOrder = 1
		name.set(row.name)
		local note = Core.text(words, "Note", { font = F.body, size = look.rowNote, colour = C.toneLight, alignX = Enum.TextXAlignment.Left, z = 3 })
		note.label.Size = UDim2.new(1, 0, 0, Layout.lineBox(look.rowNote, Layout.EM.words))
		note.label.LayoutOrder = 2
		note.set(`Leaves in {countdown(row)}`)

		local isPicked = false
		local hovered = false
		local function paint()
			plate.setLook(if isPicked then PICKED elseif hovered then Layout.LOOKS.hover else "idle")
			name.label.TextColor3 = if isPicked then C.goldHi else C.text
			ring.Color = if isPicked then C.goldRim else C.silver
			glyph.ImageColor3 = if isPicked then C.gold else C.silverHi
		end
		Core.pressable(root, 1.02, 0.98, function(on)
			hovered = on
			sideFade.restyle(paint)
		end)
		root.Activated:Connect(function()
			pick(row.route)
		end)
		paint()
		return {
			root = root,
			note = note,
			setPicked = function(on: boolean)
				isPicked = on
				paint()
			end,
		}
	end

	local function rebuild()
		rows = rowsOf(data)
		local keep = false
		for _, row in rows do
			keep = keep or row.route == picked
		end
		if not keep then
			picked = if rows[1] then rows[1].route else nil
		end
		sideFade.restyle(function()
			for _, b in built do
				b.root:Destroy()
			end
			table.clear(built)
			for i, row in rows do
				built[i] = buildRow(row, i)
			end
			purseWords.set(money(dollars()))
		end)
		paintRows()
	end

	-- RIDE (or SKIP TRIP) for the picked row: the server sells it and the talk ends.
	local function buy(skip: boolean)
		local row = current()
		if row == nil or busy or data == nil then
			return
		end
		local verdict = if skip then skipVerdict(row) else rideVerdict(row)
		if verdict.kind == "off" then
			return
		end
		busy = true
		hooks.request(if skip then "Train.Skip" else "Train.Ticket", { route = row.route }, function(ok: boolean, err: string?)
			busy = false
			if data == nil or closing then
				return
			end
			if not ok then
				if err ~= "too fast" then
					hooks.say(REFUSALS[err or ""] or "That didn't work.")
				end
				return
			end
			hooks.say(if skip then LINES.skipped else LINES.boarded)
			hooks.boarded()
		end)
	end
	rideButton.Activated:Connect(function()
		buy(false)
	end)
	skipButton.Activated:Connect(function()
		buy(true)
	end)

	return {
		sayPlace = Counter.sayPlaceFor(layout),
		open = function(newData: any, at: number)
			data = newData
			picked = nil
			busy = false
			closing = false
			openAt = at
			rebuild()
			scroller.CanvasPosition = Vector2.zero
			local station = Railway.station(newData.station)
			if station and #station.lines > 0 then
				showPick(false)
				hooks.say(station.lines[math.random(#station.lines)])
			else
				showPick(true)
			end
		end,
		update = function(newData: any)
			if data == nil then
				return
			end
			data = newData
			rebuild()
			showPick(false)
		end,
		close = function()
			closing = true
		end,
		move = function(step: number)
			if #rows == 0 then
				return
			end
			local at = 1
			for i, row in rows do
				if row.route == picked then
					at = i
				end
			end
			pick(rows[math.clamp(at + step, 1, #rows)].route)
		end,
		press = function()
			buy(false)
		end,
		tab = function(_index: number) end,
		back = function(): boolean
			return false
		end,
		refreshBag = function() end,
		step = function(now: number, alpha: number)
			local shown = if openAt then Core.easeOut((now - openAt) / Layout.TIMES.bubbleIn) * alpha else 0
			sideFade.set(shown)
			lowFade.set(shown)
			-- the countdowns tick once a second
			local second = math.floor(Workspace:GetServerTimeNow())
			if data and second ~= lastSecond then
				lastSecond = second
				for i, b in built do
					b.note.set(`Leaves in {countdown(rows[i])}`)
				end
				local row = current()
				if row then
					leavesValue.set(countdown(row))
				end
			end
			if alpha <= 0 and closing then
				data = nil
				openAt = nil
			end
		end,
	}
end

return Tickets
