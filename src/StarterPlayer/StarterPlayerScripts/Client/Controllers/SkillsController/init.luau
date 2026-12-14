--!strict
--[[
	SkillsController (client)
	The Skills tab's page in the menu shell (K). Each skill tree is a list
	read top-down (Column): every stat is a row saying what it gives now and
	at its next rank, with a + that spends a point on it; skills sit under
	the stat that opens them, with Learn and Wear. The points and the worn
	skills are along the top (Summary). PC shows the columns side by side;
	phones show one, picked from a rail down the left (Rail).

	Architecture: UI (client side).
	Flow: ScreenController (the tab and its data) -> SkillsController -> UiIntents
	      (Skills.AddRank, RemoveRank, Assign, ClearSlot, Respec) -> Server Progression/Skills

	The server decides everything and answers each change with the whole tab
	again (UiBridge.set), so nothing here changes the ranks itself. A skill
	learned while a slot is free is worn at once.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)
local Ui = require(script.Parent.Parent.Ui)
local Column = require(script.Column)
local Layouts = require(script.Layout)
local Rail = require(script.Rail)
local Respec = require(script.Respec)
local Summary = require(script.Summary)
local TabData = require(script.TabData)

local SkillsController = {}

SkillsController.Needs = { "ScreenController" }

-- The server's refusals (SkillRules and Skills) in the player's words.
local WORDS = {
	["not enough points"] = "Not enough skill points.",
	["level too low"] = "Your level is too low for that.",
	["needs a skill"] = "Learn the skill it needs first.",
	["top rank"] = "That's already at its top rank.",
	["older ranks need a respec"] = "It's been over a minute: only a reset takes it back now.",
	["needed by another"] = "A skill below needs this rank. Take that back first.",
	["no rank"] = "Nothing to take back.",
	["slot closed"] = "That slot isn't open yet.",
	["not learned"] = "Learn it first.",
	["not slottable"] = "Stats are always on: they don't need a slot.",
	["slot empty"] = "That slot is already empty.",
	["nothing to refund"] = "Nothing to reset in that column.",
	["respec costs robux"] = "Your free reset is used. More resets come with Robux, not on sale yet.",
	["not loaded"] = "Your save is still loading.",
	["timeout"] = "No answer from the server. Try again.",
}
local FULL = "Your slots are full. Take a skill off first."
local UNDO_SLACK = 0.05 -- redraw just after an undo window closes

local controllers: any

local function spentIn(state: TabData.State, treeId: string): number
	local sum = 0
	for _, id in SkillTrees.trees[treeId :: SkillTrees.TreeId].order do
		sum += (state.ranks[id] or 0) * SkillTrees.nodes[id].cost
	end
	return sum
end

local function wornSlot(state: TabData.State, id: string): number?
	for _, slot in state.slots do
		if slot.open and slot.skill == id then
			return slot.slot
		end
	end
	return nil
end

local function freeSlot(state: TabData.State): number?
	for _, slot in state.slots do
		if slot.open and slot.skill == nil then
			return slot.slot
		end
	end
	return nil
end

-- Each column's box: columns with nothing to learn yet are narrow, the rest share what is left.
local function columnBoxes(layout: Layouts.Layout): { [string]: Layouts.Box }
	local area = layout.columns
	local boxes = {}
	if layout.phone then
		for _, treeId in SkillTrees.TAB_TREES do
			boxes[treeId] = area
		end
		return boxes
	end
	local empty = 0
	for _, treeId in SkillTrees.TAB_TREES do
		if #SkillTrees.trees[treeId :: SkillTrees.TreeId].order == 0 then
			empty += 1
		end
	end
	local count = #SkillTrees.TAB_TREES
	local full = (area.w - (count - 1) * layout.columnGap - empty * layout.later) / (count - empty)
	local x = area.x
	for _, treeId in SkillTrees.TAB_TREES do
		local w = if #SkillTrees.trees[treeId :: SkillTrees.TreeId].order == 0 then layout.later else full
		boxes[treeId] = { x = x, y = area.y, w = w, h = area.h }
		x += w + layout.columnGap
	end
	return boxes
end

local function build()
	local layout = Layouts[Ui.HudLayout.current().name]
	assert(layout, "SkillsController: no layout for this screen")

	local state = TabData.empty()
	local shownTree = SkillTrees.TAB_TREES[1]
	local undoTimer = 0 -- which redraw timer is live

	local page: Frame
	local columns: { [string]: Column.Column } = {}
	local summary: Summary.Summary
	local railRespec: Respec.Respec? = nil
	local rail: Rail.Rail? = nil

	local function render()
		local now = os.clock()
		for treeId, column in columns do
			column.render(state, now)
			if layout.phone then
				column.root.Visible = treeId == shownTree
			end
		end
		summary.render(state)
		if rail then
			local spent = {}
			for _, treeId in SkillTrees.TAB_TREES do
				spent[treeId] = spentIn(state, treeId)
			end
			rail.render(shownTree, spent)
		end
		if railRespec then
			railRespec.render(shownTree, if state.loaded then spentIn(state, shownTree) else 0, state.respec)
		end

		-- the - (undo) buttons go when their minute is up
		undoTimer += 1
		local mine = undoTimer
		local soonest = math.huge
		for _, closes in state.undoUntil do
			if closes > now then
				soonest = math.min(soonest, closes)
			end
		end
		if soonest < math.huge then
			task.delay(soonest - now + UNDO_SLACK, function()
				if undoTimer == mine then
					render()
				end
			end)
		end
	end

	local function ask(intent: string, payload: { [string]: any }, after: (() -> ())?)
		local screens = controllers.ScreenController
		screens.request(intent, payload, function(ok, err)
			if not ok then
				screens.toast(if err and WORDS[err] then WORDS[err] else screens.describe(intent, err), "bad")
			elseif after then
				after()
			end
		end)
	end

	local function wear(id: string)
		local slot = wornSlot(state, id)
		if slot then
			ask("Skills.ClearSlot", { slot = slot })
			return
		end
		local free = freeSlot(state)
		if free == nil then
			controllers.ScreenController.toast(FULL, "bad")
			return
		end
		ask("Skills.Assign", { skill = id, slot = free })
	end

	local actions: Column.Actions = {
		learn = function(id, button)
			local wasNew = (state.ranks[id] or 0) == 0
			ask("Skills.AddRank", { skill = id }, function()
				button.plate.ring(Ui.Glass.C.gold)
				if wasNew and SkillTrees.nodes[id].kind ~= "stat" and freeSlot(state) then
					wear(id)
				end
			end)
		end,
		undo = function(id)
			ask("Skills.RemoveRank", { skill = id })
		end,
		wear = wear,
		reset = function(treeId)
			ask("Skills.Respec", { tree = treeId })
		end,
	}

	page = controllers.ScreenController.claimPage("Skills", {
		show = function(data: any, isSample: boolean)
			-- the sample is Studio's stand-in; a live player sees nothing learned until the server answers
			if isSample and not RunService:IsStudio() then
				state = TabData.empty()
			else
				local read, problems = TabData.read(data, os.clock())
				for _, problem in problems do
					warn(`[SkillsController] {problem}`)
				end
				state = read
			end
			page.Visible = true
			render()
		end,
		hide = function()
			page.Visible = false
			undoTimer += 1
		end,
	})

	for treeId, box in columnBoxes(layout) do
		columns[treeId] = Column.new(page, treeId, layout, box, actions)
	end
	summary = Summary.new(page, layout.strip)

	local railSpec = layout.rail
	if railSpec then
		rail = Rail.new(page, railSpec, function(treeId)
			shownTree = treeId
			render()
		end)
		local tabsHeight = #SkillTrees.TAB_TREES * (railSpec.tab + railSpec.gap)
		local at = { x = railSpec.box.x, y = railSpec.box.y + tabsHeight, w = railSpec.box.w, h = railSpec.respec }
		railRespec = Respec.new(page, at, "rail", actions.reset)
	end
end

function SkillsController.init(registry)
	controllers = registry
	build()
end

function SkillsController.start() end

return SkillsController
