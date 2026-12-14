--!strict
--[[
	SkillsController (client)
	The Skills tab's page in the menu shell (K): a list of stats, one skill
	tree at a time, picked from tabs (a bar on PC, a rail on phones). Every
	stat is a row saying what it gives now and at its next rank, with a +
	that spends a point on it. Its ranks run along a track, and a skill sits
	on the track at the rank that unlocks it: skills are never bought, and
	one that unlocks while a slot is free is worn at once (by the server).
	The points and the worn skills are in Summary.

	Architecture: UI (client side).
	Flow: ScreenController (the tab and its data) -> SkillsController -> UiIntents
	      (Skills.AddRank, RemoveRank, Assign, ClearSlot, Respec) -> Server Progression/Skills

	The server decides everything and answers each change with the whole tab
	again (UiBridge.set), so nothing here changes the ranks itself.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)
local Ui = require(script.Parent.Parent.Ui)
local Layouts = require(script.Layout)
local List = require(script.List)
local Respec = require(script.Respec)
local Summary = require(script.Summary)
local TabData = require(script.TabData)
local Tabs = require(script.Tabs)

local SkillsController = {}

SkillsController.Needs = { "ScreenController" }

-- The server's refusals (SkillRules and Skills) in the player's words.
local WORDS = {
	["not enough points"] = "Not enough skill points.",
	["level too low"] = "Your level is too low for that.",
	["needs a skill"] = "Rank up the stat it needs first.",
	["top rank"] = "That's already at its top rank.",
	["older ranks need a respec"] = "It's been over a minute: only a reset takes it back now.",
	["needed by another"] = "Another stat needs this rank. Take that one back first.",
	["no rank"] = "Nothing to take back.",
	["slot closed"] = "That slot isn't open yet.",
	["locked"] = "That skill is still locked.",
	["unlocks by itself"] = "Skills unlock by themselves: rank up their stat.",
	["not slottable"] = "Stats are always on: they don't need a slot.",
	["slot empty"] = "That slot is already empty.",
	["nothing to refund"] = "Nothing to reset in that tree.",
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

-- Whether a point can go into one of the tree's stats now.
local function readyIn(state: TabData.State, treeId: string): boolean
	if not state.loaded then
		return false
	end
	for _, id in SkillTrees.trees[treeId :: SkillTrees.TreeId].order do
		local node = SkillTrees.nodes[id]
		if node.kind == "stat" and (state.ranks[id] or 0) < node.maxRank and state.problems[id] == nil then
			return true
		end
	end
	return false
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

-- What a locked skill still waits for, in words: "Jump rank 3 and level 8".
local function stillNeeds(state: TabData.State, id: string): string?
	local node = SkillTrees.nodes[id]
	local parts = {}
	for stat, rank in node.needs or {} do
		if (state.ranks[stat] or 0) < rank then
			table.insert(parts, `{SkillTrees.nodes[stat].name} rank {rank}`)
		end
	end
	if state.level < node.level then
		table.insert(parts, `level {node.level}`)
	end
	return if #parts > 0 then table.concat(parts, " and ") else nil
end

local function build()
	local layout = Layouts[Ui.HudLayout.current().name]
	assert(layout, "SkillsController: no layout for this screen")

	local state = TabData.empty()
	local shownTree = SkillTrees.TAB_TREES[1]
	local undoTimer = 0 -- which redraw timer is live

	local page: Frame
	local lists: { [string]: List.List } = {}
	local summary: Summary.Summary
	local tabs: Tabs.Tabs
	local railRespec: Respec.Respec? = nil

	local function render()
		local now = os.clock()
		for treeId, list in lists do
			list.root.Visible = treeId == shownTree
		end
		lists[shownTree].render(state, now)
		summary.render(state)
		local spent, ready = {}, {}
		for _, treeId in SkillTrees.TAB_TREES do
			spent[treeId] = spentIn(state, treeId)
			ready[treeId] = readyIn(state, treeId)
		end
		tabs.render(shownTree, spent, ready)
		if railRespec then
			railRespec.render(shownTree, if state.loaded then spent[shownTree] else 0, state.respec)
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

	local actions: List.Actions = {
		add = function(id, button)
			ask("Skills.AddRank", { skill = id }, function()
				button.plate.ring(Ui.Glass.C.gold)
			end)
		end,
		undo = function(id)
			ask("Skills.RemoveRank", { skill = id })
		end,
		wear = function(id)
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
		end,
		explain = function(id)
			local node = SkillTrees.nodes[id]
			local needs = stillNeeds(state, id)
			controllers.ScreenController.toast(if needs then `{node.name} unlocks at {needs}. {node.text}` else `{node.name}: {node.text}`)
		end,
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

	for _, treeId in SkillTrees.TAB_TREES do
		lists[treeId] = List.new(page, treeId, layout, actions)
	end
	summary = Summary.new(page, layout.strip)
	tabs = Tabs.new(page, layout.tabs, function(treeId)
		shownTree = treeId
		render()
	end)
	local spec = layout.tabs
	if spec.vertical and spec.respec > 0 then
		local tabsHeight = #SkillTrees.TAB_TREES * (spec.tab + spec.gap)
		local at = { x = spec.box.x, y = spec.box.y + tabsHeight, w = spec.box.w, h = spec.respec }
		railRespec = Respec.new(page, at, "rail", actions.reset)
	end
end

function SkillsController.init(registry)
	controllers = registry
	build()
end

function SkillsController.start() end

return SkillsController
