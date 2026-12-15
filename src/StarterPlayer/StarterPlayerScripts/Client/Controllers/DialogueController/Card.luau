--!strict
--[[
	DialogueController.Card: the quest a townsperson offers (the approved talk
	screen): a gold-rimmed glass card over the bubble's right end with the
	quest's kind and name, what it's about (not on phones, where the line
	says it), its goals and rewards, and ACCEPT and REJECT along its bottom.
	Taking it stamps ACCEPTED across the card. Built for one offer, destroyed
	after.

	  Card.new(group, layout, card, onPick) -> Card   onPick(1 ACCEPT | 2 REJECT)
	  c.show(at)          slides in from os.clock() `at`
	  c.setFocus(index?)  the gamepad's highlight: 1 ACCEPT, 2 REJECT
	  c.setKeys(mode)
	  c.stamp(at)         ACCEPTED lands from os.clock() `at`
	  c.step(now, alpha)  alpha: the whole talk screen's
	  c.destroy()

	Banner (a function of this module): the QUEST ACCEPTED banner over the
	top of the screen, for Layout.TIMES.banner seconds.
	  Card.banner(group, layout) -> Banner
	  banner.show(name, at), banner.step(now, alpha)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local QuestModel = require(ReplicatedStorage.Shared.Quests.Model)
local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local Keys = require(UiFolder.Keys)
local Fade = require(script.Parent.Fade)
local Fit = require(script.Parent.Fit)
local KeyCap = require(script.Parent.KeyCap)
local Layout = require(script.Parent.Layout)

local C = Core.C
local F = Core.F
local EM = Layout.EM
local LABELS = Layout.LABELS
local LOOKS = Layout.LOOKS
local TIMES = Layout.TIMES
local ART = Core.Art.plate

local CARD_RADIUS = 26
local CARD_EDGE = 5
local KIND_TRACKING = Layout.interTracking(0.24)
local TAG_RADIUS = 8
local TAG_RIM = 0.55
local TAG_TRACKING = Layout.interTracking(0.18)
local NAME_TRACKING = Layout.headingTracking(0.03, "smallCaps")
local NAME_LINE = 1.08 -- the canvas's line-height for the quest's name
local RULE_THICKNESS = 1.5
local RULE_STAR = 14 -- the divider star's box; the canvas's star fills .833 of it
local RULE_STAR_FILL = 0.833
local ABOUT = Color3.fromHex("dfe2e6")
local GOAL_LINE = 1.2
local GOAL_GAP = 10 -- between a goal's box and its words
local GOAL_BOX_RIM = 1.5 -- drawn outside the box's frame, so the frame is this much smaller each side
local GOAL_BOX_RADIUS = 2.5 -- plus the rim: the canvas's 4 px corners
local GOAL_BOX_ALPHA = 0.7
local CHIP_RADIUS = 10
local CHIP_GAP = 8
local CHIP_INNER_GAP = 7 -- between a chip's icon and its words
local CHIP_PAD = 0.8 -- em, each side
local CHIP_GLASS = 0.55
local CHIP_RIM = 0.32
local BUTTON_RADIUS = 14
local BUTTON_GAP = 12
local BUTTON_TRACKING = Layout.headingTracking(0.14, "capitals")
local BUTTON_GLOW = 0.38 -- ACCEPT's gold glow
local BUTTON_SHINE = 0.6 -- ACCEPT's white top edge
local REJECT_GLASS = 0.62
local REJECT_RIM = 0.58
local RING_OUT = 6 -- the gamepad's ring: 2 px wide, 4 px clear of the button
local RING_WIDTH = 2
local CAP_LEFT = 12
local HOVER_SCALE = 1.04
local PRESS_SCALE = 0.96
local DIMMED = 0.28 -- the card's words while the stamp sits on them
local STAMP_TILT = -8 -- degrees
local STAMP_AT = Vector2.new(0.5, 0.46) -- of the card
local STAMP_RADIUS = 12
local STAMP_BORDER = 3 -- px of gold: the plate art's rim is ~1 px at this radius, so rims stack
local STAMP_PAD = Vector2.new(0.75, 0.4) -- em
local STAMP_GLASS = 0.74
local STAMP_GLOW = 0.46
local STAMP_TRACKING = Layout.headingTracking(0.18, "capitals")
local BANNER_RADIUS = 20
local BANNER_EDGE = 5
local BANNER_KIND_TRACKING = Layout.interTracking(0.28)
local BANNER_NAME_TRACKING = Layout.headingTracking(0.04, "smallCaps")
local BANNER_NAME_LINE = 1.05
local INK = Color3.fromHex("1d1609") -- dark words on gold
-- The quest name's gold, top to bottom (the canvas's h2).
local NAME_GOLD = Core.stops({ { 0, "fff7de" }, { 0.38, "f7e2a6" }, { 0.7, "e2b65e" }, { 1, "b98a3c" } })
local BUTTON_GOLD = Core.stops({ { 0, "fff0c4" }, { 0.45, "f2d07c" }, { 1, "c99a45" } })
local BUTTON_BRIGHTEN = 1.08 -- ACCEPT under the pointer
-- ACCEPT's inset top highlight: the rim's top edge only, gone below the corner's curve.
local SHINE_FADE = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.22, 1),
	NumberSequenceKeypoint.new(1, 1),
})

export type Card = {
	show: (at: number) -> (),
	setFocus: (index: number?) -> (),
	setKeys: (mode: Keys.Mode) -> (),
	stamp: (at: number) -> (),
	step: (now: number, alpha: number) -> (),
	destroy: () -> (),
}

export type Banner = {
	show: (name: string, at: number) -> (),
	step: (now: number, alpha: number) -> (),
}

type Choice = {
	button: TextButton,
	ring: ImageLabel,
	label: TextLabel,
	cap: KeyCap.KeyCap,
	gold: boolean,
	paintFace: (hovered: boolean) -> (),
}

local Card = {}

local function brighten(sequence: ColorSequence, by: number): ColorSequence
	local keys = {}
	for i, key in sequence.Keypoints do
		local c = key.Value
		keys[i] = ColorSequenceKeypoint.new(
			key.Time,
			Color3.new(math.min(1, c.R * by), math.min(1, c.G * by), math.min(1, c.B * by))
		)
	end
	return ColorSequence.new(keys)
end
local BUTTON_GOLD_BRIGHT = brighten(BUTTON_GOLD, BUTTON_BRIGHTEN)

local function line(parent: Instance, name: string, height: number, order: number): Frame
	local f = Core.frame(parent, name, 2)
	f.Size = UDim2.new(1, 0, 0, height)
	f.LayoutOrder = order
	return f
end

local function list(parent: Instance, direction: Enum.FillDirection, gap: number): UIListLayout
	local l = Instance.new("UIListLayout")
	l.FillDirection = direction
	l.SortOrder = Enum.SortOrder.LayoutOrder
	l.Padding = UDim.new(0, gap)
	l.VerticalAlignment = Enum.VerticalAlignment.Center
	l.Parent = parent
	return l
end

local function autoLabel(parent: Instance, name: string, options: Core.TextOptions, words: string, order: number): TextLabel
	local t = Core.text(parent, name, options)
	t.label.AutomaticSize = Enum.AutomaticSize.X
	t.label.Size = UDim2.fromScale(0, 1)
	t.label.LayoutOrder = order
	t.set(words)
	return t.label
end

-- An auto-width box `height` tall: its art goes on `box`, its contents in `inside`, which holds the
-- side padding. A UIPadding on `box` would pad the art too and shrink the rim onto the words.
local function paddedBox(parent: Instance, name: string, height: number, pad: number): (Frame, Frame)
	local box = Core.frame(parent, name, 2)
	box.AutomaticSize = Enum.AutomaticSize.X
	box.Size = UDim2.fromOffset(0, height)
	local inside = Core.frame(box, "Inside", 2)
	inside.AutomaticSize = Enum.AutomaticSize.X
	inside.Size = UDim2.fromScale(0, 1)
	local sides = Instance.new("UIPadding")
	sides.PaddingLeft = UDim.new(0, pad)
	sides.PaddingRight = UDim.new(0, pad)
	sides.Parent = inside
	return box, inside
end

-- A quest's name in the canvas's gold, in a line box `height` tall.
local function goldName(parent: Instance, name: string, size: number, tracking: number, height: number, alignX: Enum.TextXAlignment): Core.Text
	local words = Core.text(parent, name, {
		font = F.heading,
		size = size,
		colour = C.white,
		tracking = tracking,
		caps = true,
		alignX = alignX,
		z = 2,
	})
	words.label.Size = UDim2.new(1, 0, 0, height)
	words.label.TextTruncate = Enum.TextTruncate.AtEnd
	Core.gradient(words.label, NAME_GOLD, nil, 90)
	return words
end

-- A leaf-shaped rim `width` px wide where the plate art's own rim is thinner: rims stacked inward.
local function thickRim(parent: Instance, radius: number, colour: Color3, width: number, z: number)
	local drawn = 0
	while drawn < width do
		local r = radius - drawn
		Core.slice(parent, ART, "rim", r, colour, 0, z, drawn)
		drawn += math.max(1, ART.rim * r / ART.big - 0.25) -- each rim overlaps the next a little
	end
end

function Card.new(group: Frame, layout: Layout.Layout, card: QuestModel.Card, onPick: (index: number) -> ()): Card
	local text = layout.text
	local box = layout.quest
	local pad = text.cardPad

	local plate = Core.plate(group, "QuestCard", { radius = CARD_RADIUS, edge = CARD_EDGE, z = 4 })
	plate.setLook(LOOKS.card)
	local root = plate.root
	root.AnchorPoint = Vector2.new(1, 1) -- grows up from the bubble
	root.Size = UDim2.fromOffset(box.w, box.h)
	local restX, restY = box.x + box.w, box.y + box.h
	root.Position = UDim2.fromOffset(restX, restY)

	local body = Core.frame(root, "Body", 2)
	body.Size = UDim2.fromScale(1, 1)
	local padding = Instance.new("UIPadding")
	for _, side in { "PaddingLeft", "PaddingRight", "PaddingTop", "PaddingBottom" } do
		(padding :: any)[side] = UDim.new(0, pad)
	end
	padding.Parent = body
	-- The words stack from the top; the buttons keep to the bottom, as on the canvas.
	local content = Core.frame(body, "Content", 2)
	content.Size = UDim2.fromScale(1, 1)
	local stack = list(content, Enum.FillDirection.Vertical, text.cardGap)
	stack.VerticalAlignment = Enum.VerticalAlignment.Top
	Fit.follow(root, stack, "Y", pad, { least = box.h, after = text.cardGap + text.buttonHeight })
	local inner = box.w - 2 * pad

	-- NEW QUEST on the left, the kind's tag on the right.
	local kindRow = line(content, "Kind", text.tagHeight, 1)
	local newQuest = Core.text(kindRow, "NewQuest", {
		font = F.interBold,
		size = text.kind,
		colour = C.gold,
		tracking = KIND_TRACKING,
		alignX = Enum.TextXAlignment.Left,
		z = 2,
	})
	newQuest.label.Size = UDim2.fromScale(1, 1)
	newQuest.set(LABELS.newQuest)
	local tag, tagInside = paddedBox(kindRow, "Tag", text.tagHeight, text.tagPad)
	tag.AnchorPoint = Vector2.new(1, 0.5)
	tag.Position = UDim2.fromScale(1, 0.5)
	Core.slice(tag, ART, "rim", TAG_RADIUS, C.goldRim, Core.rimTransparency(TAG_RIM, TAG_RADIUS / ART.big, 1), 1)
	local tagWords = Core.text(tagInside, "Words", { font = F.interBold, size = text.tag, colour = C.goldHi, tracking = TAG_TRACKING, z = 2 })
	tagWords.label.AutomaticSize = Enum.AutomaticSize.X
	tagWords.label.Size = UDim2.fromScale(0, 1)
	tagWords.set(Layout.TAGS[card.kind] or string.upper(card.kind))

	local nameWords = goldName(content, "Name", text.quest, NAME_TRACKING, Layout.lineBox(text.quest, EM.heading, NAME_LINE), Enum.TextXAlignment.Left)
	nameWords.label.LayoutOrder = 2
	nameWords.set(card.name)

	if layout.questAbout then
		local ruleRow = line(content, "Rule", RULE_THICKNESS, 3)
		local rule = Core.rule(ruleRow, "Line", RULE_THICKNESS, RULE_STAR * RULE_STAR_FILL, 0, 2)
		rule.layout(inner, 0.5)
		rule.root.AnchorPoint = Vector2.new(0, 0.5)
		rule.root.Position = UDim2.fromScale(0, 0.5)
		local about = Core.text(content, "About", { font = F.inter, size = text.about, colour = ABOUT, z = 2 }).label
		about.TextWrapped = true
		about.TextXAlignment = Enum.TextXAlignment.Left
		about.TextYAlignment = Enum.TextYAlignment.Top
		Layout.lineHeight(about, text.aboutLine)
		about.AutomaticSize = Enum.AutomaticSize.Y
		about.Size = UDim2.new(1, 0, 0, text.aboutLine)
		about.LayoutOrder = 4
		about.Text = card.about
	end

	-- Goals: a box, what to do, how far along.
	local goalSide = Layout.lineBox(text.goal, EM.inter)
	for i, goal in card.goals do
		local row = line(content, `Goal{i}`, Layout.lineBox(text.goal, EM.inter, GOAL_LINE), 10 + i)
		local tick = Core.frame(row, "Box", 2)
		tick.AnchorPoint = Vector2.new(0.5, 0.5)
		tick.Position = UDim2.new(0, goalSide / 2, 0.5, 0)
		tick.Size = UDim2.fromOffset(goalSide - 2 * GOAL_BOX_RIM, goalSide - 2 * GOAL_BOX_RIM)
		Core.corner(tick, UDim.new(0, GOAL_BOX_RADIUS))
		Core.stroke(tick, C.silver, GOAL_BOX_RIM, 1 - GOAL_BOX_ALPHA)
		-- The canvas's count is a <b> in a 600 line, which browsers draw at 900: the kit's heaviest Inter.
		local count = Core.text(row, "Count", { font = F.interHeavy, size = text.goal, colour = C.gold, z = 2 })
		count.label.AnchorPoint = Vector2.new(1, 0)
		count.label.Position = UDim2.fromScale(1, 0)
		count.label.AutomaticSize = Enum.AutomaticSize.X
		count.label.Size = UDim2.fromScale(0, 1)
		count.set(`{goal.have} / {goal.need}`)
		local what = Core.text(row, "What", { font = F.interSemibold, size = text.goal, colour = C.text, z = 2 }).label
		what.TextXAlignment = Enum.TextXAlignment.Left
		what.TextTruncate = Enum.TextTruncate.AtEnd
		what.Position = UDim2.fromOffset(goalSide + GOAL_GAP, 0)
		what.Size = UDim2.new(1, -(goalSide + 2 * GOAL_GAP) - text.goal * 3, 1, 0)
		what.Text = goal.label
	end

	-- Rewards: glass chips.
	if #card.rewards > 0 then
		local chips = line(content, "Rewards", text.rewardHeight, 30)
		chips.AutomaticSize = Enum.AutomaticSize.Y
		local chipList = list(chips, Enum.FillDirection.Horizontal, CHIP_GAP)
		chipList.Wraps = true
		local chipPad = math.round(CHIP_PAD * text.reward * EM.inter)
		for i, reward in card.rewards do
			local chip, inside = paddedBox(chips, `Reward{i}`, text.rewardHeight, chipPad)
			chip.LayoutOrder = i
			Core.slice(chip, ART, "fill", CHIP_RADIUS, C.glass, 1 - CHIP_GLASS, 1)
			Core.slice(chip, ART, "rim", CHIP_RADIUS, C.silver, Core.rimTransparency(CHIP_RIM, CHIP_RADIUS / ART.big, 1), 1)
			list(inside, Enum.FillDirection.Horizontal, CHIP_INNER_GAP)
			if Core.hasIcon(reward.icon) then
				local icon = Core.icon(inside, reward.icon, text.rewardIcon, C.gold, 2)
				icon.AnchorPoint = Vector2.zero
				icon.LayoutOrder = 1
			end
			autoLabel(inside, "Words", { font = F.interBold, size = text.reward, colour = C.text, z = 2 }, reward.text, 2)
		end
	end

	-- ACCEPT and REJECT, along the card's bottom.
	local buttons = Core.frame(body, "Buttons", 2)
	buttons.AnchorPoint = Vector2.new(0, 1)
	buttons.Position = UDim2.fromScale(0, 1)
	buttons.Size = UDim2.new(1, 0, 0, text.buttonHeight)
	local half = (inner - BUTTON_GAP) / 2
	local choices: { Choice } = {}
	for i, gold in { true, false } do
		local button = Instance.new("TextButton")
		button.Name = if gold then "Accept" else "Reject"
		button.Text = ""
		button.AutoButtonColor = false
		button.BackgroundTransparency = 1
		button.ZIndex = 2
		Core.place(button, (i - 1) * (half + BUTTON_GAP), 0, half, text.buttonHeight)
		button.Parent = buttons
		local scale = BUTTON_RADIUS / ART.big
		local paintFace: (hovered: boolean) -> ()
		local label = Core.text(button, "Words", {
			font = F.heading,
			size = text.button,
			colour = if gold then INK else C.silverHi,
			tracking = BUTTON_TRACKING,
			z = 3,
		})
		label.label.Size = UDim2.fromScale(1, 1)
		label.set(if gold then LABELS.accept else LABELS.reject)
		if gold then
			Core.slice(button, ART, "glow", BUTTON_RADIUS, C.gold, 1 - BUTTON_GLOW, 1)
			local edge = BUTTON_RADIUS + 1
			Core.slice(button, ART, "rim", edge, C.goldRim, Core.rimTransparency(1, edge / ART.big, 1), 1, -1)
			local fill = Core.slice(button, ART, "fill", BUTTON_RADIUS, C.white, 0, 2)
			local fillGold = Core.gradient(fill, BUTTON_GOLD, nil, 90)
			local shine = Core.slice(button, ART, "rim", BUTTON_RADIUS, C.white, Core.rimTransparency(BUTTON_SHINE, scale, 1), 2)
			Core.gradient(shine, nil, SHINE_FADE, 90)
			paintFace = function(hovered: boolean)
				fillGold.Color = if hovered then BUTTON_GOLD_BRIGHT else BUTTON_GOLD
			end
		else
			Core.slice(button, ART, "fill", BUTTON_RADIUS, C.glass, 1 - REJECT_GLASS, 1)
			local rim = Core.slice(button, ART, "rim", BUTTON_RADIUS, C.silver, Core.rimTransparency(REJECT_RIM, scale, 1.5), 2)
			paintFace = function(hovered: boolean)
				rim.ImageColor3 = if hovered then C.goldRim else C.silver
				rim.ImageTransparency = Core.rimTransparency(if hovered then 1 else REJECT_RIM, scale, 1.5)
				label.label.TextColor3 = if hovered then C.goldHi else C.silverHi
			end
		end
		local ringRadius = BUTTON_RADIUS + RING_OUT
		local ring = Core.slice(button, ART, "rim", ringRadius, C.goldHi, 1, 3, -RING_OUT)
		ring.Name = "Ring"
		local cap = KeyCap.new(button, layout, 4, function(badge)
			badge.AnchorPoint = Vector2.new(0, 0.5)
			badge.Position = UDim2.new(0, CAP_LEFT, 0.5, 0)
		end, if gold then INK else nil, if gold then C.goldRim else nil)
		choices[i] = { button = button, ring = ring, label = label.label, cap = cap, gold = gold, paintFace = paintFace }
		button.Activated:Connect(function()
			onPick(i)
		end)
	end

	-- The stamp, over everything: as wide as its word.
	local stampEm = text.stamp * EM.heading
	local stamp = Core.frame(root, "Stamp", 6)
	stamp.AnchorPoint = Vector2.new(0.5, 0.5)
	stamp.Position = UDim2.fromScale(STAMP_AT.X, STAMP_AT.Y)
	stamp.Size = UDim2.fromOffset(0, math.round(stampEm * (1 + 2 * STAMP_PAD.Y) + 2 * STAMP_BORDER))
	stamp.Rotation = STAMP_TILT
	Core.slice(stamp, ART, "glow", STAMP_RADIUS, C.gold, 1 - STAMP_GLOW, 1)
	Core.slice(stamp, ART, "fill", STAMP_RADIUS, C.glass, 1 - STAMP_GLASS, 2)
	thickRim(stamp, STAMP_RADIUS, C.gold, STAMP_BORDER, 3)
	local stampRow = Core.frame(stamp, "Row", 4)
	stampRow.Size = UDim2.fromScale(1, 1)
	local stampList = list(stampRow, Enum.FillDirection.Horizontal, 0)
	stampList.HorizontalAlignment = Enum.HorizontalAlignment.Center
	autoLabel(stampRow, "Words", { font = F.heading, size = text.stamp, colour = C.goldHi, tracking = STAMP_TRACKING, z = 4 }, LABELS.stamp, 1)
	Fit.follow(stamp, stampList, "X", STAMP_PAD.X * stampEm + STAMP_BORDER)
	local stampScale = Instance.new("UIScale")
	stampScale.Parent = stamp

	local lookFade = Fade.new(plate.look)
	local bodyFade = Fade.new(body)
	local stampFade = Fade.new(stamp)

	local shownAt: number? = nil
	local stampedAt: number? = nil
	local focus: number? = nil
	local hover: number? = nil
	local mode: Keys.Mode = Keys.mode()

	local function paint()
		bodyFade.restyle(function()
			for i, choice in choices do
				local ringRadius = BUTTON_RADIUS + RING_OUT
				choice.ring.ImageTransparency = if focus == i then Core.rimTransparency(1, ringRadius / ART.big, RING_WIDTH) else 1
				choice.paintFace(hover == i)
				local key = if mode == "keyboard" then tostring(i)
					elseif mode == "gamepad" and focus == i then Keys.text(Enum.KeyCode.ButtonA)
					else nil
				choice.cap.set(key)
			end
		end)
	end
	for i, choice in choices do
		Core.pressable(choice.button, HOVER_SCALE, PRESS_SCALE, function(on)
			hover = if on then i elseif hover == i then nil else hover
			paint()
		end)
	end
	paint()

	return {
		show = function(at: number)
			shownAt = at
		end,
		setFocus = function(index: number?)
			if index ~= focus then
				focus = index
				paint()
			end
		end,
		setKeys = function(newMode: Keys.Mode)
			mode = newMode
			paint()
		end,
		stamp = function(at: number)
			stampedAt = at
		end,
		step = function(now: number, alpha: number)
			local t = if shownAt then Core.easeOut((now - shownAt) / TIMES.cardIn) else 0
			root.Position = UDim2.fromOffset(restX + layout.choices.slide * (1 - t), restY)
			local shown = t * alpha
			lookFade.set(shown)
			local landed = if stampedAt then Core.easeOut((now - stampedAt) / TIMES.stampIn) else 0
			bodyFade.set(shown * (1 - (1 - DIMMED) * landed))
			stampScale.Scale = Layout.STAMP_SCALE + (1 - Layout.STAMP_SCALE) * landed
			stampFade.set(shown * landed)
		end,
		destroy = function()
			root:Destroy()
		end,
	}
end

function Card.banner(group: Frame, layout: Layout.Layout): Banner
	local text = layout.text
	local box = layout.banner
	local plate = Core.plate(group, "QuestBanner", { radius = BANNER_RADIUS, edge = BANNER_EDGE, z = 6 })
	plate.setLook(LOOKS.banner)
	Core.place(plate.root, box.x, box.y, box.w, box.h)
	local words = Core.frame(plate.root, "Words", 2)
	words.Size = UDim2.fromScale(1, 1)
	local stack = list(words, Enum.FillDirection.Vertical, text.bannerGap)
	stack.HorizontalAlignment = Enum.HorizontalAlignment.Center
	local kind = Core.text(words, "Kind", { font = F.interBold, size = text.bannerKind, colour = C.gold, tracking = BANNER_KIND_TRACKING, z = 2 })
	kind.label.Size = UDim2.new(1, 0, 0, Layout.lineBox(text.bannerKind, EM.inter))
	kind.label.LayoutOrder = 1
	kind.set(LABELS.accepted)
	local name = goldName(
		words,
		"Name",
		text.bannerName,
		BANNER_NAME_TRACKING,
		Layout.lineBox(text.bannerName, EM.heading, BANNER_NAME_LINE),
		Enum.TextXAlignment.Center
	)
	name.label.LayoutOrder = 2
	local sub = Core.text(words, "Sub", { font = F.inter, size = text.bannerSub, colour = C.toneLight, z = 2 })
	sub.label.Size = UDim2.new(1, 0, 0, Layout.lineBox(text.bannerSub, EM.inter))
	sub.label.LayoutOrder = 3
	sub.set(LABELS.tracked)
	local fade = Fade.new(plate.root)
	local shownAt: number? = nil
	return {
		show = function(questName: string, at: number)
			name.set(questName)
			shownAt = at
		end,
		step = function(now: number, alpha: number)
			if shownAt == nil then
				fade.set(0)
				return
			end
			local age = now - shownAt
			local into = math.clamp(age / TIMES.bannerFade, 0, 1)
			local out = math.clamp((TIMES.banner - age) / TIMES.bannerFade, 0, 1)
			fade.set(math.min(into, out) * alpha)
			if age >= TIMES.banner then
				shownAt = nil
			end
		end,
	}
end

return Card
