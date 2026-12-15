--!strict
--[[
	Objective: a run's card (a holdup, a set piece, a world event), as on the
	"HUD, the remaining pieces" canvas. It takes the tracked quest's place
	and shape while a run lasts: the run's title, the time left (red in the
	last half minute) over a gold line of what's left, then its steps, the
	one on now first ("Beat the guards 4/6"), done ones ticked, a warning
	for what you're carrying ("Carrying the strongbox").

	Data, from the server's hud bit (ScreenController.claimHud):
	  "Objective"  { title, icon?, timeLeft?, timeTotal?, steps = { { step, state, count? } } }
	               timeLeft: seconds (counted down here) or words ("Until dawn");
	               timeTotal: seconds, for the line; state "now" | "next" | "done" | "carry"

	A private part of Hud.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ClockWords = require(ReplicatedStorage.Shared.Util.ClockWords)
local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local Kit = require(script.Parent.Kit)

local Objective = {}

local C = Core.C
local F = Core.F

-- The card, in the canvas's PC pixels for 14 px rows (the tracked quest's).
local DESIGN_TEXT = 14
local RADIUS = 20
local EDGE = 5
local ICON_PER_TITLE = 1.15
local TITLE_GAP = 8
local TRACKING = 0.06
local TIME_ROOM = 56 -- kept right of the title for "12:40"
local LOW_SECONDS = 30
local ICON = "flag" -- when the run names no icon of its own
local LINE_TRACK_ALPHA = 0.2
local LINE_CORNER = 2
local STATES = { now = true, next = true, done = true, carry = true }

export type Objective = {
	set: (data: any?) -> (),
	update: (clock: number) -> (),
	active: () -> boolean,
}

function Objective.new(gui: Instance, layout: HudLayout.Layout): Objective
	local group = HudLayout.group(gui, layout.anchors.quest, layout)
	group.Name = "Objective"
	local q, o = layout.quest, layout.objective
	local k = layout.text.quest / DESIGN_TEXT
	local function px(n: number): number
		return math.round(n * k)
	end
	local card = Core.plate(group, "Run", { radius = px(RADIUS), edge = math.max(2, px(EDGE)), z = 2 })
	local root = card.root
	root.AnchorPoint = Vector2.new(1, 0)
	root.Position = UDim2.fromOffset(q.x + q.w, q.y)
	root.Size = UDim2.fromOffset(q.w, q.h)
	root.Visible = false

	local titleSize = layout.text.questTitle
	local iconSize = math.round(titleSize * ICON_PER_TITLE)
	local icon = Core.icon(root, ICON, iconSize, C.gold, 3)
	icon.Position = UDim2.fromOffset(o.pad + iconSize / 2, o.head + titleSize / 2)
	local title = Core.text(root, "Title", {
		font = F.display,
		size = titleSize,
		colour = C.silverHi,
		tracking = TRACKING,
		alignX = Enum.TextXAlignment.Left,
		z = 3,
	})
	local titleX = o.pad + iconSize + px(TITLE_GAP)
	title.label.Position = UDim2.fromOffset(titleX, o.head)
	title.label.Size = UDim2.fromOffset(q.w - titleX - o.pad - px(TIME_ROOM), titleSize)
	title.label.TextTruncate = Enum.TextTruncate.AtEnd
	local timeSize = layout.text.objectiveTime
	local time = Core.text(root, "Time", { font = F.bold, size = timeSize, colour = C.white, shadow = 0.5, alignX = Enum.TextXAlignment.Right, z = 3 })
	time.label.AnchorPoint = Vector2.new(1, 0)
	time.label.Position = UDim2.new(1, -o.pad, 0, o.head - 1)
	time.label.AutomaticSize = Enum.AutomaticSize.X
	time.label.Size = UDim2.fromOffset(0, timeSize)

	local track = Core.frame(root, "Line", 3)
	track.Position = UDim2.fromOffset(o.pad, o.line)
	track.Size = UDim2.new(1, -2 * o.pad, 0, o.bar)
	track.BackgroundColor3 = C.silver
	track.BackgroundTransparency = 1 - LINE_TRACK_ALPHA
	track.ClipsDescendants = true
	Core.corner(track, UDim.new(0, LINE_CORNER))
	local fill = Core.frame(track, "Fill", 3)
	fill.BackgroundColor3 = C.white
	fill.BackgroundTransparency = 0
	Core.corner(fill, UDim.new(0, LINE_CORNER))
	Core.gradient(fill, Kit.GOLD_FILL)

	local rows: { Kit.TickRow } = {}
	for i = 1, o.rows do
		local row = Kit.tickRow(root, layout.text.quest, k, 3)
		row.root.Position = UDim2.fromOffset(o.pad, o.first + (i - 1) * o.step)
		row.root.Size = UDim2.new(1, -2 * o.pad, 0, row.root.Size.Y.Offset)
		row.root.Visible = false
		rows[i] = row
	end

	local endsAt: number?, total: number? = nil, nil
	local shownTime: string? = nil

	local function paintTime(clock: number)
		local ends = endsAt
		if ends == nil then
			return
		end
		local left = math.max(0, ends - clock)
		local words = ClockWords.countdown(left)
		if words ~= shownTime then
			shownTime = words
			time.set(words)
			time.label.TextColor3 = if left < LOW_SECONDS then C.warn else C.white
		end
		local whole = total
		if whole and whole > 0 then
			fill.Size = UDim2.fromScale(math.clamp(left / whole, 0, 1), 1)
		end
	end

	return {
		set = function(data: any?)
			if type(data) ~= "table" or data.title == nil then
				root.Visible = false
				endsAt = nil
				return
			end
			root.Visible = true
			title.set(tostring(data.title))
			Core.setIcon(icon, Kit.icon(if type(data.icon) == "string" then data.icon else nil) or ICON)
			local clock = os.clock()
			local seconds = Kit.num(data.timeLeft)
			endsAt = if seconds then clock + seconds else nil
			total = Kit.num(data.timeTotal)
			track.Visible = seconds ~= nil and total ~= nil
			shownTime = nil
			if seconds then
				paintTime(clock)
			else
				time.set(if data.timeLeft ~= nil then tostring(data.timeLeft) else "")
				time.label.TextColor3 = C.white
			end
			local steps = if type(data.steps) == "table" then data.steps else {}
			for i, row in rows do
				local step = steps[i]
				local shown = type(step) == "table" and step.step ~= nil
				row.root.Visible = shown
				if shown then
					local state = if STATES[step.state] then step.state else "now"
					row.set(tostring(step.step), if step.count ~= nil then tostring(step.count) else nil, state)
				end
			end
		end,
		update = paintTime,
		active = function(): boolean
			return root.Visible
		end,
	}
end

return Objective
