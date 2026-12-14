--!strict
--[[
	Summary: the points to spend, said plainly with how to spend them, and the
	worn skills. A strip along the top on PC; a narrow column on the right on
	phones. A private part of SkillsController.

	  Summary.new(parent, strip) -> summary
	  summary.render(state)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)
local Ui = require(script:FindFirstAncestor("Client").Ui)
local Layouts = require(script.Parent.Layout)
local Looks = require(script.Parent.Looks)
local TabData = require(script.Parent.TabData)

local Glass = Ui.Glass
local Core = Glass.Core
local C = Glass.C
local F = Glass.F

local WAITING = "Waiting for your skills from the server…"
local SLOT_COUNT = #SkillTrees.SLOT_LEVELS + SkillTrees.PASS_SLOTS

export type Summary = { render: (state: TabData.State) -> () }

type SlotView = { icon: ImageLabel, lock: ImageLabel, note: Core.Text }

local Summary = {}

local function text(parent: Instance, name: string, font: Font, size: number, colour: Color3, alignX: Enum.TextXAlignment?): Core.Text
	return Core.text(parent, name, { font = font, size = size, colour = colour, alignX = alignX or Enum.TextXAlignment.Left, z = 3 })
end

local function hint(state: TabData.State, phone: boolean): string
	if not state.loaded then
		return WAITING
	elseif state.points > 0 then
		return if phone then "Tap + on a stat. Skills unlock at the marked rank." else "Press + on a stat to spend one. You get a point every level."
	end
	return `Your next one comes at level {state.level + 1}.`
end

function Summary.new(parent: Instance, strip: Layouts.Strip): Summary
	local box = strip.box
	local phone = strip.stacked
	local root: GuiObject
	if phone then
		root = Core.frame(parent, "Summary", 2)
	else
		root = Core.plate(parent, "Summary", { radius = 16, glass = 0.4, glow = false, z = 2 }).root
	end
	Core.place(root, box.x, box.y, box.w, box.h)
	local w, h = box.w, box.h

	-- the points
	local number = text(root, "Number", F.bold, strip.big, C.gold, if phone then nil else Enum.TextXAlignment.Center)
	local title = text(root, "Title", F.display, strip.title, C.title)
	local words = text(root, "Hint", F.body, strip.hint, C.toneLight)
	words.label.TextWrapped = true
	words.label.TextYAlignment = Enum.TextYAlignment.Top

	-- the worn slots, and what they are for
	local rowWidth = SLOT_COUNT * strip.slot + (SLOT_COUNT - 1) * strip.slotGap
	local slotsX = if phone then 0 else w - 14 - rowWidth
	local slotsY = if phone then h - strip.slot - 30 else (h - strip.slot) / 2
	local wornTitle = text(root, "WornTitle", F.display, strip.title - (if phone then 0 else 3), C.title, if phone then nil else Enum.TextXAlignment.Right)
	wornTitle.set("WORN SKILLS")
	local wornHint = text(root, "WornHint", F.body, strip.hint - (if phone then 0 else 1), C.toneLight, if phone then nil else Enum.TextXAlignment.Right)
	wornHint.set(if phone then "They work only while worn." else "Skills work only while worn")

	if phone then
		Core.place(number.label, 0, 0, w, strip.big + 6)
		Core.place(title.label, 0, strip.big + 6, w, strip.title + 4)
		Core.place(words.label, 0, strip.big + strip.title + 14, w, 3 * (strip.hint + 3))
		Core.place(wornTitle.label, 0, slotsY - strip.title - 8, w, strip.title + 4)
		Core.place(wornHint.label, 0, slotsY + strip.slot + 6, w, strip.hint + 4)
	else
		Core.place(number.label, 14, 0, 72, h)
		Core.place(title.label, 96, 14, 600, strip.title + 6)
		Core.place(words.label, 96, 16 + strip.title + 8, 640, strip.hint + 6)
		local labelRight = slotsX - 16
		Core.place(wornTitle.label, labelRight - 300, 16, 300, strip.title + 2)
		Core.place(wornHint.label, labelRight - 300, 18 + strip.title + 6, 300, strip.hint + 4)
	end

	local slots: { SlotView } = {}
	for i = 1, SLOT_COUNT do
		local plate = Core.plate(root, "Slot" .. i, { radius = if phone then 8 else 12, glass = 0.35, glow = false, z = 2 })
		Core.place(plate.root, slotsX + (i - 1) * (strip.slot + strip.slotGap), slotsY, strip.slot, strip.slot)
		local icon = Core.icon(plate.root, "skills", strip.slot * 0.5, C.text, 3)
		local lock = Core.icon(plate.root, "lock", strip.slot * 0.3, C.tone, 3)
		lock.Position = UDim2.fromScale(0.5, 0.38)
		local note = Core.text(plate.root, "Note", { font = F.semibold, size = math.max(8, math.round(strip.slot * 0.17)), colour = C.toneLight, z = 3 })
		Core.place(note.label, 0, strip.slot * 0.6, strip.slot, strip.slot * 0.28)
		slots[i] = { icon = icon, lock = lock, note = note }
	end

	local function render(state: TabData.State)
		number.set(if state.loaded then tostring(state.points) else "…")
		local plural = state.points ~= 1
		if phone then
			title.set(if plural then "SKILL POINTS" else "SKILL POINT")
		else
			title.set(if state.points == 0 then "NO SKILL POINTS TO SPEND" elseif plural then "SKILL POINTS TO SPEND" else "SKILL POINT TO SPEND")
		end
		words.set(hint(state, phone))
		for i, view in slots do
			local slot = state.slots[i]
			local open = slot ~= nil and slot.open
			local id: string? = if open then slot.skill else nil
			view.icon.Visible = id ~= nil
			view.lock.Visible = not open
			view.note.label.Visible = not open
			if id then
				local look = Looks.ICONS[id]
				Core.setIcon(view.icon, look.name)
				view.icon.Rotation = look.rotation
				view.icon.ImageColor3 = Looks.TREES[SkillTrees.nodes[id].tree].colour
			end
			if not open then
				view.note.set(if i <= #SkillTrees.SLOT_LEVELS then `LV {SkillTrees.SLOT_LEVELS[i]}` else "PASS")
			end
		end
	end

	return { render = render }
end

return Summary
