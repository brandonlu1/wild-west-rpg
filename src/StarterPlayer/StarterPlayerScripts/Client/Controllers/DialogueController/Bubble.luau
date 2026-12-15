--!strict
--[[
	DialogueController.Bubble: the line's glass bubble along the bottom of the
	screen, the speaker's name plate over its corner and the NEXT button in it
	(the approved talk screen). A line types in through MaxVisibleGraphemes,
	so its words never move as they come. NEXT waits faded while a line
	types (pressing it shows the rest), then turns gold and breathes; on a
	talk's last line it says GOODBYE.

	  Bubble.new(group, layout, onNext) -> Bubble   group: the bottom-pinned HUD group
	  bubble.setSpeaker(speaker, role)
	  bubble.setLine(text)         the whole line, none of it shown yet
	  bubble.setShown(letters)
	  bubble.setNext(state, last)  "hidden" | "wait" | "ready"; last: GOODBYE
	  bubble.setSay(place?)        where the line sits and its size (a shop counter's,
	                               round its item); nil: the talk's own
	  bubble.setKeys(mode)         NEXT's key cap for Keys.mode()
	  bubble.enter(at)             rises in from os.clock() `at`; nil: not shown
	  bubble.step(now, dt, alpha)  alpha: the whole talk screen's
]]

local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local Keys = require(UiFolder.Keys)
local Fade = require(script.Parent.Fade)
local Fit = require(script.Parent.Fit)
local KeyCap = require(script.Parent.KeyCap)
local Layout = require(script.Parent.Layout)

local C = Core.C
local F = Core.F
local LABELS = Layout.LABELS
local LOOKS = Layout.LOOKS
local TIMES = Layout.TIMES

export type NextState = "hidden" | "wait" | "ready"
export type SayPlace = { left: number, top: number, right: number, size: number, pitch: number }

export type Bubble = {
	setSpeaker: (speaker: string, role: string) -> (),
	setLine: (text: string) -> (),
	setShown: (letters: number) -> (),
	setNext: (state: NextState, last: boolean) -> (),
	setSay: (place: SayPlace?) -> (),
	setKeys: (mode: Keys.Mode) -> (),
	enter: (at: number?) -> (),
	step: (now: number, dt: number, alpha: number) -> (),
}

local BUBBLE_EDGE = 6 -- the inner edge line's inset
local PLATE_EDGE = 4
local PLATE_RADIUS = 14
local NEXT_RADIUS = 14
local NAME_GAP = 5 -- between the role and the name
local ROLE_TRACKING = Layout.wordsTracking(0.24)
local NAME_TRACKING = Layout.headingTracking(0.05, "smallCaps")
local NEXT_TRACKING = Layout.headingTracking(0.14, "capitals")
local NEXT_GAP = 8 -- between NEXT's word and its chevron
local CAP_AT = Vector2.new(-9, -11) -- NEXT's key cap over its top-left corner
local SAY_COLOUR = Color3.fromHex("f4f5f7")
local SAY_SHADOW = 0.55 -- the line's dark outline, so it reads over a bright sky
local NUDGE = 3 -- px NEXT's chevron leans on with each breath
local NEXT_SETTLE = 12 -- how fast NEXT eases between its states (per second)
-- The ready glow breathes between these strengths every Layout.READY_PULSE seconds.
local BREATH_LOW, BREATH_HIGH = 0.2, 0.46

local Bubble = {}

function Bubble.new(group: Frame, layout: Layout.Layout, onNext: () -> ()): Bubble
	local text = layout.text
	-- Everything here rises in together; it fills the design-size group.
	local holder = Core.frame(group, "Talk", 2)
	holder.Size = UDim2.fromScale(1, 1)

	-- The bubble and the line.
	local box = layout.bubble
	local bubble = Core.plate(holder, "Bubble", { radius = text.bubbleRadius, edge = BUBBLE_EDGE, z = 1 })
	Core.place(bubble.root, box.x, box.y, box.w, box.h)
	local say = Instance.new("TextLabel")
	say.Name = "Say"
	say.BackgroundTransparency = 1
	say.FontFace = F.body
	say.TextColor3 = SAY_COLOUR
	say.TextWrapped = true
	say.TextXAlignment = Enum.TextXAlignment.Left
	say.TextYAlignment = Enum.TextYAlignment.Top
	say.MaxVisibleGraphemes = 0
	say.Text = ""
	say.ZIndex = 2
	local function placeSay(place: SayPlace)
		say.TextSize = place.size
		Layout.lineHeight(say, place.pitch)
		say.Position = UDim2.fromOffset(place.left, place.top)
		say.Size = UDim2.fromOffset(box.w - place.left - place.right, box.h - place.top)
	end
	local talkSay: SayPlace = {
		left = layout.say.left,
		top = layout.say.top,
		right = layout.say.right,
		size = text.say,
		pitch = text.sayLine,
	}
	placeSay(talkSay)
	local shadow = Core.stroke(say, C.night, 1, SAY_SHADOW)
	shadow.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	say.Parent = bubble.root
	-- The canvas's twinkle sits on the bubble's top-left corner, its box the icon's size.
	local twinkleSide = layout.icons.twinkle
	local twinkle = Core.sprite(bubble.root, "twinkle", twinkleSide, C.white, 2)
	twinkle.Size = UDim2.fromOffset(twinkleSide, twinkleSide)
	twinkle.Position = UDim2.fromOffset(twinkleSide / 2, twinkleSide / 2)

	-- The name plate over the bubble's top-left corner, as wide as the name.
	local plate = Core.plate(holder, "NamePlate", { radius = PLATE_RADIUS, edge = PLATE_EDGE, z = 3 })
	plate.root.Position = UDim2.fromOffset(layout.plate.x, layout.plate.y)
	plate.root.Size = UDim2.fromOffset(0, layout.plate.h)
	local words = Core.frame(plate.root, "Words", 2)
	words.Size = UDim2.fromScale(1, 1)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, text.platePad)
	pad.PaddingRight = UDim.new(0, text.platePad)
	pad.Parent = words
	local list = Instance.new("UIListLayout")
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.Padding = UDim.new(0, NAME_GAP)
	list.Parent = words
	Fit.follow(plate.root, list, "X", text.platePad)
	local role = Core.text(words, "Role", { font = F.bold, size = text.role, colour = C.gold, tracking = ROLE_TRACKING, z = 2 })
	role.label.AutomaticSize = Enum.AutomaticSize.X
	role.label.Size = UDim2.fromOffset(0, text.role)
	role.label.TextXAlignment = Enum.TextXAlignment.Left
	role.label.LayoutOrder = 1
	local name = Core.text(words, "Name", {
		font = F.heading,
		size = text.name,
		colour = C.silverHi,
		tracking = NAME_TRACKING,
		caps = true,
		z = 2,
	})
	name.label.AutomaticSize = Enum.AutomaticSize.X
	name.label.Size = UDim2.fromOffset(0, text.name)
	name.label.TextXAlignment = Enum.TextXAlignment.Left
	name.label.LayoutOrder = 2

	-- NEXT, inside the bubble's bottom-right.
	local nextBox = layout.next
	local nextPlate = Core.plate(holder, "Next", { radius = NEXT_RADIUS, edge = PLATE_EDGE, button = true, z = 4 })
	local nextButton = nextPlate.root :: TextButton
	Core.place(nextButton, nextBox.x, nextBox.y, nextBox.w, nextBox.h)
	local breath = Core.slice(nextButton, Core.Art.plate, "glow", NEXT_RADIUS, C.gold, 1, 1)
	breath.Name = "Breath"
	local row = Core.frame(nextButton, "Row", 2)
	row.Size = UDim2.fromScale(1, 1)
	local rowList = Instance.new("UIListLayout")
	rowList.FillDirection = Enum.FillDirection.Horizontal
	rowList.HorizontalAlignment = Enum.HorizontalAlignment.Center
	rowList.VerticalAlignment = Enum.VerticalAlignment.Center
	rowList.SortOrder = Enum.SortOrder.LayoutOrder
	rowList.Padding = UDim.new(0, NEXT_GAP)
	rowList.Parent = row
	local nextWord = Core.text(row, "Word", { font = F.heading, size = text.next, colour = C.silverHi, tracking = NEXT_TRACKING, z = 2 })
	nextWord.label.AutomaticSize = Enum.AutomaticSize.X
	nextWord.label.Size = UDim2.fromOffset(0, text.next)
	nextWord.label.LayoutOrder = 1
	-- The chevron sits in a slot the list places, so it can lean inside it.
	local chevronSide = layout.icons.chevron
	local chevronSlot = Core.frame(row, "Chevron", 2)
	chevronSlot.Size = UDim2.fromOffset(chevronSide, chevronSide)
	chevronSlot.LayoutOrder = 2
	local chevron = Core.icon(chevronSlot, "right", chevronSide, C.silverHi, 2)
	local nextCap = KeyCap.new(nextButton, layout, 5, function(badge)
		badge.Position = UDim2.fromOffset(CAP_AT.X, CAP_AT.Y)
	end)

	local holderFade = Fade.new(holder, nextButton)
	local nextFade = Fade.new(nextButton, breath)

	local enterAt: number? = nil
	local nextState: NextState = "hidden"
	local nextShown = 0 -- eases toward the state's strength
	local readyAt = 0
	local hovered = false
	local lastRise = -1

	local function paintNext()
		local ready = nextState == "ready"
		nextFade.restyle(function()
			nextPlate.setLook(if ready then LOOKS.ready elseif hovered then LOOKS.hover else "idle")
			local ink = if hovered then C.goldHi elseif ready then C.gold else C.silverHi
			nextWord.label.TextColor3 = ink
			chevron.ImageColor3 = ink
		end)
	end

	Core.pressable(nextButton, 1.04, 0.96, function(on)
		hovered = on
		paintNext()
	end)
	nextButton.Activated:Connect(onNext)

	return {
		setSpeaker = function(speaker: string, roleText: string)
			name.set(speaker)
			role.set(roleText)
		end,
		setLine = function(line: string)
			say.MaxVisibleGraphemes = 0
			say.Text = line
		end,
		setShown = function(letters: number)
			say.MaxVisibleGraphemes = letters
		end,
		setNext = function(state: NextState, last: boolean)
			nextWord.set(if last then LABELS.goodbye else LABELS.next)
			if state ~= nextState then
				if state == "ready" then
					readyAt = os.clock()
				end
				nextState = state
				paintNext()
			end
		end,
		setSay = function(place: SayPlace?)
			placeSay(place or talkSay)
		end,
		setKeys = function(mode: Keys.Mode)
			nextFade.restyle(function()
				nextCap.set(if mode == "keyboard"
					then Keys.text(Enum.KeyCode.Space)
					elseif mode == "gamepad" then Keys.text(Enum.KeyCode.ButtonA)
					else nil)
			end)
		end,
		enter = function(at: number?)
			enterAt = at
		end,
		step = function(now: number, dt: number, alpha: number)
			local risen = if enterAt then Core.easeOut((now - enterAt) / TIMES.bubbleIn) else 0
			if risen ~= lastRise then
				lastRise = risen
				holder.Position = UDim2.fromOffset(0, layout.rise * (1 - risen))
			end
			local shown = risen * alpha
			holderFade.set(shown)
			local goal = if nextState == "ready" then 1 elseif nextState == "wait" then Layout.WAIT_ALPHA else 0
			nextShown += (goal - nextShown) * math.min(1, dt * NEXT_SETTLE)
			if math.abs(goal - nextShown) < 0.01 then
				nextShown = goal
			end
			nextFade.set(shown * nextShown)
			local wave = 0
			if nextState == "ready" then
				wave = 0.5 - 0.5 * math.cos(2 * math.pi * (now - readyAt) / Layout.READY_PULSE)
			end
			local breathing = if nextState == "ready" then BREATH_LOW + (BREATH_HIGH - BREATH_LOW) * wave else 0
			breath.ImageTransparency = 1 - breathing * shown * nextShown
			chevron.Position = UDim2.new(0.5, NUDGE * wave, 0.5, 0)
		end,
	}
end

return Bubble
