--!strict
--[[
	DialogueController.Answers: the player's answers, stacked over the
	bubble's right end under a YOUR ANSWER head (the approved talk screen):
	two to four glass buttons that slide in one after another. On a keyboard
	the number keys pick (their caps show the numbers); a gamepad moves a
	highlight and A picks it (its cap sits on the highlighted one).

	  Answers.new(group, layout, onPick) -> Answers   group: pinned bottom right
	  answers.show(texts, at)    builds them, coming in from os.clock() `at`
	  answers.clear()            gone at once
	  answers.count() -> number  how many show
	  answers.setFocus(index?)   the highlight (nil: none)
	  answers.setKeys(mode)
	  answers.step(now, alpha)   alpha: the whole talk screen's
]]

local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local Keys = require(UiFolder.Keys)
local Fade = require(script.Parent.Fade)
local KeyCap = require(script.Parent.KeyCap)
local Layout = require(script.Parent.Layout)

local C = Core.C
local F = Core.F
local TIMES = Layout.TIMES

local RADIUS = 16
local EDGE = 4 -- the inner edge line's inset
local CAP_LEFT = 14 -- the key cap's left edge in an answer
local TEXT_RIGHT = 16 -- room kept after an answer's words
local HOVER_SCALE = 1.03
local HEAD_GAP = 10 -- between the head's star and its words
local HEAD_TRACKING = Layout.headingTracking(0.2, "capitals")
local HEAD_SHADOW = 0.5 -- the head is over the open world

type Row = { button: TextButton, plate: Core.Plate, label: TextLabel, cap: KeyCap.KeyCap, fade: Fade.Fade, x: number, y: number }

export type Answers = {
	show: (texts: { string }, at: number) -> (),
	clear: () -> (),
	count: () -> number,
	setFocus: (index: number?) -> (),
	setKeys: (mode: Keys.Mode) -> (),
	step: (now: number, alpha: number) -> (),
}

local Answers = {}

function Answers.new(group: Frame, layout: Layout.Layout, onPick: (index: number) -> ()): Answers
	local spec = layout.choices
	local text = layout.text

	-- The head: a gold star and YOUR ANSWER, on one line-height-1 row at the head's top, as on the canvas.
	local head = Core.frame(group, "AnswersHead", 3)
	local headLine = Layout.lineBox(text.choiceHead, Layout.EM.heading)
	local starSide = layout.icons.star
	local star = Core.sprite(head, "star", starSide, C.gold, 1)
	star.Size = UDim2.fromOffset(starSide, starSide) -- the canvas sizes the star's box, not its shape
	star.Position = UDim2.new(0, starSide / 2, 0.5, 0)
	local headWords = Core.text(head, "Words", {
		font = F.heading,
		size = text.choiceHead,
		colour = C.silverHi,
		tracking = HEAD_TRACKING,
		shadow = HEAD_SHADOW,
		z = 1,
	})
	headWords.label.TextXAlignment = Enum.TextXAlignment.Left
	headWords.label.Position = UDim2.fromOffset(starSide + HEAD_GAP, 0)
	headWords.label.Size = UDim2.new(1, -(starSide + HEAD_GAP), 1, 0)
	headWords.set(Layout.LABELS.answers)
	local headFade = Fade.new(head)

	local rows: { Row } = {}
	local shownAt = 0
	local focus: number? = nil
	local hover: number? = nil
	local mode: Keys.Mode = Keys.mode()

	local function capText(i: number): string?
		if mode == "keyboard" then
			return tostring(i)
		elseif mode == "gamepad" and focus == i then
			return Keys.text(Enum.KeyCode.ButtonA)
		end
		return nil
	end

	local function paint(i: number)
		local row = rows[i]
		local lit = focus == i or hover == i
		row.fade.restyle(function()
			row.plate.setLook(if focus == i then "selected" elseif hover == i then Layout.LOOKS.hover else "idle")
			row.label.TextColor3 = if lit then C.goldHi else C.text
			row.cap.set(capText(i))
		end)
		local scale = row.button:FindFirstChildOfClass("UIScale")
		if scale and focus == i then
			scale.Scale = HOVER_SCALE
		end
	end

	local function clear()
		for _, row in rows do
			row.button:Destroy()
		end
		table.clear(rows)
		focus, hover = nil, nil
		headFade.set(0)
	end

	return {
		show = function(texts: { string }, at: number)
			clear()
			shownAt = at
			mode = Keys.mode()
			local n = #texts
			local firstTop = spec.bottom - n * spec.h - (n - 1) * spec.gap
			Core.place(head, spec.x, firstTop - spec.head, spec.w, headLine)
			for i, words in texts do
				local y = spec.bottom - (n - i + 1) * spec.h - (n - i) * spec.gap
				local plate = Core.plate(group, `Answer{i}`, { radius = RADIUS, edge = EDGE, button = true, z = 3 })
				local button = plate.root :: TextButton
				Core.place(button, spec.x, y, spec.w, spec.h)
				local label = Core.text(button, "Words", { font = F.interSemibold, size = text.choice, colour = C.text, z = 2 }).label
				label.TextXAlignment = Enum.TextXAlignment.Left
				label.TextWrapped = true
				label.LineHeight = text.choiceLine / text.choice
				label.TextTruncate = Enum.TextTruncate.AtEnd
				label.Position = UDim2.fromOffset(text.choiceLeft, 0)
				label.Size = UDim2.new(1, -(text.choiceLeft + TEXT_RIGHT), 1, 0)
				label.Text = words
				local cap = KeyCap.new(button, layout, 3, function(badge)
					badge.AnchorPoint = Vector2.new(0, 0.5)
					badge.Position = UDim2.new(0, CAP_LEFT, 0.5, 0)
				end)
				local row: Row = {
					button = button,
					plate = plate,
					label = label,
					cap = cap,
					fade = Fade.new(button),
					x = button.Position.X.Offset,
					y = button.Position.Y.Offset,
				}
				rows[i] = row
				paint(i)
				Core.pressable(button, HOVER_SCALE, 0.97, function(on)
					hover = if on then i elseif hover == i then nil else hover
					paint(i)
				end)
				button.Activated:Connect(function()
					onPick(i)
				end)
			end
		end,
		clear = clear,
		count = function()
			return #rows
		end,
		setFocus = function(index: number?)
			if index == focus then
				return
			end
			local was = focus
			focus = index
			for i in rows do
				if i == was or i == index then
					paint(i)
				end
			end
			if was and rows[was] then
				local scale = rows[was].button:FindFirstChildOfClass("UIScale")
				if scale then
					scale.Scale = 1
				end
			end
		end,
		setKeys = function(newMode: Keys.Mode)
			mode = newMode
			for i in rows do
				paint(i)
			end
		end,
		step = function(now: number, alpha: number)
			if #rows == 0 then
				return
			end
			for i, row in rows do
				local t = Core.easeOut((now - shownAt - (i - 1) * TIMES.choiceStagger) / TIMES.choiceIn)
				row.button.Position = UDim2.fromOffset(row.x + spec.slide * (1 - t), row.y)
				row.fade.set(t * alpha)
				if i == 1 then
					headFade.set(t * alpha)
				end
			end
		end,
	}
end

return Answers
