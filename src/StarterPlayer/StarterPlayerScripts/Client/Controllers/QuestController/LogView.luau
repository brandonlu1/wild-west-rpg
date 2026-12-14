--!strict
--[[
	LogView: the list and detail of the Story and My Quests views. A private
	part of QuestController.

	  LogView.draw(root, layout, view, actions) -> the list's scroller
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Story = require(ReplicatedStorage.Shared.Tables.Story)
local Ui = require(script:FindFirstAncestor("Client").Ui)
local Entries = require(script.Parent.Entries)
local Layouts = require(script.Parent.Layout)
local Parts = require(script.Parent.Parts)

local Glass = Ui.Glass
local Core = Glass.Core
local C = Glass.C
local F = Glass.F

local STORY_COLOUR = Color3.fromHex("ffc94a")
local JOB_COLOUR = Color3.fromHex("6fb7ff")
local ROW_PAD = 3 -- room for a row's hover, which a scroller clips
local HINT_WORDS = "More work is posted on the job board in Dustwater."
local NO_JOBS = "You haven't taken a job yet.\n\nThe job board stands on the square in Dustwater: take a job there and it shows up here."

export type View = {
	entries: { Entries.Entry },
	picked: string?,
	armed: string?, -- the quest waiting for a second press on Abandon
	board: boolean, -- the job board hint under the list
}
export type Actions = {
	pick: (key: string) -> (),
	star: (quest: string, tracked: boolean) -> (),
	map: (place: string) -> (),
	board: () -> (),
	abandon: (quest: string) -> (),
}

local LogView = {}

local function row(scroller: Instance, layout: Layouts.Layout, entry: Entries.Entry, order: number, view: View, actions: Actions)
	local spec = layout.list
	local detail = entry.detail :: Entries.Detail
	local key = entry.key :: string
	local width = spec.w - 2 * ROW_PAD - 6
	local plate = Core.plate(scroller, key, { radius = if layout.phone then 9 else 12, glass = 0.3, glow = false, button = true })
	local button = plate.root :: TextButton
	button.Size = UDim2.fromOffset(width, spec.row)
	button.LayoutOrder = order
	plate.setLook(if view.picked == key then "selected" else "idle")
	button.Activated:Connect(function()
		actions.pick(key)
	end)

	local left = if layout.phone then 10 else 16
	local gem = Core.frame(button, "Gem", 3)
	gem.BackgroundTransparency = if entry.faded then 0.7 else 0
	gem.BackgroundColor3 = if detail.story then STORY_COLOUR else JOB_COLOUR
	gem.AnchorPoint = Vector2.new(0.5, 0.5)
	gem.Rotation = 45
	gem.Position = UDim2.fromOffset(left, spec.row / 2)
	gem.Size = UDim2.fromOffset(9, 9)

	local quest = detail.quest
	local words = left + (if layout.phone then 12 else 18)
	local starSize = if quest then spec.row else 0
	local badge = if quest and detail.ready then (if layout.phone then 46 else 60) else 0
	local room = width - words - starSize - badge - 4
	local nameHeight = spec.name + 4
	local top = (spec.row - nameHeight - spec.line - 4) / 2
	Parts.text(button, entry.name or "", words, top, room, nameHeight, {
		font = F.semibold,
		size = spec.name,
		colour = if entry.faded then C.toneLight else C.text,
	})
	Parts.text(button, entry.line or "", words, top + nameHeight + 1, room, spec.line + 3, { size = spec.line, colour = C.toneLight })
	if badge > 0 then
		Parts.text(button, "READY", width - starSize - badge - 2, 0, badge, spec.row, {
			font = F.bold,
			size = spec.line,
			colour = C.gold,
			alignX = Enum.TextXAlignment.Right,
		})
	end
	if quest then
		Parts.star(button, width - starSize, 0, starSize, detail.tracked, function()
			actions.star(quest, detail.tracked)
		end)
	end
end

local function buttons(panel: Instance, layout: Layouts.Layout, detail: Entries.Detail, view: View, actions: Actions, top: number)
	local size = layout.detail.button
	local x = layout.detail.pad
	local function add(content: string, kind: string, press: () -> ())
		Parts.button(panel, content, kind, x, top, size.X, size.Y, press)
		x += size.X + layout.gap
	end
	local quest, where = detail.quest, detail.where
	if quest then
		add(if detail.tracked then "UNTRACK" else "TRACK", if detail.tracked then "secondary" else "primary", function()
			actions.star(quest, detail.tracked)
		end)
	end
	if where then
		add("SHOW ON MAP", "secondary", function()
			actions.map(where)
		end)
	end
	if quest and detail.canAbandon then
		add(if view.armed == quest then "SURE?" else "ABANDON", "danger", function()
			actions.abandon(quest)
		end)
	end
end

-- The act's chapters as pips, this one lit.
local function pips(panel: Instance, layout: Layouts.Layout, chapter: number, x: number, y: number)
	local side = if layout.phone then 6 else 9
	for i = 1, #Story.chapters do
		local pip = Core.frame(panel, "Pip", 3)
		pip.BackgroundTransparency = if i <= chapter then 0 else 0.75
		pip.BackgroundColor3 = if i == chapter then STORY_COLOUR else C.silver
		pip.AnchorPoint = Vector2.new(0.5, 0.5)
		pip.Rotation = 45
		pip.Position = UDim2.fromOffset(x + (i - 1) * (side + 7) + side / 2, y)
		pip.Size = UDim2.fromOffset(side, side)
	end
end

local function describe(panel: Instance, layout: Layouts.Layout, detail: Entries.Detail, width: number, height: number, view: View, actions: Actions)
	local spec = layout.detail
	local pad = spec.pad
	local inner = width - 2 * pad
	local y = if layout.phone then 6 else 18

	Parts.text(panel, detail.kind, pad, y, inner, spec.kind + 4, {
		font = F.bold,
		size = spec.kind,
		colour = if detail.story then STORY_COLOUR else JOB_COLOUR,
	})
	y += spec.kind + 6
	Parts.text(panel, detail.name, pad, y, inner, spec.title + 6, { font = F.display, size = spec.title, colour = C.title })
	y += spec.title + (if layout.phone then 8 else 16)
	if detail.chapter then
		pips(panel, layout, detail.chapter, pad, y + 4)
		y += if layout.phone then 14 else 26
	end
	local aboutHeight = spec.aboutLines * (spec.about + 3)
	Parts.text(panel, detail.about, pad, y, inner, aboutHeight, { size = spec.about, colour = C.sub, wrap = true })
	y += aboutHeight + (if layout.phone then 4 else 16)

	if #detail.goals > 0 then
		if spec.headings then
			Parts.text(panel, "OBJECTIVES", pad, y, inner, 20, { font = F.bold, size = spec.kind, colour = C.toneLight })
			y += 26
		end
		for _, goal in detail.goals do
			local met = goal.have >= goal.need
			local mark = Core.icon(panel, if met then "check" else "right", spec.text, if met then C.gold else C.toneLight, 3)
			mark.Position = UDim2.fromOffset(pad + spec.text / 2, y + spec.goal / 2)
			Parts.text(panel, goal.label, pad + spec.text + 10, y, inner * 0.6, spec.goal, {
				size = spec.text,
				colour = if met then C.toneLight else C.text,
			})
			if goal.need > 1 then
				Parts.text(panel, `{goal.have} / {goal.need}`, width - pad - 100, y, 100, spec.goal, {
					font = F.semibold,
					size = spec.text,
					alignX = Enum.TextXAlignment.Right,
				})
			end
			y += spec.goal
		end
	end
	if detail.ready then
		Parts.text(panel, detail.ready, pad, y, inner, spec.goal, { font = F.semibold, size = spec.text, colour = C.gold })
		y += spec.goal
	end
	if #detail.rewards > 0 then
		y += if layout.phone then 4 else 14
		if spec.headings then
			Parts.text(panel, "REWARDS", pad, y, inner, 20, { font = F.bold, size = spec.kind, colour = C.toneLight })
			y += 28
		end
		Parts.chips(panel, detail.rewards, pad, y, inner, spec.chip)
	end
	buttons(panel, layout, detail, view, actions, height - spec.button.Y - (if layout.phone then 8 else 20))
end

function LogView.draw(root: Instance, layout: Layouts.Layout, view: View, actions: Actions): ScrollingFrame
	local spec = layout.list
	local hint = if view.board and not layout.phone then spec.foot else 0
	local scroller = Parts.scroller(root, "Log", 0, spec.top, spec.w, layout.h - spec.top - hint)
	local order = Instance.new("UIListLayout")
	order.SortOrder = Enum.SortOrder.LayoutOrder
	order.Padding = UDim.new(0, if layout.phone then 4 else 6)
	order.Parent = scroller
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, ROW_PAD)
	pad.PaddingBottom = UDim.new(0, ROW_PAD)
	pad.PaddingLeft = UDim.new(0, ROW_PAD)
	pad.Parent = scroller

	local shown: Entries.Detail? = nil
	for i, entry in view.entries do
		if entry.header then
			local header = Core.frame(scroller, "Header", 2)
			header.LayoutOrder = i
			header.Size = UDim2.fromOffset(spec.w - 12, spec.group)
			Parts.text(header, entry.header, 4, 0, spec.w - 20, spec.group, { font = F.bold, size = spec.line, colour = C.toneLight })
		else
			row(scroller, layout, entry, i, view, actions)
			if entry.key == view.picked then
				shown = entry.detail
			end
		end
	end

	local left = spec.w + layout.gap
	local width, height = layout.w - left, layout.h - layout.detail.top
	local panel = Parts.panel(root, "Detail", left, layout.detail.top, width, height)
	if shown then
		describe(panel, layout, shown, width, height, view, actions)
	else
		Parts.text(panel, NO_JOBS, 30, 0, width - 60, height, {
			size = layout.detail.about,
			colour = C.sub,
			wrap = true,
			alignX = Enum.TextXAlignment.Center,
			alignY = Enum.TextYAlignment.Center,
		})
	end

	if view.board then
		if layout.phone then
			local holder = Core.frame(scroller, "Board", 2)
			holder.LayoutOrder = #view.entries + 1
			holder.Size = UDim2.fromOffset(spec.w - 12, 38)
			Parts.button(holder, "FIND THE JOB BOARD", "secondary", 0, 2, spec.w - 14, 34, actions.board)
		else
			local y = layout.h - spec.foot + 10
			Parts.text(root, HINT_WORDS, 4, y, spec.w - 170, spec.foot - 10, { size = spec.line, colour = C.toneLight })
			Parts.button(root, "SHOW ON MAP", "secondary", spec.w - 156, y + 4, 150, 38, actions.board)
		end
	end
	return scroller
end

return LogView
