--!strict
--[[
	SkillsController (client)
	The Skills tab's page in the menu shell (K): the skill trees as columns
	you climb (Column), the points, the picked skill's card and the worn slots
	(Side). PC shows the four columns side by side; phones show one, picked
	from a rail down the left (Rail), each lying on its side.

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
local Side = require(script.Side)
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
	["needed by another"] = "A skill above needs this rank. Take that back first.",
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

-- The node a column opens on: the first that can take a rank now, else its first.
local function firstIn(state: TabData.State, treeId: string): string?
	local order = SkillTrees.trees[treeId :: SkillTrees.TreeId].order
	for _, id in order do
		if state.loaded and state.problems[id] == nil and (state.ranks[id] or 0) < SkillTrees.nodes[id].maxRank then
			return id
		end
	end
	return order[1]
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

local function build()
	local layout = Layouts[Ui.HudLayout.current().name]
	assert(layout, "SkillsController: no layout for this screen")

	local state = TabData.empty()
	local picked: string? = nil
	local shownTree = SkillTrees.TAB_TREES[1]
	local undoTimer = 0 -- which redraw timer is live

	local page: Frame
	local columns: { [string]: Column.Column } = {}
	local side: Side.Side
	local respec: Respec.Respec
	local rail: Rail.Rail? = nil

	local function render()
		local now = os.clock()
		for treeId, column in columns do
			column.render(state, picked)
			if layout.phone then
				column.root.Visible = treeId == shownTree
			end
		end
		side.render(state, picked, now)
		local respecTree = if picked then SkillTrees.nodes[picked].tree else shownTree
		respec.render(respecTree, if state.loaded then spentIn(state, respecTree) else 0, state.respec)
		if rail then
			local spent = {}
			for _, treeId in SkillTrees.TAB_TREES do
				spent[treeId] = spentIn(state, treeId)
			end
			rail.render(shownTree, spent)
		end

		-- the Undo button goes when its minute is up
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

	local function pick(id: string)
		picked = id
		shownTree = SkillTrees.nodes[id].tree
		render()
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
			if picked == nil then
				picked = firstIn(state, shownTree)
			end
			page.Visible = true
			render()
		end,
		hide = function()
			page.Visible = false
			undoTimer += 1
		end,
	})

	local trees = layout.trees
	local columnWidth = (trees.box.w - (trees.columns - 1) * trees.gap) / trees.columns
	for i, treeId in SkillTrees.TAB_TREES do
		local slot = if layout.phone then 0 else i - 1
		local box = { x = trees.box.x + slot * (columnWidth + trees.gap), y = trees.box.y, w = columnWidth, h = trees.box.h }
		columns[treeId] = Column.new(page, treeId, trees, box, pick)
	end

	side = Side.new(page, layout, {
		learn = function(id)
			local wasNew = (state.ranks[id] or 0) == 0
			ask("Skills.AddRank", { skill = id }, function()
				if wasNew and SkillTrees.nodes[id].kind ~= "stat" and freeSlot(state) then
					wear(id)
				end
			end)
		end,
		undo = function(id)
			ask("Skills.RemoveRank", { skill = id })
		end,
		wear = wear,
		takeOff = function(slot)
			ask("Skills.ClearSlot", { slot = slot })
		end,
		pick = pick,
	})

	local reset = function(treeId: string)
		ask("Skills.Respec", { tree = treeId })
	end
	local railSpec = layout.rail
	if railSpec then
		rail = Rail.new(page, railSpec, function(treeId)
			shownTree = treeId
			picked = firstIn(state, treeId)
			render()
		end)
		local tabsHeight = #SkillTrees.TAB_TREES * (railSpec.tab + railSpec.gap)
		respec = Respec.new(page, { x = railSpec.box.x, y = railSpec.box.y + tabsHeight, w = railSpec.box.w, h = railSpec.respec }, true, reset)
	else
		local box = layout.side.respec
		assert(box, "SkillsController: the PC layout needs a respec box")
		respec = Respec.new(page, { x = layout.side.box.x + box.x, y = layout.side.box.y + box.y, w = box.w, h = box.h }, false, reset)
	end
end

function SkillsController.init(registry)
	controllers = registry
	build()
end

function SkillsController.start() end

return SkillsController
