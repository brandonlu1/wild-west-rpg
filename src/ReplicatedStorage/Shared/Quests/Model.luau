--!strict
--[[
	Quests.Model: the rules of a player's quests, as plain functions over the
	saved data (Saves section "quests") and Tables.Quests. No Instances, no
	network, no clock: the caller passes `now`, the player's level and
	`countOf(itemKey)` (what the player holds), so the server and the tests
	share it.

	The data:
	  active   quest id -> { step, counts, started }
	             step    the current step; one past the last means every step
	                     is done and it waits to be handed in
	             counts  progress on each objective of the current step
	  done     quest id -> times completed
	  tracked  quest ids on the HUD and starred in the Journal, newest first,
	           at most MAX_TRACKED

	Every change checks first and only then writes. Errors are short codes:
	  "unknown quest", "waiting", "active", "done", "level", "needs",
	  "too many", "not active", "story", "tracked", "full", "not tracked"

	A quest's rewards come back from Model.complete exactly once: it only
	completes a quest whose steps are all done, and takes it out of `active`
	as it counts it done.

	Model.make(quests) builds the same API over another table (tests).
]]

local QuestTable = require(script.Parent.Parent.Tables.Quests)

type Quest = QuestTable.Quest
type Objective = QuestTable.Objective
export type Rewards = QuestTable.Rewards
export type Active = { step: number, counts: { number }, started: number }
export type Data = { active: { [string]: Active }, done: { [string]: number }, tracked: { string } }
export type Delivery = { quest: string, index: number, item: string, count: number }
export type Talk = { changed: { string }, deliveries: { Delivery }, turnIns: { string } }
type CountOf = (key: string) -> number

local MAX_TRACKED = 3 -- design p9: the Journal tracks up to 3
local MAX_ACTIVE = 25 -- keeps the save small; far more than a player juggles

local function make(quests: { [string]: Quest })
	local M = {}
	M.MAX_TRACKED = MAX_TRACKED
	M.MAX_ACTIVE = MAX_ACTIVE

	function M.new(): Data
		return { active = {}, done = {}, tracked = {} }
	end

	function M.get(id: string): Quest?
		return quests[id]
	end

	local function freshCounts(quest: Quest, step: number): { number }
		local counts = {}
		local s = quest.steps[step]
		for i in if s then s.objectives else {} do
			counts[i] = 0
		end
		return counts
	end

	local function activeCount(data: Data): number
		local n = 0
		for _ in data.active do
			n += 1
		end
		return n
	end

	local function needsMet(data: Data, quest: Quest): boolean
		for _, need in quest.needs or {} do
			if not data.done[need] then
				return false
			end
		end
		return true
	end

	local function untrack(data: Data, id: string): boolean
		local i = table.find(data.tracked, id)
		if i then
			table.remove(data.tracked, i)
		end
		return i ~= nil
	end

	-- Makes loaded data sound. Progress on a quest that left the table is
	-- dropped (it holds nothing the player owns). Returns what it changed.
	function M.repair(raw: any): (Data, { string })
		if type(raw) ~= "table" then
			return M.new(), if raw == nil then {} else { "no quest data: a new one" }
		end
		local fixes = {}
		local data = M.new()
		for id, times in if type(raw.done) == "table" then raw.done else {} do
			if type(id) == "string" and type(times) == "number" and times >= 1 then
				data.done[id] = math.floor(times)
			else
				table.insert(fixes, `done {tostring(id)}: dropped`)
			end
		end
		for id, entry in if type(raw.active) == "table" then raw.active else {} do
			local quest = if type(id) == "string" then quests[id] else nil
			if quest == nil or type(entry) ~= "table" then
				table.insert(fixes, `active {tostring(id)}: dropped`)
				continue
			end
			local step = if type(entry.step) == "number" and entry.step == entry.step
				then math.clamp(math.floor(entry.step), 1, #quest.steps + 1)
				else 1
			local counts = freshCounts(quest, step)
			local s = quest.steps[step]
			for i, objective in if s then s.objectives else {} do
				local saved = type(entry.counts) == "table" and entry.counts[i]
				if type(saved) == "number" and saved == saved then
					counts[i] = math.clamp(math.floor(saved), 0, objective.count or 1)
				end
			end
			data.active[id] = { step = step, counts = counts, started = if type(entry.started) == "number" then entry.started else 0 }
		end
		for _, id in if type(raw.tracked) == "table" then raw.tracked else {} do
			if data.active[id] and not table.find(data.tracked, id) and #data.tracked < MAX_TRACKED then
				table.insert(data.tracked, id)
			end
		end
		return data, fixes
	end

	-- Taking and dropping ---------------------------------------------------------

	function M.canAccept(data: Data, id: string, level: number): (boolean, string?)
		local quest = quests[id]
		if quest == nil then
			return false, "unknown quest"
		end
		if quest.waitingOn then
			return false, "waiting"
		end
		if data.active[id] then
			return false, "active"
		end
		if data.done[id] and not quest.repeatable then
			return false, "done"
		end
		if level < (quest.level or 1) then
			return false, "level"
		end
		if not needsMet(data, quest) then
			return false, "needs"
		end
		if activeCount(data) >= MAX_ACTIVE then
			return false, "too many"
		end
		return true, nil
	end

	-- Takes a quest; it is tracked if there is room on the HUD.
	function M.accept(data: Data, id: string, level: number, now: number): (boolean, string?)
		local ok, err = M.canAccept(data, id, level)
		if not ok then
			return false, err
		end
		data.active[id] = { step = 1, counts = freshCounts(quests[id], 1), started = now }
		if #data.tracked < MAX_TRACKED then
			table.insert(data.tracked, 1, id)
		end
		return true, nil
	end

	-- Story quests can't be dropped: the story waits on them.
	function M.abandon(data: Data, id: string): (boolean, string?)
		if data.active[id] == nil then
			return false, "not active"
		end
		if quests[id].kind == "Story" then
			return false, "story"
		end
		data.active[id] = nil
		untrack(data, id)
		return true, nil
	end

	function M.track(data: Data, id: string): (boolean, string?)
		if data.active[id] == nil then
			return false, "not active"
		end
		if table.find(data.tracked, id) then
			return false, "tracked"
		end
		if #data.tracked >= MAX_TRACKED then
			return false, "full"
		end
		table.insert(data.tracked, 1, id)
		return true, nil
	end

	function M.untrack(data: Data, id: string): (boolean, string?)
		if untrack(data, id) then
			return true, nil
		end
		return false, "not tracked"
	end

	-- Quests that start by themselves now (the story's opening), in id order.
	function M.autoStarts(data: Data, level: number): { string }
		local out = {}
		for id, quest in quests do
			if quest.autoStart and M.canAccept(data, id, level) then
				table.insert(out, id)
			end
		end
		table.sort(out)
		return out
	end

	-- Quests `npc` can give this player now (for the talk screen to offer).
	function M.offers(data: Data, npc: string, level: number): { string }
		local out = {}
		for id, quest in quests do
			if quest.giver == npc and not quest.autoStart and M.canAccept(data, id, level) then
				table.insert(out, id)
			end
		end
		table.sort(out)
		return out
	end

	-- Progress ---------------------------------------------------------------------

	local function isTarget(objective: Objective, npcType: string): boolean
		local target = objective.target
		if type(target) == "table" then
			return table.find(target, npcType) ~= nil
		end
		return target == npcType
	end

	-- How far along one objective is: (have, need).
	function M.progress(objective: Objective, count: number, countOf: CountOf): (number, number)
		local need = objective.count or 1
		if objective.kind == "collect" then
			return math.min(countOf(objective.item :: string), need), need
		end
		return math.min(count, need), need
	end

	-- Calls fn(id, active, quest, step) for each active quest still on a step.
	local function eachOnStep(data: Data, fn: (string, Active, Quest, QuestTable.Step) -> ())
		for id, active in data.active do
			local quest = quests[id]
			local step = quest and quest.steps[active.step]
			if step then
				fn(id, active, quest, step)
			end
		end
	end

	-- A kill of `npcType` this player is credited with. Returns the quests it moved.
	function M.onKill(data: Data, npcType: string): { string }
		local changed = {}
		eachOnStep(data, function(id, active, _quest, step)
			for i, objective in step.objectives do
				if objective.kind == "kill" and isTarget(objective, npcType) and active.counts[i] < (objective.count or 1) then
					active.counts[i] += 1
					if not table.find(changed, id) then
						table.insert(changed, id)
					end
				end
			end
		end)
		return changed
	end

	-- Talking to `npc`: finishes its talk objectives at once and lists what
	-- it would take (deliveries, for the caller to take from the bag and then
	-- call Model.delivered) and the quests it can be handed in to.
	function M.onTalk(data: Data, npc: string): Talk
		local out: Talk = { changed = {}, deliveries = {}, turnIns = {} }
		for id, active in data.active do
			local quest = quests[id]
			if quest == nil then
				continue
			end
			if active.step > #quest.steps then
				if quest.turnIn == npc then
					table.insert(out.turnIns, id)
				end
				continue
			end
			for i, objective in quest.steps[active.step].objectives do
				if objective.npc ~= npc or active.counts[i] >= (objective.count or 1) then
					continue
				end
				if objective.kind == "talk" then
					active.counts[i] = 1
					table.insert(out.changed, id)
				elseif objective.kind == "deliver" then
					table.insert(out.deliveries, { quest = id, index = i, item = objective.item :: string, count = objective.count or 1 })
				end
			end
		end
		table.sort(out.turnIns)
		return out
	end

	-- A delivery from Model.onTalk was taken from the bag.
	function M.delivered(data: Data, delivery: Delivery): boolean
		local active = data.active[delivery.quest]
		local quest = quests[delivery.quest]
		local step = active and quest and quest.steps[active.step]
		local objective = step and step.objectives[delivery.index]
		if objective == nil or objective.kind ~= "deliver" then
			return false
		end
		active.counts[delivery.index] = objective.count or 1
		return true
	end

	-- Something another system finishes (an escort reaching town). Returns the quests it moved.
	function M.signal(data: Data, kind: string, key: string): { string }
		local changed = {}
		eachOnStep(data, function(id, active, _quest, step)
			for i, objective in step.objectives do
				if objective.kind == kind and objective.escort == key and active.counts[i] < 1 then
					active.counts[i] = 1
					table.insert(changed, id)
				end
			end
		end)
		return changed
	end

	-- Moves a quest on through every step that is done. Returns "ready" once
	-- all steps are done and it waits to be handed in, "complete" once all are
	-- done and nothing waits, nil while a step is still open.
	function M.advance(data: Data, id: string, countOf: CountOf): string?
		local active = data.active[id]
		local quest = quests[id]
		if active == nil or quest == nil then
			return nil
		end
		while active.step <= #quest.steps do
			for i, objective in quest.steps[active.step].objectives do
				local have, need = M.progress(objective, active.counts[i] or 0, countOf)
				if have < need then
					return nil
				end
			end
			active.step += 1
			active.counts = freshCounts(quest, active.step)
		end
		return if quest.turnIn then "ready" else "complete"
	end

	-- Completes a quest whose steps are all done. Returns its rewards, or nil
	-- if it isn't finished (so they can only ever be paid once).
	function M.complete(data: Data, id: string): Rewards?
		local active = data.active[id]
		local quest = quests[id]
		if active == nil or quest == nil or active.step <= #quest.steps then
			return nil
		end
		data.active[id] = nil
		untrack(data, id)
		data.done[id] = (data.done[id] or 0) + 1
		return quest.rewards
	end

	-- What the screens show --------------------------------------------------------------

	-- The current step as one line: each objective's label and progress, or
	-- the hand-in line once every step is done.
	function M.line(data: Data, id: string, countOf: CountOf): string
		local active = data.active[id]
		local quest = quests[id]
		if active == nil or quest == nil then
			return ""
		end
		local step = quest.steps[active.step]
		if step == nil then
			return quest.turnInText or ""
		end
		local parts = {}
		for i, objective in step.objectives do
			local have, need = M.progress(objective, active.counts[i] or 0, countOf)
			table.insert(parts, if need > 1 then `{objective.label} {have}/{need}` else objective.label)
		end
		return table.concat(parts, " · ")
	end

	-- The HUD's TrackedQuest bit: the newest tracked quest, or {} (hidden).
	function M.tracker(data: Data, countOf: CountOf): { title: string?, line: string? }
		local id = data.tracked[1]
		local quest = id and quests[id]
		if quest == nil then
			return {}
		end
		return { title = quest.name, line = M.line(data, id, countOf) }
	end

	-- "380 XP · $60 · Gold Pan"; xpFor prices an Experience source, nameOf names an item.
	function M.rewardText(rewards: Rewards, xpFor: (string) -> number, nameOf: (string) -> string): string
		local parts = {}
		if rewards.xp then
			table.insert(parts, `{xpFor(rewards.xp)} XP`)
		end
		if rewards.dollars then
			table.insert(parts, `${rewards.dollars}`)
		end
		for _, item in rewards.items or {} do
			table.insert(parts, if item.count > 1 then `{item.count} {nameOf(item.key)}` else nameOf(item.key))
		end
		return table.concat(parts, " · ")
	end

	-- The Journal tab: tracked quests first (newest first), then the rest by name.
	function M.journal(data: Data, countOf: CountOf, rewardText: (Rewards) -> string): { [string]: any }
		local ids = table.clone(data.tracked)
		local rest = {}
		for id in data.active do
			if not table.find(ids, id) and quests[id] then
				table.insert(rest, id)
			end
		end
		table.sort(rest, function(a, b)
			return quests[a].name < quests[b].name
		end)
		table.move(rest, 1, #rest, #ids + 1, ids)
		local rows = {}
		for _, id in ids do
			local quest = quests[id]
			local active = data.active[id]
			local step = quest.steps[active.step]
			table.insert(rows, {
				quest = id,
				kind = quest.kind,
				name = quest.name,
				step = if step then step.text else (quest.turnInText or ""),
				progress = M.line(data, id, countOf),
				reward = rewardText(quest.rewards),
				tracked = table.find(data.tracked, id) ~= nil,
			})
		end
		return { tracked = #data.tracked, dailyDone = 0, quests = rows }
	end

	return M
end

local Model = make(QuestTable)
Model.make = make
return Model
