--!strict
--[[
	DailyView: today's three jobs as cards, claimed here. A private part of
	QuestController.

	  DailyView.draw(root, layout, cards, actions)
]]

local Ui = require(script:FindFirstAncestor("Client").Ui)
local Layouts = require(script.Parent.Layout)
local Parts = require(script.Parent.Parts)

local Glass = Ui.Glass
local Core = Glass.Core
local C = Glass.C
local F = Glass.F

export type Actions = {
	claim: (quest: string) -> (),
	map: (place: string) -> (),
	star: (quest: string, tracked: boolean) -> (),
}

local CARDS = 3

local DailyView = {}

local function card(root: Instance, layout: Layouts.Layout, data: any, x: number, width: number, actions: Actions)
	local spec = layout.daily
	local height = layout.h - spec.top - spec.foot
	local panel = Parts.panel(root, data.quest, x, spec.top, width, height)
	local pad = if layout.phone then 10 else 24
	local inner = width - 2 * pad
	local centre = Enum.TextXAlignment.Center
	local y = if layout.phone then 8 else 26

	if spec.medal > 0 then
		local medal = Core.plate(panel, "Medal", { radius = spec.medal / 2, round = true, glow = false, z = 2 })
		Parts.spot(medal.root, (width - spec.medal) / 2, y, spec.medal, spec.medal)
		Core.icon(medal.root, data.icon or "quests", spec.medal * 0.5, C.gold, 3)
		y += spec.medal + 12
		Parts.text(panel, "DAILY JOB", pad, y, inner, 18, { font = F.bold, size = 13, colour = C.toneLight, alignX = centre })
		y += 22
	end
	local titleHeight = if layout.phone then 2 * (spec.title + 2) else spec.title + 8
	-- on a phone the name wraps, clear of the star in the corner
	Parts.text(panel, data.name, pad, y, if layout.phone then inner - 24 else inner, titleHeight, {
		font = F.display,
		size = spec.title,
		colour = C.title,
		alignX = if layout.phone then Enum.TextXAlignment.Left else centre,
		wrap = layout.phone,
	})
	y += titleHeight + 4
	if spec.about then
		Parts.text(panel, data.about, pad, y, inner, 2 * (spec.text + 4), { size = spec.text, colour = C.sub, wrap = true, alignX = centre })
		y += 2 * (spec.text + 4) + 18
	end
	for _, goal in data.goals do
		Parts.text(panel, goal.label, pad, y, inner - 70, spec.text + 6, { size = spec.text })
		Parts.text(panel, `{goal.have} / {goal.need}`, width - pad - 70, y, 70, spec.text + 6, {
			font = F.semibold,
			size = spec.text,
			alignX = Enum.TextXAlignment.Right,
		})
		y += spec.text + 10
		Parts.meter(panel, pad, y, inner, if layout.phone then 6 else 9, goal.have / goal.need, C.gold)
		y += if layout.phone then 14 else 26
	end
	Parts.chips(panel, data.rewards, pad, y, inner, spec.text - 1, true)

	local bottom = height - spec.button - (if layout.phone then 8 else 24)
	if data.status == "claimed" then
		Parts.text(panel, "CLAIMED", pad, bottom, inner, spec.button, { font = F.display, size = spec.title, colour = C.gold, alignX = centre })
		return
	end
	if data.status == "ready" then
		Parts.button(panel, "CLAIM", "primary", pad, bottom, inner, spec.button, function()
			actions.claim(data.quest)
		end)
	elseif data.where then
		Parts.button(panel, "SHOW ON MAP", "secondary", pad, bottom, inner, spec.button, function()
			actions.map(data.where)
		end)
	end
	local star = if layout.phone then 34 else 44
	Parts.star(panel, width - star - 2, 2, star, data.tracked, function()
		actions.star(data.quest, data.tracked)
	end)
end

function DailyView.draw(root: Instance, layout: Layouts.Layout, cards: { any }, actions: Actions)
	local width = math.floor((layout.w - (CARDS - 1) * layout.gap) / CARDS)
	for i, data in cards do
		card(root, layout, data, (i - 1) * (width + layout.gap), width, actions)
	end
end

return DailyView
