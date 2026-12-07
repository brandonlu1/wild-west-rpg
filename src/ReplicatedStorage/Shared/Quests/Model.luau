--!strict
--[[
	Quests.Model: the rules of a player's open-world quests, as plain
	functions over the saved data (Saves section "quests"), Tables.Quests and
	the facts the server gathers (Quests.Conditions). No Instances, no
	network, no clock: the caller passes `now`, so the server and the tests
	share it.

	A quest is a checklist checked live; the save keeps only:
	  taken    quest id -> { at, baseline }   baseline: the kill tally of each creature
	           its checklist counts, when it was taken
	  done     quest id -> { n, last }        times finished and when last
	  tracked  quest ids on the HUD and starred in the Journal, newest first, at most MAX_TRACKED

	The life of a quest: status says where it stands; take; the checklist ticks
	as the player plays; plan re-checks it and lists the items to hand over;
	the caller takes them, then finish records it done and returns the rewards,
	exactly once (a finished quest leaves `taken`, so a second finish returns nil).

	Statuses and errors (short codes): "unknown", "retired", "waiting", "locked",
	"available", "taken", "ready", "done", "cooldown", "maxed", "full",
	"not taken", "story", "tracked", "not tracked", "not ready".

	Tracking keeps the newest MAX_TRACKED: a quest taken or tracked goes on
	top and pushes the oldest off, so a new story quest always reaches the HUD.

	Model.make(quests, resetHour) builds the same API over another table (tests).
]]

local C = require(script.Parent.Conditions)
local QuestTable = require(script.Parent.Parent.Tables.Quests)

type Quest = QuestTable.Quest
export type Rewards = QuestTable.Rewards
export type Taken = { at: number, baseline: { [string]: number } }
export type Done = { n: number, last: number }
export type Data = { taken: { [string]: Taken }, done: { [string]: Done }, tracked: { string } }
export type Plan = { takes: { { key: string, count: number } }, rewards: Rewards }
export type Offer = { quest: string, locked: boolean, reasons: { C.Condition } }
type NameOf = (string, string) -> string

local MAX_TRACKED = 3 -- design p9: the Journal tracks up to 3
local MAX_TAKEN = 25 -- keeps the save small; more than anyone juggles
local HOUR = 3600
local DAY = 86400
local MONDAY = 4 -- 1 January 1970 was a Thursday: day 4 is the first Monday

local function make(quests: { [string]: Quest }, resetHour: number)
	local M = {}
	M.MAX_TRACKED = MAX_TRACKED
	M.MAX_TAKEN = MAX_TAKEN

	function M.new(): Data
		return { taken = {}, done = {}, tracked = {} }
	end

	function M.get(id: string): Quest?
		return quests[id]
	end

	-- Which day or week `now` falls in, turning over at resetHour UTC.
	function M.period(now: number, kind: string): number
		local days = (now - resetHour * HOUR) / DAY
		return if kind == "weekly" then math.floor((days - MONDAY) / 7) else math.floor(days)
	end

	local function trackNewest(data: Data, id: string)
		table.insert(data.tracked, 1, id)
		while #data.tracked > MAX_TRACKED do
			table.remove(data.tracked)
		end
	end

	local function takenCount(data: Data): number
		local n = 0
		for _ in data.taken do
			n += 1
		end
		return n
	end

	local function holdsAll(list: { C.Condition }?, facts: C.Facts, baseline: { [string]: number }?): boolean
		for _, cond in list or {} do
			if not C.holds(cond, facts, baseline) then
				return false
			end
		end
		return true
	end

	-- Whether a finished quest may be taken again now.
	local function repeatState(quest: Quest, done: Done?, now: number): string?
		if done == nil then
			return nil
		end
		local repeats = quest.repeats
		if repeats == nil then
			return "done"
		end
		if quest.times and done.n >= quest.times then
			return "maxed"
		end
		if repeats == "always" then
			return nil
		end
		if repeats == "daily" or repeats == "weekly" then
			return if M.period(done.last, repeats :: string) == M.period(now, repeats :: string) then "cooldown" else nil
		end
		local cooldown = (repeats :: any).cooldown
		return if now - done.last < cooldown then "cooldown" else nil
	end

	-- The requires that don't hold yet (what a teaser shows).
	function M.reasons(id: string, facts: C.Facts): { C.Condition }
		local out = {}
		local quest = quests[id]
		for _, cond in if quest then quest.requires or {} else {} do
			if not C.holds(cond, facts) then
				table.insert(out, cond)
			end
		end
		return out
	end

	function M.status(data: Data, id: string, facts: C.Facts, now: number): string
		local quest = quests[id]
		if quest == nil then
			return "unknown"
		end
		local taken = data.taken[id]
		if taken then
			return if holdsAll(quest.checklist, facts, taken.baseline) then "ready" else "taken"
		end
		if quest.retired then
			return "retired"
		end
		if quest.waitingOn then
			return "waiting"
		end
		local again = repeatState(quest, data.done[id], now)
		if again then
			return again
		end
		if not holdsAll(quest.requires, facts) then
			return "locked"
		end
		if takenCount(data) >= MAX_TAKEN then
			return "full"
		end
		return "available"
	end

	-- Taking and dropping -----------------------------------------------------------

	-- Takes a quest: notes the kill tally its checklist counts from, and
	-- tracks it if the HUD has room.
	function M.take(data: Data, id: string, facts: C.Facts, now: number): (boolean, string?)
		local status = M.status(data, id, facts, now)
		if status ~= "available" then
			return false, status
		end
		local baseline = {}
		for _, target in C.killTargets(quests[id].checklist) do
			baseline[target] = facts.tally(target)
		end
		data.taken[id] = { at = now, baseline = baseline }
		trackNewest(data, id)
		return true, nil
	end

	local function untrack(data: Data, id: string): boolean
		local i = table.find(data.tracked, id)
		if i then
			table.remove(data.tracked, i)
		end
		return i ~= nil
	end

	-- Story quests can't be dropped: the story waits on them.
	function M.abandon(data: Data, id: string): (boolean, string?)
		if data.taken[id] == nil then
			return false, "not taken"
		end
		if quests[id].kind == "Story" then
			return false, "story"
		end
		data.taken[id] = nil
		untrack(data, id)
		return true, nil
	end

	function M.track(data: Data, id: string): (boolean, string?)
		if data.taken[id] == nil then
			return false, "not taken"
		end
		if table.find(data.tracked, id) then
			return false, "tracked"
		end
		trackNewest(data, id)
		return true, nil
	end

	function M.untrack(data: Data, id: string): (boolean, string?)
		if untrack(data, id) then
			return true, nil
		end
		return false, "not tracked"
	end

	-- Handing in ------------------------------------------------------------------

	-- Re-checks the checklist and lists what to take from the bag.
	function M.plan(data: Data, id: string, facts: C.Facts): (Plan?, string?)
		local taken = data.taken[id]
		local quest = quests[id]
		if taken == nil or quest == nil then
			return nil, "not taken"
		end
		if not holdsAll(quest.checklist, facts, taken.baseline) then
			return nil, "not ready"
		end
		local takes = {}
		for _, cond in quest.checklist do
			if cond.kind == "item" and cond.take then
				table.insert(takes, { key = cond.item :: string, count = cond.count :: number })
			end
		end
		return { takes = takes, rewards = quest.rewards }, nil
	end

	-- Records a quest done and returns its rewards; nil if it wasn't taken,
	-- so the rewards can only ever come back once per completion.
	function M.finish(data: Data, id: string, now: number): Rewards?
		local quest = quests[id]
		if data.taken[id] == nil or quest == nil then
			return nil
		end
		data.taken[id] = nil
		untrack(data, id)
		local done = data.done[id]
		data.done[id] = { n = (if done then done.n else 0) + 1, last = now }
		return quest.rewards
	end

	-- Lists ---------------------------------------------------------------------------

	local function sortedIds(filter: (string, Quest) -> boolean): { string }
		local out = {}
		for id, quest in quests do
			if filter(id, quest) then
				table.insert(out, id)
			end
		end
		table.sort(out)
		return out
	end

	-- Quests that take themselves now (the story's opening).
	function M.autoStarts(data: Data, facts: C.Facts, now: number): { string }
		return sortedIds(function(id, quest)
			return quest.autoStart == true and M.status(data, id, facts, now) == "available"
		end)
	end

	-- Taken quests with no hand-in whose checklist holds: they complete now.
	function M.autoCompletes(data: Data, facts: C.Facts): { string }
		return sortedIds(function(id, quest)
			return quest.turnIn == nil and data.taken[id] ~= nil and M.status(data, id, facts, 0) == "ready"
		end)
	end

	-- Taken quests this townsperson can take in now.
	function M.turnIns(data: Data, npc: string, facts: C.Facts): { string }
		return sortedIds(function(id, quest)
			return quest.turnIn == npc and data.taken[id] ~= nil and M.status(data, id, facts, 0) == "ready"
		end)
	end

	-- What a townsperson offers: quests to take now, and locked teasers with their reasons.
	function M.offers(data: Data, npc: string, facts: C.Facts, now: number): { Offer }
		local out = {}
		for _, id in sortedIds(function(_, quest)
			return quest.giver == npc and not quest.autoStart
		end) do
			local status = M.status(data, id, facts, now)
			if status == "available" then
				table.insert(out, { quest = id, locked = false, reasons = {} })
			elseif status == "locked" and quests[id].tease then
				table.insert(out, { quest = id, locked = true, reasons = M.reasons(id, facts) })
			end
		end
		return out
	end

	-- What the screens show -------------------------------------------------------------

	-- The checklist as one line ("Coyote Hide 3/5 · Wolf 2/6"), or the hand-in line once it holds.
	function M.line(data: Data, id: string, facts: C.Facts, nameOf: NameOf): string
		local taken = data.taken[id]
		local quest = quests[id]
		if taken == nil or quest == nil then
			return ""
		end
		if quest.turnInText and holdsAll(quest.checklist, facts, taken.baseline) then
			return quest.turnInText
		end
		local parts = {}
		for _, cond in quest.checklist do
			local have, need = C.check(cond, facts, taken.baseline)
			local label = C.label(cond, nameOf)
			table.insert(parts, if C.counted(cond) and need > 1 then `{label} {math.min(have, need)}/{need}` else label)
		end
		return table.concat(parts, " · ")
	end

	-- The HUD's TrackedQuest bit: the newest tracked quest, or {} (hidden).
	function M.tracker(data: Data, facts: C.Facts, nameOf: NameOf): { title: string?, line: string? }
		local id = data.tracked[1]
		local quest = id and quests[id]
		if quest == nil then
			return {}
		end
		return { title = quest.name, line = M.line(data, id, facts, nameOf) }
	end

	-- "380 XP · $60 · Gold Pan"; xpFor prices an Experience source.
	function M.rewardText(rewards: Rewards, xpFor: (string) -> number, nameOf: NameOf): string
		local parts = {}
		if rewards.xp then
			table.insert(parts, `{xpFor(rewards.xp)} XP`)
		end
		if rewards.dollars then
			table.insert(parts, `${rewards.dollars}`)
		end
		for _, item in rewards.items or {} do
			local name = nameOf("item", item.key)
			table.insert(parts, if item.count > 1 then `{item.count} {name}` else name)
		end
		return table.concat(parts, " · ")
	end

	-- The Journal tab: tracked quests first (newest first), then the rest by name.
	function M.journal(data: Data, facts: C.Facts, nameOf: NameOf, rewardText: (Rewards) -> string, now: number): { [string]: any }
		local ids = table.clone(data.tracked)
		local rest = {}
		for id in data.taken do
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
			table.insert(rows, {
				quest = id,
				kind = quest.kind,
				name = quest.name,
				step = M.line(data, id, facts, nameOf),
				reward = rewardText(quest.rewards),
				tracked = table.find(data.tracked, id) ~= nil,
			})
		end
		local dailyDone = 0
		for id, done in data.done do
			local quest = quests[id]
			if quest and quest.repeats == "daily" and M.period(done.last, "daily") == M.period(now, "daily") then
				dailyDone += 1
			end
		end
		return { tracked = #data.tracked, dailyDone = dailyDone, quests = rows }
	end

	-- Loading ------------------------------------------------------------------------------

	-- A creature added to a taken quest's checklist after it was taken gets
	-- its baseline now, so its kills count from here: nobody gains or loses
	-- any. Returns whether anything was filled in (the save changed).
	function M.fillBaselines(data: Data, facts: C.Facts): boolean
		local filled = false
		for id, taken in data.taken do
			local quest = quests[id]
			for _, target in if quest then C.killTargets(quest.checklist) else {} do
				if taken.baseline[target] == nil then
					taken.baseline[target] = facts.tally(target)
					filled = true
				end
			end
		end
		return filled
	end

	-- Makes loaded data sound. A taken quest that left the table is dropped (it
	-- holds nothing the player owns); done records are kept whatever happens,
	-- so `quest` conditions and repeat rules never lose history.
	function M.repair(raw: any): (Data, { string })
		if type(raw) ~= "table" then
			return M.new(), if raw == nil then {} else { "no quest data: a new one" }
		end
		local fixes = {}
		local data = M.new()
		for id, done in if type(raw.done) == "table" then raw.done else {} do
			if type(id) == "string" and type(done) == "table" and type(done.n) == "number" and done.n >= 1 then
				data.done[id] = { n = math.floor(done.n), last = if type(done.last) == "number" then done.last else 0 }
			else
				table.insert(fixes, `done {tostring(id)}: dropped`)
			end
		end
		for id, taken in if type(raw.taken) == "table" then raw.taken else {} do
			if type(id) ~= "string" or quests[id] == nil or type(taken) ~= "table" then
				table.insert(fixes, `taken {tostring(id)}: dropped`)
				continue
			end
			local baseline = {}
			for target, n in if type(taken.baseline) == "table" then taken.baseline else {} do
				if type(target) == "string" and type(n) == "number" and n == n and n >= 0 then
					baseline[target] = math.floor(n)
				end
			end
			data.taken[id] = { at = if type(taken.at) == "number" then taken.at else 0, baseline = baseline }
		end
		for _, id in if type(raw.tracked) == "table" then raw.tracked else {} do
			if data.taken[id] and not table.find(data.tracked, id) and #data.tracked < MAX_TRACKED then
				table.insert(data.tracked, id)
			end
		end
		return data, fixes
	end

	return M
end

local Model = make(QuestTable.list, QuestTable.DAILY_RESET_HOUR_UTC)
Model.make = make
return Model
