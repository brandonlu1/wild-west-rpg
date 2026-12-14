--!strict
--[[
	TabData: the Skills tab's data from the server (the Satchel spec "Skills",
	sent by Server Progression/Skills) checked and turned into what the page
	draws. A private part of SkillsController.

	  TabData.read(data, now) -> (State, { problem })   unknown skills and bad rows are
	                                                    left out and named in problems
	  TabData.empty() -> State                          nothing learned, before the server answers
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)

export type Slot = { slot: number, skill: string?, open: boolean }

export type State = {
	loaded: boolean,
	level: number,
	points: number, -- free to spend
	respec: string, -- "free", "token" or "robux" (SkillRules.respecPrice)
	ranks: { [string]: number },
	problems: { [string]: string }, -- a stat: why it can't take a point now; a skill: why it is still locked
	unlocked: { [string]: true }, -- skills whose stat rank and level are reached
	undoUntil: { [string]: number }, -- os.clock() until which the newest rank can be taken back
	slots: { Slot },
}

local MAX_SLOTS = #SkillTrees.SLOT_LEVELS + SkillTrees.PASS_SLOTS
local RESPECS = { free = true, token = true, robux = true }

local TabData = {}

function TabData.empty(): State
	local slots = {}
	for slot = 1, MAX_SLOTS do
		table.insert(slots, { slot = slot, skill = nil, open = false })
	end
	return { loaded = false, level = 1, points = 0, respec = "free", ranks = {}, problems = {}, unlocked = {}, undoUntil = {}, slots = slots }
end

local function whole(value: any): number?
	return if type(value) == "number" and value == value and value >= 0 and value % 1 == 0 then value else nil
end

function TabData.read(data: any, now: number): (State, { string })
	local state, problems = TabData.empty(), {}
	if type(data) ~= "table" then
		table.insert(problems, "the tab's data isn't a table")
		return state, problems
	end
	state.loaded = true
	state.level = whole(data.level) or 1
	state.points = whole(data.points) or 0
	state.respec = if RESPECS[data.respec] then data.respec else "robux"
	for _, row in if type(data.skills) == "table" then data.skills else {} do
		local id = type(row) == "table" and row.skill
		local node = type(id) == "string" and SkillTrees.nodes[id]
		local rank = node and whole(row.rank)
		if not node or rank == nil or rank > node.maxRank then
			table.insert(problems, `skill row {tostring(id)} left out`)
			continue
		end
		state.ranks[id] = rank
		if type(row.problem) == "string" and row.problem ~= "" then
			state.problems[id] = row.problem
		elseif node.kind == "augment" then
			state.unlocked[id] = true
		end
		if type(row.undo) == "number" and row.undo > 0 then
			state.undoUntil[id] = now + row.undo
		end
	end
	for _, row in if type(data.slots) == "table" then data.slots else {} do
		local slot = type(row) == "table" and whole(row.slot)
		if slot == nil or slot < 1 or slot > MAX_SLOTS then
			table.insert(problems, `slot row {tostring(type(row) == "table" and row.slot)} left out`)
			continue
		end
		local skill = row.skill
		local known = type(skill) == "string" and SkillTrees.nodes[skill] ~= nil
		if skill ~= "" and not known then
			table.insert(problems, `slot {slot} holds unknown {tostring(skill)}`)
		end
		state.slots[slot] = { slot = slot, skill = if known then skill else nil, open = row.open == true }
	end
	return state, problems
end

return TabData
