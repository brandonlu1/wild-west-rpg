--!strict
--[[
	List: one skill tree's panel on the Skills tab: its stats in climbing
	order, one Row each, every skill on the track of the stat that unlocks it.
	PC heads it with the tree's line, how skills unlock and its reset; a tree
	with nothing in it yet says what it waits for. A private part of
	SkillsController.

	  List.new(parent, treeId, layout, actions) -> list
	  list.root                 the panel (one tree shows at a time)
	  list.render(state, now)   every row from the tab's State; now is os.clock()
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)
local Ui = require(script:FindFirstAncestor("Client").Ui)
local Layouts = require(script.Parent.Layout)
local Looks = require(script.Parent.Looks)
local Respec = require(script.Parent.Respec)
local Row = require(script.Parent.Row)
local TabData = require(script.Parent.TabData)

local Glass = Ui.Glass
local Core = Glass.Core
local C = Glass.C
local F = Glass.F

local HOW_SKILLS_UNLOCK = "Every point goes into a stat. A skill unlocks by itself when its stat reaches its mark."

export type Actions = Row.Actions
export type List = { root: GuiObject, render: (state: TabData.State, now: number) -> () }

local List = {}

-- The tree's stats in climbing order, each with the skill on its track (one at most, for now).
local function statsOf(treeId: string): { { stat: string, skill: string? } }
	local order = SkillTrees.trees[treeId :: SkillTrees.TreeId].order
	local skillOn: { [string]: string } = {}
	for _, id in order do
		local node = SkillTrees.nodes[id]
		if node.kind ~= "stat" then
			local stat = next(node.needs or {})
			assert(stat and SkillTrees.nodes[stat].kind == "stat", `SkillsController.List: {id} isn't on a stat's track`)
			assert(skillOn[stat] == nil, `SkillsController.List: {stat}'s track holds one skill, not {skillOn[stat]} and {id}`)
			skillOn[stat] = id
		end
	end
	local stats = {}
	for _, id in order do
		if SkillTrees.nodes[id].kind == "stat" then
			table.insert(stats, { stat = id, skill = skillOn[id] })
		end
	end
	return stats
end

-- A tree with nothing to learn yet: its icon, a lock and what it waits for.
local function drawLater(root: GuiObject, look: Looks.TreeLook, r: Layouts.Rows)
	local size = if r.stacked then 40 else 72
	local holder = Core.frame(root, "Later", 2)
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Position = UDim2.fromScale(0.5, 0.5)
	holder.Size = UDim2.new(1, -24, 0, size * 2.4)
	local big = Core.icon(holder, look.icon, size, look.colour, 2)
	big.Position = UDim2.fromScale(0.5, 0.3)
	big.ImageTransparency = 0.55
	local lock = Core.icon(holder, "lock", size * 0.4, C.toneLight, 3)
	lock.Position = UDim2.new(0.5, size * 0.4, 0.3, size * 0.4)
	local words = Core.text(holder, "Words", { font = F.body, size = r.line + 2, colour = C.toneLight, z = 2 })
	words.label.Position = UDim2.fromScale(0, 0.7)
	words.label.Size = UDim2.fromScale(1, 0.3)
	words.label.TextWrapped = true
	words.set(look.later or "Nothing to learn here yet.")
end

function List.new(parent: Instance, treeId: string, layout: Layouts.Layout, actions: Actions): List
	local r = layout.rows
	local box = layout.list
	local look = Looks.TREES[treeId]
	local plate = Core.plate(parent, treeId, { radius = if layout.phone then 14 else 16, glass = 0.3, glow = false, z = 1 })
	local root = plate.root
	Core.place(root, box.x, box.y, box.w, box.h)

	local stats = statsOf(treeId)
	if #stats == 0 then
		drawLater(root, look, r)
		return { root = root, render = function() end }
	end

	local respec: Respec.Respec? = nil
	if r.head > 0 then
		local resetSize = assert(r.reset, "SkillsController.List: a heading needs its reset's size")
		local textWidth = box.w - 2 * r.pad - resetSize.X - 16
		local about = Core.text(root, "About", { font = F.semibold, size = r.about, colour = C.text, alignX = Enum.TextXAlignment.Left, z = 3 })
		Core.place(about.label, r.pad, r.pad, textWidth, r.about + 6)
		about.set(look.about)
		local hint = Core.text(root, "Hint", { font = F.body, size = r.hint, colour = C.toneLight, alignX = Enum.TextXAlignment.Left, z = 3 })
		Core.place(hint.label, r.pad, r.pad + r.about + 8, textWidth, r.hint + 4)
		hint.set(HOW_SKILLS_UNLOCK)
		local at = { x = box.w - r.pad - resetSize.X, y = r.pad + (r.head - r.pad - resetSize.Y) / 2, w = resetSize.X, h = resetSize.Y }
		respec = Respec.new(root, at, "column", actions.reset)
	end

	local scroller = Instance.new("ScrollingFrame")
	scroller.Name = "Rows"
	scroller.BackgroundTransparency = 1
	scroller.BorderSizePixel = 0
	scroller.ZIndex = 2
	scroller.Position = UDim2.fromOffset(r.pad, r.head + r.pad)
	scroller.Size = UDim2.fromOffset(box.w - 2 * r.pad, box.h - r.head - 2 * r.pad)
	scroller.ScrollingDirection = Enum.ScrollingDirection.Y
	scroller.ScrollBarThickness = if layout.phone then 3 else 4
	scroller.ScrollBarImageColor3 = C.tone
	scroller.Parent = root
	-- phones may scroll, so their rows leave room for the bar
	local width = box.w - 2 * r.pad - (if layout.phone then 6 else 0)

	local rows: { Row.Row } = {}
	local y = 0
	for _, entry in stats do
		table.insert(rows, Row.new(scroller, entry.stat, entry.skill, r, width, y, look.colour, actions))
		y += r.height + r.gap
	end
	scroller.CanvasSize = UDim2.fromOffset(0, y - r.gap)

	local function render(state: TabData.State, now: number)
		local worn: { [string]: boolean } = {}
		for _, slot in state.slots do
			if slot.open and slot.skill then
				worn[slot.skill] = true
			end
		end
		for _, row in rows do
			row.render(state, now, worn)
		end
		if respec then
			local spent = 0
			for _, entry in stats do
				spent += state.ranks[entry.stat] or 0
			end
			respec.render(treeId, if state.loaded then spent else 0, state.respec)
		end
	end

	return { root = root, render = render }
end

return List
