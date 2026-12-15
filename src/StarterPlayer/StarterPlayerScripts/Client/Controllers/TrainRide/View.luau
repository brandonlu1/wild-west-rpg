--!strict
--[[
	TrainRide.View: the ride's screen pieces, as the approved train mock drew
	them (tools/vfx/out/train-mock/screen_train.py), in the glass shell's parts:
	  cut     film bars top and bottom; the speaker and his line in the bottom
	          bar; in the top bar's right, the SPACE key cap and "Hold to skip"
	          filling as it's held (PC, gamepad: A) or a SKIP button (phones)
	  strip   a glass plate at the top: where to, the time left, the line from
	          here to there with the train's dot along it; SKIP THE REST $N
	          beside it
	  card    the skip's fade: SKIPPING THE TRIP, the stop's name in gold, the
	          line filling, "You step off at ..."
	  black   the whole screen to black and back, between them

	  View.new(nameOf, onSkipCut, onSkipRest) -> View   nameOf(stationId): its name
	  view.setOpen(on)
	  view.cut(speaker?, line?)       nil: the bars go
	  view.setHold(share)             0..1 of the hold that skips the cut
	  view.strip(info?)               StripInfo, or nil: hidden
	  view.card(info?)                CardInfo, or nil: hidden
	  view.black(alpha)               0 clear .. 1 black
]]

local UserInputService = game:GetService("UserInputService")

local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local Buttons = require(UiFolder.Glass.Buttons)
local HudLayout = require(UiFolder.HudLayout)
local TalkLayout = require(script.Parent.Parent.DialogueController.Layout)

local C = Core.C
local F = Core.F

export type StripInfo = { title: string, time: string, note: string, share: number, stops: { string }, skip: string? }
export type CardInfo = { name: string, share: number, stops: { string }, sub: string }
export type View = {
	setOpen: (on: boolean) -> (),
	cut: (speaker: string?, line: string?) -> (),
	setHold: (share: number) -> (),
	strip: (info: StripInfo?) -> (),
	card: (info: CardInfo?) -> (),
	black: (alpha: number) -> (),
}

type Box = { x: number, y: number, w: number, h: number }
type Look = {
	bar: number, -- each film bar's share of the design height
	speaker: number,
	line: number,
	skipWords: number,
	cap: number,
	strip: Box,
	stripSkip: Box,
	kicker: number,
	time: number,
	note: number,
	dot: number,
	pad: number,
	cardWidth: number,
	cardKicker: number,
	cardName: number,
	cardSub: number,
	button: number,
}

local box = function(x: number, y: number, w: number, h: number): Box
	return { x = x, y = y, w = w, h = h }
end

local words, heading = TalkLayout.words, TalkLayout.heading
local LOOKS: { pc: Look, phone: Look } = {
	pc = {
		bar = 0.12,
		speaker = words(13),
		line = words(26),
		skipWords = words(15),
		cap = 30,
		strip = box(660, 28, 600, 112),
		stripSkip = box(1276, 56, 260, 56),
		kicker = words(13),
		time = heading(26),
		note = words(14),
		dot = 12,
		pad = 24,
		cardWidth = 900,
		cardKicker = words(14),
		cardName = heading(64),
		cardSub = words(18),
		button = heading(16),
	},
	phone = {
		bar = 0.14,
		speaker = words(9),
		line = words(14),
		skipWords = words(11),
		cap = 22,
		strip = box(222, 8, 400, 70),
		stripSkip = box(630, 18, 170, 44),
		kicker = words(9),
		time = heading(16),
		note = words(10),
		dot = 9,
		pad = 14,
		cardWidth = 520,
		cardKicker = words(10),
		cardName = heading(34),
		cardSub = words(12),
		button = heading(11),
	},
}

local DISPLAY_ORDER = 40 -- over the HUD and the talk screen (both hidden meanwhile), under Roblox's menu
local STRIP_RADIUS = 18
local BUTTON_RADIUS = 14
local KICKER_TRACKING = TalkLayout.wordsTracking(0.28)
local BUTTON_TRACKING = TalkLayout.headingTracking(0.14, "capitals")
local DARK_DOT = Color3.fromHex("1b1c20")
local RAIL_GOLD = Core.stops({ { 0, "c99a45" }, { 1, "f2d07c" } })

local View = {}

-- A line from the first stop to the last, filled to `share`, the train's dot on it and the ends named.
type Line = { set: (stops: { string }, share: number) -> () }
local function line(parent: GuiObject, dot: number, labelSize: number, nameOf: (string) -> string): Line
	local rail = Core.frame(parent, "Rail", 3)
	rail.AnchorPoint = Vector2.new(0, 0.5)
	rail.Position = UDim2.fromScale(0, 0.5)
	rail.Size = UDim2.new(1, 0, 0, 2)
	rail.BackgroundColor3 = C.silver
	rail.BackgroundTransparency = 0.55
	local fill = Core.frame(parent, "Fill", 4)
	fill.AnchorPoint = Vector2.new(0, 0.5)
	fill.Position = UDim2.fromScale(0, 0.5)
	fill.Size = UDim2.new(0, 0, 0, 3)
	fill.BackgroundColor3 = C.white
	fill.BackgroundTransparency = 0
	Core.gradient(fill, RAIL_GOLD)
	local stopsFolder = Core.frame(parent, "Stops", 5)
	stopsFolder.Size = UDim2.fromScale(1, 1)
	local train = Core.frame(parent, "Train", 7)
	train.AnchorPoint = Vector2.new(0.5, 0.5)
	train.Size = UDim2.fromOffset(dot + 6, dot + 6)
	train.BackgroundColor3 = C.gold
	train.BackgroundTransparency = 0
	Core.corner(train, UDim.new(0.5, 0))
	Core.stroke(train, DARK_DOT, 2, 0)
	local shown = ""
	return {
		set = function(stops: { string }, share: number)
			local key = table.concat(stops, ",")
			if key ~= shown then
				shown = key
				stopsFolder:ClearAllChildren()
				for i, id in stops do
					local at = if #stops > 1 then (i - 1) / (#stops - 1) else 0
					local last = i == #stops
					local d = Core.frame(stopsFolder, id, 5)
					d.AnchorPoint = Vector2.new(0.5, 0.5)
					d.Position = UDim2.fromScale(at, 0.5)
					d.Size = UDim2.fromOffset(dot, dot)
					d.BackgroundColor3 = if last then C.gold elseif i == 1 then C.silverHi else DARK_DOT
					d.BackgroundTransparency = 0
					Core.corner(d, UDim.new(0.5, 0))
					Core.stroke(d, if last then C.gold else C.silverHi, 2, 0)
					local label = Core.text(stopsFolder, `{id}Name`, {
						font = F.semibold,
						size = labelSize,
						colour = if last then C.goldHi else C.toneLight,
						alignX = if last then Enum.TextXAlignment.Right elseif i == 1 then Enum.TextXAlignment.Left else Enum.TextXAlignment.Center,
						shadow = 0.6,
						z = 5,
					})
					label.label.AnchorPoint = Vector2.new(if last then 1 elseif i == 1 then 0 else 0.5, 0)
					label.label.Position = UDim2.new(at, 0, 1, 6)
					label.label.Size = UDim2.fromOffset(240, labelSize)
					label.set(nameOf(id))
				end
			end
			local s = math.clamp(share, 0, 1)
			fill.Size = UDim2.new(s, 0, 0, 3)
			train.Position = UDim2.fromScale(s, 0.5)
		end,
	}
end

function View.new(nameOf: (string) -> string, onSkipCut: () -> (), onSkipRest: () -> ()): View
	local hud = HudLayout.current()
	local phone = HudLayout.isPhone()
	local look = if phone then LOOKS.phone else LOOKS.pc
	local gui = HudLayout.screen("TrainRide", DISPLAY_ORDER)
	gui.Enabled = false

	-- Modal frees the mouse from first person and shift lock, so SKIP THE REST can be clicked.
	local catcher = Instance.new("TextButton")
	catcher.Name = "Catcher"
	catcher.Text = ""
	catcher.AutoButtonColor = false
	catcher.BackgroundTransparency = 1
	catcher.Selectable = false
	catcher.Size = UDim2.fromScale(1, 1)
	catcher.ZIndex = 0
	catcher.Modal = true
	catcher.Parent = gui

	-- The black, under everything else of the ride's.
	local black = Instance.new("Frame")
	black.Name = "Black"
	black.Size = UDim2.fromScale(1, 1)
	black.BackgroundColor3 = C.night
	black.BackgroundTransparency = 1
	black.BorderSizePixel = 0
	black.ZIndex = 1
	black.Parent = gui

	-- The film bars, full width, as tall as the design says on this screen.
	local function bar(name: string, anchorY: number): Frame
		local f = Instance.new("Frame")
		f.Name = name
		f.AnchorPoint = Vector2.new(0, anchorY)
		f.Position = UDim2.fromScale(0, anchorY)
		f.Size = UDim2.fromScale(1, look.bar)
		f.BackgroundColor3 = C.black
		f.BorderSizePixel = 0
		f.ZIndex = 2
		f.Visible = false
		f.Parent = gui
		return f
	end
	local topBar = bar("TopBar", 0)
	local bottomBar = bar("BottomBar", 1)
	local function fitBars()
		local scale = HudLayout.scaleFor(hud, gui.AbsoluteSize)
		local h = math.round(hud.ref.Y * look.bar * scale)
		topBar.Size = UDim2.new(1, 0, 0, h)
		bottomBar.Size = UDim2.new(1, 0, 0, h)
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitBars)

	local bottom = HudLayout.group(gui, "bottom")
	bottom.ZIndex = 3
	local top = HudLayout.group(gui, "top")
	top.ZIndex = 3
	local topRight = HudLayout.group(gui, "topRight")
	topRight.ZIndex = 3
	local centre = HudLayout.group(gui, "centre")
	centre.ZIndex = 3
	local barHeight = math.round(hud.ref.Y * look.bar)

	-- The subtitle, in the bottom bar.
	local sub = Core.frame(bottom, "Subtitle", 3)
	Core.place(sub, 0, hud.ref.Y - barHeight, hud.ref.X, barHeight)
	local subList = Instance.new("UIListLayout")
	subList.HorizontalAlignment = Enum.HorizontalAlignment.Center
	subList.VerticalAlignment = Enum.VerticalAlignment.Center
	subList.SortOrder = Enum.SortOrder.LayoutOrder
	subList.Padding = UDim.new(0, math.round(look.line * 0.25))
	subList.Parent = sub
	local speaker = Core.text(sub, "Speaker", { font = F.bold, size = look.speaker, colour = C.gold, tracking = KICKER_TRACKING, caps = true, z = 3 })
	speaker.label.Size = UDim2.new(0.8, 0, 0, look.speaker)
	speaker.label.LayoutOrder = 1
	local said = Core.text(sub, "Line", { font = F.semibold, size = look.line, colour = C.text, shadow = 0.5, z = 3 })
	said.label.Size = UDim2.new(0.8, 0, 0, look.line)
	said.label.LayoutOrder = 2
	sub.Visible = false

	-- Skipping the cut: hold the key (a filling cap) or tap SKIP on a phone.
	local skipAt = Core.frame(topRight, "SkipCut", 3)
	Core.place(skipAt, hud.ref.X - 420, 0, 420 - (if phone then 12 else 28), barHeight)
	skipAt.Visible = false
	local holdFill: Frame? = nil
	if phone then
		local b = Instance.new("TextButton")
		b.Name = "Skip"
		b.Text = ""
		b.AutoButtonColor = false
		b.BackgroundTransparency = 1
		b.AnchorPoint = Vector2.new(1, 0.5)
		b.Position = UDim2.fromScale(1, 0.5)
		b.Size = UDim2.fromOffset(96, 44)
		b.ZIndex = 4
		b.Parent = skipAt
		local w = Core.text(b, "Words", { font = F.heading, size = look.button, colour = C.silverHi, tracking = BUTTON_TRACKING, z = 5 })
		w.label.Size = UDim2.fromScale(1, 1)
		w.set("SKIP")
		local face = Buttons.face(b, w.label, BUTTON_RADIUS)
		face.set("glass")
		Core.pressable(b, 1.04, 0.96, function(on)
			face.paint(on)
		end)
		b.Activated:Connect(onSkipCut)
	else
		local row = Core.frame(skipAt, "Hold", 3)
		row.Size = UDim2.fromScale(1, 1)
		local list = Instance.new("UIListLayout")
		list.FillDirection = Enum.FillDirection.Horizontal
		list.HorizontalAlignment = Enum.HorizontalAlignment.Right
		list.VerticalAlignment = Enum.VerticalAlignment.Center
		list.SortOrder = Enum.SortOrder.LayoutOrder
		list.Padding = UDim.new(0, 10)
		list.Parent = row
		local gamepad = UserInputService.PreferredInput == Enum.PreferredInput.Gamepad
		local cap = Core.keyBadge(row, if gamepad then "A" else "SPACE", look.cap, 12, 4)
		cap.LayoutOrder = 1
		local fill = Core.frame(cap, "Fill", 6)
		fill.AnchorPoint = Vector2.new(0, 1)
		fill.Position = UDim2.fromScale(0, 1)
		fill.Size = UDim2.fromScale(0, 0.14)
		fill.BackgroundColor3 = C.gold
		fill.BackgroundTransparency = 0
		holdFill = fill
		local hint = Core.text(row, "Hint", { font = F.body, size = look.skipWords, colour = C.toneLight, z = 4 })
		hint.label.AutomaticSize = Enum.AutomaticSize.X
		hint.label.Size = UDim2.fromOffset(0, look.cap)
		hint.label.LayoutOrder = 2
		hint.set("Hold to skip")
	end

	-- The strip, and SKIP THE REST beside it.
	local stripPlate = Core.plate(top, "Strip", { radius = STRIP_RADIUS, edge = 4, z = 3 })
	local strip = stripPlate.root
	Core.place(strip, look.strip.x, look.strip.y, look.strip.w, look.strip.h)
	local kicker = Core.text(strip, "Kicker", { font = F.bold, size = look.kicker, colour = C.gold, tracking = KICKER_TRACKING, caps = true, alignX = Enum.TextXAlignment.Left, z = 4 })
	kicker.label.Position = UDim2.fromOffset(look.pad, math.round(look.pad * 0.6))
	kicker.label.Size = UDim2.new(0.6, 0, 0, look.kicker)
	local timeRow = Core.frame(strip, "Time", 4)
	timeRow.AnchorPoint = Vector2.new(1, 0)
	timeRow.Position = UDim2.new(1, -look.pad, 0, math.round(look.pad * 0.4))
	timeRow.Size = UDim2.new(0.6, 0, 0, look.time)
	local timeList = Instance.new("UIListLayout")
	timeList.FillDirection = Enum.FillDirection.Horizontal
	timeList.HorizontalAlignment = Enum.HorizontalAlignment.Right
	timeList.VerticalAlignment = Enum.VerticalAlignment.Bottom
	timeList.SortOrder = Enum.SortOrder.LayoutOrder
	timeList.Padding = UDim.new(0, math.round(look.note * 0.6))
	timeList.Parent = timeRow
	local timeWords = Core.text(timeRow, "Left", { font = F.heading, size = look.time, colour = C.silverHi, alignY = Enum.TextYAlignment.Bottom, z = 4 })
	timeWords.label.AutomaticSize = Enum.AutomaticSize.X
	timeWords.label.Size = UDim2.fromScale(0, 1)
	timeWords.label.LayoutOrder = 1
	local noteWords = Core.text(timeRow, "Note", { font = F.body, size = look.note, colour = C.toneLight, alignY = Enum.TextYAlignment.Bottom, z = 4 })
	noteWords.label.AutomaticSize = Enum.AutomaticSize.X
	noteWords.label.Size = UDim2.new(0, 0, 1, -math.round(look.time * 0.1))
	noteWords.label.LayoutOrder = 2
	local lineBox = Core.frame(strip, "Line", 4)
	lineBox.AnchorPoint = Vector2.new(0, 1)
	lineBox.Position = UDim2.new(0, look.pad + 6, 1, -math.round(look.pad * 1.4))
	lineBox.Size = UDim2.new(1, -2 * (look.pad + 6), 0, look.dot + 4)
	local stripLine = line(lineBox, look.dot, look.note, nameOf)
	strip.Visible = false

	local restButton = Instance.new("TextButton")
	restButton.Name = "SkipRest"
	restButton.Text = ""
	restButton.AutoButtonColor = false
	restButton.BackgroundTransparency = 1
	restButton.ZIndex = 4
	Core.place(restButton, look.stripSkip.x, look.stripSkip.y, look.stripSkip.w, look.stripSkip.h)
	restButton.Parent = top
	local restWords = Core.text(restButton, "Words", { font = F.heading, size = look.button, colour = C.silverHi, tracking = BUTTON_TRACKING, z = 5 })
	restWords.label.Size = UDim2.fromScale(1, 1)
	local restFace = Buttons.face(restButton, restWords.label, BUTTON_RADIUS)
	restFace.set("glass")
	Core.pressable(restButton, 1.04, 0.96, function(on)
		restFace.paint(on)
	end)
	restButton.Activated:Connect(onSkipRest)
	restButton.Visible = false

	-- The skip's card, over the black.
	local card = Core.frame(centre, "Card", 3)
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromOffset(hud.ref.X / 2, math.round(hud.ref.Y * 0.47))
	card.Size = UDim2.fromOffset(look.cardWidth, look.cardName * 3)
	local cardList = Instance.new("UIListLayout")
	cardList.HorizontalAlignment = Enum.HorizontalAlignment.Center
	cardList.VerticalAlignment = Enum.VerticalAlignment.Center
	cardList.SortOrder = Enum.SortOrder.LayoutOrder
	cardList.Padding = UDim.new(0, math.round(look.cardName * 0.3))
	cardList.Parent = card
	local cardKicker = Core.text(card, "Kicker", { font = F.bold, size = look.cardKicker, colour = C.gold, tracking = KICKER_TRACKING, caps = true, z = 3 })
	cardKicker.label.Size = UDim2.new(1, 0, 0, look.cardKicker)
	cardKicker.label.LayoutOrder = 1
	cardKicker.set("Skipping the trip")
	local cardName = Core.text(card, "Name", { font = F.heading, size = look.cardName, colour = C.goldHi, z = 3 })
	cardName.label.Size = UDim2.new(1, 0, 0, look.cardName)
	cardName.label.LayoutOrder = 2
	Core.gradient(cardName.label, Core.stops({ { 0, "fff7de" }, { 0.38, "f7e2a6" }, { 0.7, "e2b65e" }, { 1, "b98a3c" } }), nil, 90)
	local cardLineBox = Core.frame(card, "Line", 3)
	cardLineBox.Size = UDim2.new(1, 0, 0, look.dot + 4)
	cardLineBox.LayoutOrder = 3
	local cardLine = line(cardLineBox, look.dot, look.cardSub, nameOf)
	local cardGap = Core.frame(card, "Gap", 3)
	cardGap.Size = UDim2.fromOffset(1, look.cardSub)
	cardGap.LayoutOrder = 4
	local cardSub = Core.text(card, "Sub", { font = F.body, size = look.cardSub, colour = C.toneLight, z = 3 })
	cardSub.label.Size = UDim2.new(1, 0, 0, look.cardSub)
	cardSub.label.LayoutOrder = 5
	card.Visible = false

	return {
		setOpen = function(on: boolean)
			if on and gui.Parent == nil then
				gui.Parent = (game:GetService("Players").LocalPlayer :: Player):WaitForChild("PlayerGui")
			end
			gui.Enabled = on
			if on then
				fitBars()
			end
		end,
		cut = function(who: string?, words: string?)
			local on = who ~= nil and words ~= nil
			topBar.Visible = on
			bottomBar.Visible = on
			sub.Visible = on
			skipAt.Visible = on
			if on then
				speaker.set(who :: string)
				said.set(words :: string)
			end
		end,
		setHold = function(share: number)
			if holdFill then
				holdFill.Size = UDim2.fromScale(math.clamp(share, 0, 1), 0.14)
			end
		end,
		strip = function(info: StripInfo?)
			strip.Visible = info ~= nil
			restButton.Visible = info ~= nil and info.skip ~= nil
			if info then
				kicker.set(info.title)
				timeWords.set(info.time)
				noteWords.set(info.note)
				stripLine.set(info.stops, info.share)
				if info.skip then
					restWords.set(info.skip)
				end
			end
		end,
		card = function(info: CardInfo?)
			card.Visible = info ~= nil
			if info then
				cardName.set(info.name)
				cardLine.set(info.stops, info.share)
				cardSub.set(info.sub)
			end
		end,
		black = function(alpha: number)
			black.BackgroundTransparency = 1 - math.clamp(alpha, 0, 1)
		end,
	}
end

return View
