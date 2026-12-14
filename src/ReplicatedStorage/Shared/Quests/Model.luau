--!strict
--[[
	Quests.Model: the rules of a player's open-world quests, as plain
	functions over the saved data (Saves section "quests"), Tables.Quests and
	the Context the server gathers (Quests.Conditions). No Instances, no
	network, no clock: the caller passes `now`, so the server and the tests
	share it.

	A quest is a checklist checked live; the save keeps only:
	  taken    quest id -> { at, baseline }   baseline: the kill tally of each creature
	           its checklist counts, when it was taken
	  done     quest id -> { n, last }        times finished and when last
	  tracked  quest ids on the HUD and starred in the Quests tab, newest first; a quest
	           taken or tracked goes on top and pushes the oldest past MAX_TRACKED off,
	           so a new story quest always reaches the HUD (daily jobs, which arrive by
	           themselves, don't)

	The life of a quest: status says where it stands; take; the checklist ticks
	as the player plays; plan re-checks it and lists the items to hand over;
	the caller takes them, then finish records it done and returns the rewards,
	exactly once (a finished quest leaves `taken`, so a second finish returns nil).

	Statuses and errors (short codes): "unknown", "retired", "waiting", "locked",
	"available", "taken", "ready", "done", "cooldown", "maxed", "full",
	"not taken", "not loaded", "story", "tracked", "not tracked", "not ready".

	Lists that run on every change (autoCompletes, turnIns) walk only the
	taken quests; the rest use indexes built once per quest table.

	Model.make(quests, resetHour) builds the same API over another table (tests).
]]

local C = require(script.Parent.Conditions)
local Items = require(script.Parent.Parent.Tables.Items)
local QuestTable = require(script.Parent.Parent.Tables.Quests)
local Whole = require(script.Parent.Parent.Util.Whole)

type Quest = QuestTable.Quest
export type Rewards = QuestTable.Rewards
export type Taken = { at: number, baseline: { [string]: number } }
export type Done = { n: number, last: number }
export type Data = { taken: { [string]: Taken }, done: { [string]: Done }, tracked: { string } }
export type Offer = { quest: string, locked: boolean, reasons: { C.Condition } }
export type Goal = { label: string, have: number, need: number }
export type Reward = { icon: string, text: string }
-- A quest as a talk offers it (the quest card).
export type Card = { quest: string, name: string, kind: string, about: string, goals: { Goal }, rewards: { Reward } }
-- What a reward source is worth to this player right now.
export type Prices = { xp: (source: string) -> number, eagles: (source: string) -> number }
export type Row = {
	quest: string,
	name: string,
	about: string,
	where: string?,
	icon: string?,
	repeats: string,
	goals: { Goal },
	rewards: { Reward },
	line: string,
	ready: boolean,
	tracked: boolean,
	canAbandon: boolean,
}
type Plan = { takes: { { key: string, count: number } } }

local MAX_TRACKED = 3 -- design p9: the tracker holds 3
local MAX_TAKEN = 25 -- keeps the save small; more than anyone juggles
local HOUR = 3600
local DAY = 86400
local MONDAY = 4 -- 1 January 1970 was a Thursday: day 4 is the first Monday

local function make(quests: { [string]: Quest }, resetHour: number)
	local M = {}

	-- Built once: what each quest counts kills of, and who offers what.
	local killTargetsOf: { [string]: { string } } = {}
	local killTargetSet: { [string]: boolean } = {}
	local autoStartIds: { string } = {}
	local byGiver: { [string]: { string } } = {}
	local dailyIds: { string } = {}
	local boardIds: { string } = {}
	for id, quest in quests do
		killTargetsOf[id] = C.killTargets(quest.checklist)
		for _, target in killTargetsOf[id] do
			killTargetSet[target] = true
		end
		for _, target in C.killTargets(quest.requires or {}) do -- lifetime kills can unlock a quest
			killTargetSet[target] = true
		end
		if quest.autoStart then
			table.insert(autoStartIds, id)
		elseif quest.giver then
			byGiver[quest.giver] = byGiver[quest.giver] or {}
			table.insert(byGiver[quest.giver], id)
		end
		if quest.daily then
			table.insert(dailyIds, id)
		end
		if quest.board then
			table.insert(boardIds, id)
		end
	end
	table.sort(autoStartIds)
	table.sort(dailyIds)
	table.sort(boardIds, function(a, b)
		return (quests[a].board :: any).order < (quests[b].board :: any).order
	end)
	for _, ids in byGiver do
		table.sort(ids)
	end

	local function questName(id: string): string
		local quest = quests[id]
		return if quest then quest.name else id
	end

	function M.new(): Data
		return { taken = {}, done = {}, tracked = {} }
	end

	function M.get(id: string): Quest?
		return quests[id]
	end

	-- When the next daily reset after `now` comes (weekly resets fall on daily ones).
	function M.nextReset(now: number): number
		local start = resetHour * HOUR
		return start + (math.floor((now - start) / DAY) + 1) * DAY
	end

	-- Whether any quest counts kills of this creature (most kills can skip the re-check).
	function M.countsKillsOf(npcType: string): boolean
		return killTargetSet[npcType] == true
	end

	-- Which day or week `now` falls in, turning over at resetHour UTC.
	local function period(now: number, kind: string): number
		local days = (now - resetHour * HOUR) / DAY
		return if kind == "weekly" then math.floor((days - MONDAY) / 7) else math.floor(days)
	end

	local function holdsAll(list: { C.Condition }?, ctx: C.Context, baseline: { [string]: number }?): boolean
		if list == nil then
			return true
		end
		for _, cond in list do
			if not C.holds(cond, ctx, baseline) then
				return false
			end
		end
		return true
	end

	-- A taken quest's checklist, against the kills since it was taken.
	local function checklistHolds(data: Data, id: string, ctx: C.Context): boolean
		local taken = data.taken[id]
		return taken ~= nil and holdsAll(quests[id].checklist, ctx, taken.baseline)
	end

	local function takenCount(data: Data): number
		local n = 0
		for _ in data.taken do
			n += 1
		end
		return n
	end

	local function trackNewest(data: Data, id: string)
		table.insert(data.tracked, 1, id)
		while #data.tracked > MAX_TRACKED do
			table.remove(data.tracked)
		end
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
			return if period(done.last, repeats :: string) == period(now, repeats :: string) then "cooldown" else nil
		end
		return if now - done.last < (repeats :: any).cooldown then "cooldown" else nil
	end

	-- The requires that don't hold yet (what a teaser shows).
	function M.reasons(id: string, ctx: C.Context): { C.Condition }
		local out = {}
		local quest = quests[id]
		for _, cond in if quest and quest.requires then quest.requires else {} do
			if not C.holds(cond, ctx) then
				table.insert(out, cond)
			end
		end
		return out
	end

	function M.status(data: Data, id: string, ctx: C.Context, now: number): string
		local quest = quests[id]
		if quest == nil then
			return "unknown"
		end
		if data.taken[id] then
			return if checklistHolds(data, id, ctx) then "ready" else "taken"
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
		if not holdsAll(quest.requires, ctx) then
			return "locked"
		end
		-- The story never waits on a full quest log: story quests, given by a
		-- townsperson or taking themselves, skip the cap.
		if quest.kind ~= "Story" and not quest.autoStart and takenCount(data) >= MAX_TAKEN then
			return "full"
		end
		return "available"
	end

	-- Taking and dropping -----------------------------------------------------------

	-- Takes a quest: notes the kill tally its checklist counts from (refused
	-- while a tally hasn't loaded, so kills never count from zero) and tracks it.
	function M.take(data: Data, id: string, ctx: C.Context, now: number): (boolean, string?)
		local status = M.status(data, id, ctx, now)
		if status ~= "available" then
			return false, status
		end
		local baseline = {}
		for _, target in killTargetsOf[id] do
			local tally = ctx.tally(target)
			if tally == nil then
				return false, "not loaded"
			end
			baseline[target] = tally
		end
		data.taken[id] = { at = now, baseline = baseline }
		if not quests[id].daily then
			trackNewest(data, id)
		end
		return true, nil
	end

	function M.untrack(data: Data, id: string): (boolean, string?)
		local i = table.find(data.tracked, id)
		if i == nil then
			return false, "not tracked"
		end
		table.remove(data.tracked, i)
		return true, nil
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
		M.untrack(data, id)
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

	-- Drops daily jobs left over from an earlier day, so today's start afresh.
	function M.expireDailies(data: Data, now: number): boolean
		local expired = false
		for _, id in dailyIds do
			local taken = data.taken[id]
			if taken and period(taken.at, "daily") < period(now, "daily") then
				data.taken[id] = nil
				M.untrack(data, id)
				expired = true
			end
		end
		return expired
	end

	-- Handing in ------------------------------------------------------------------

	-- Re-checks the checklist and lists what to take from the bag.
	function M.plan(data: Data, id: string, ctx: C.Context): (Plan?, string?)
		if data.taken[id] == nil or quests[id] == nil then
			return nil, "not taken"
		end
		if not checklistHolds(data, id, ctx) then
			return nil, "not ready"
		end
		local takes = {}
		for _, cond in quests[id].checklist do
			if cond.kind == "item" and cond.take then
				table.insert(takes, { key = cond.item :: string, count = cond.count :: number })
			end
		end
		return { takes = takes }, nil
	end

	-- Records a quest done and returns its rewards; nil if it wasn't taken,
	-- so the rewards can only ever come back once per completion.
	function M.finish(data: Data, id: string, now: number): Rewards?
		local quest = quests[id]
		if data.taken[id] == nil or quest == nil then
			return nil
		end
		data.taken[id] = nil
		M.untrack(data, id)
		local done = data.done[id]
		data.done[id] = { n = (if done then done.n else 0) + 1, last = now }
		return quest.rewards
	end

	-- Lists ---------------------------------------------------------------------------

	-- Taken quests whose checklist holds and whose hand-in is `turnIn` (nil:
	-- they complete by themselves), in id order.
	local function readyFor(data: Data, ctx: C.Context, turnIn: string?): { string }
		local out = {}
		for id in data.taken do
			local quest = quests[id]
			if quest and quest.turnIn == turnIn and checklistHolds(data, id, ctx) then
				table.insert(out, id)
			end
		end
		table.sort(out)
		return out
	end

	function M.autoCompletes(data: Data, ctx: C.Context): { string }
		return readyFor(data, ctx, nil)
	end

	function M.turnIns(data: Data, npc: string, ctx: C.Context): { string }
		return readyFor(data, ctx, npc)
	end

	-- Quests that take themselves now (the story's opening).
	function M.autoStarts(data: Data, ctx: C.Context, now: number): { string }
		local out = {}
		for _, id in autoStartIds do
			if M.status(data, id, ctx, now) == "available" then
				table.insert(out, id)
			end
		end
		return out
	end

	-- What a townsperson offers: quests to take now, and locked teasers with their reasons.
	function M.offers(data: Data, npc: string, ctx: C.Context, now: number): { Offer }
		local out = {}
		for _, id in byGiver[npc] or {} do
			local status = M.status(data, id, ctx, now)
			if status == "available" then
				table.insert(out, { quest = id, locked = false, reasons = {} })
			elseif status == "locked" and quests[id].tease then
				table.insert(out, { quest = id, locked = true, reasons = M.reasons(id, ctx) })
			end
		end
		return out
	end

	-- What the screens show -------------------------------------------------------------

	-- The checklist as one line ("Coyote Hide 3/5 · Wolf 2/6"), or the hand-in line once it holds.
	function M.line(data: Data, id: string, ctx: C.Context): string
		local taken = data.taken[id]
		local quest = quests[id]
		if taken == nil or quest == nil then
			return ""
		end
		if quest.turnInText and checklistHolds(data, id, ctx) then
			return quest.turnInText
		end
		local parts = {}
		for _, cond in quest.checklist do
			local have, need = C.check(cond, ctx, taken.baseline)
			local label = C.label(cond, questName)
			table.insert(parts, if C.counted(cond) and need > 1 then `{label} {math.min(have, need)}/{need}` else label)
		end
		return table.concat(parts, " · ")
	end

	-- The HUD's TrackedQuest bit: the newest tracked quest, or {} (hidden).
	function M.tracker(data: Data, ctx: C.Context): { title: string?, line: string? }
		local id = data.tracked[1]
		local quest = id and quests[id]
		if quest == nil then
			return {}
		end
		return { title = quest.name, line = M.line(data, id, ctx) }
	end

	-- "380 XP", "15 Eagles", "$60", item names: what a completion pays.
	function M.rewardList(rewards: Rewards, prices: Prices): { Reward }
		local out = {}
		if rewards.xp then
			table.insert(out, { icon = "bolt", text = `{prices.xp(rewards.xp)} XP` })
		end
		if rewards.eagles then
			table.insert(out, { icon = "eagle", text = `{prices.eagles(rewards.eagles)} Eagles` })
		end
		if rewards.dollars then
			table.insert(out, { icon = "coin", text = `${rewards.dollars}` })
		end
		for _, item in rewards.items or {} do
			local def = Items[item.key]
			local name = if def then def.name else item.key
			table.insert(out, { icon = "tool", text = if item.count > 1 then `{item.count} {name}` else name })
		end
		return out
	end

	-- The checklist one line per goal; a quest not taken yet counts from nothing.
	function M.goals(data: Data, id: string, ctx: C.Context): { Goal }
		local taken = data.taken[id]
		local out = {}
		for _, cond in quests[id].checklist do
			local have, need = C.check(cond, ctx, if taken then taken.baseline else nil)
			table.insert(out, {
				label = C.label(cond, questName),
				have = if taken then math.min(have, need) else 0,
				need = need,
			})
		end
		return out
	end

	function M.card(data: Data, id: string, ctx: C.Context, prices: Prices): Card?
		local quest = quests[id]
		if quest == nil then
			return nil
		end
		return {
			quest = id,
			name = quest.name,
			kind = quest.kind,
			about = quest.about,
			goals = M.goals(data, id, ctx),
			rewards = M.rewardList(quest.rewards, prices),
		}
	end

	local function repeatWords(quest: Quest): string
		local repeats = quest.repeats
		if repeats == "daily" then
			return "Daily"
		elseif repeats == "weekly" then
			return "Weekly"
		elseif repeats == "always" then
			return "Any time"
		end
		return if repeats == nil then "Once" else "Now and then"
	end

	local function row(data: Data, id: string, ctx: C.Context, prices: Prices): Row
		local quest = quests[id]
		return {
			quest = id,
			name = quest.name,
			about = quest.about,
			where = quest.where,
			icon = quest.icon,
			repeats = repeatWords(quest),
			goals = M.goals(data, id, ctx),
			rewards = M.rewardList(quest.rewards, prices),
			line = M.line(data, id, ctx),
			ready = quest.turnIn ~= nil and checklistHolds(data, id, ctx),
			tracked = table.find(data.tracked, id) ~= nil,
			canAbandon = data.taken[id] ~= nil and quest.kind ~= "Story" and not quest.daily,
		}
	end

	-- Taken quests: tracked first (newest first), then the rest by name.
	local function takenInOrder(data: Data): { string }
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
		return ids
	end

	-- A paid quest is no longer taken, so its goals would otherwise read as not started.
	local function showMet(goals: { Goal })
		for _, goal in goals do
			goal.have = goal.need
		end
	end

	-- The Quests tab: story quests and jobs under way, and today's daily jobs.
	function M.view(data: Data, ctx: C.Context, prices: Prices, now: number): { [string]: any }
		local story, jobs = {}, {}
		for _, id in takenInOrder(data) do
			if not quests[id].daily then
				table.insert(if quests[id].kind == "Story" then story else jobs, row(data, id, ctx, prices))
			end
		end
		local daily, dailyDone = {}, 0
		for _, id in dailyIds do
			local status = M.status(data, id, ctx, now)
			if status == "taken" or status == "ready" or status == "cooldown" then
				local card = row(data, id, ctx, prices) :: any
				card.status = if status == "cooldown" then "claimed" elseif status == "ready" then "ready" else "open"
				if status == "cooldown" then
					dailyDone += 1
					showMet(card.goals)
				end
				table.insert(daily, card)
			end
		end
		return {
			tracked = #data.tracked,
			maxTracked = MAX_TRACKED,
			story = story,
			jobs = jobs,
			daily = daily,
			dailyDone = dailyDone,
			resetAt = M.nextReset(now),
		}
	end

	-- The job board's posters, in board order. Statuses: "open", "taken",
	-- "collect", "locked" (with lock, the first reason) and "done" (until it repeats).
	function M.board(data: Data, ctx: C.Context, prices: Prices, now: number): { any }
		local out = {}
		for _, id in boardIds do
			local quest = quests[id]
			local status = M.status(data, id, ctx, now)
			if status == "waiting" or status == "retired" or (status == "locked" and not quest.tease) then
				continue
			end
			local poster = row(data, id, ctx, prices) :: any
			local board = quest.board :: any
			poster.tag = board.tag
			poster.wanted = board.wanted == true
			if status == "available" or status == "full" then
				poster.status = "open"
			elseif status == "ready" then
				poster.status = "collect"
			elseif status == "taken" then
				poster.status = "taken"
			elseif status == "locked" then
				poster.status = "locked"
				local reason = M.reasons(id, ctx)[1]
				poster.lock = if reason then C.label(reason, questName) else ""
			else
				poster.status = "done"
				showMet(poster.goals)
			end
			table.insert(out, poster)
		end
		return out
	end

	-- How many finished quests came off the board, and how many were story quests.
	function M.finished(data: Data): (number, number)
		local jobs, story = 0, 0
		for id, done in data.done do
			local quest = quests[id]
			if quest and quest.board then
				jobs += done.n
			elseif quest and quest.kind == "Story" then
				story += 1
			end
		end
		return jobs, story
	end

	-- Where each story chapter stands: "done", "now", "next" (the first not done) or "ahead".
	function M.chapters(data: Data, chapters: { { quest: string? } }): { string }
		local out, found = {}, false
		for i, chapter in chapters do
			local id = chapter.quest
			if id and data.done[id] then
				out[i] = "done"
			else
				out[i] = if id and data.taken[id] then "now" elseif found then "ahead" else "next"
				found = true
			end
		end
		return out
	end

	-- Loading ------------------------------------------------------------------------------

	-- A creature added to a taken quest's checklist after it was taken gets
	-- its baseline now, so its kills count from here: nobody gains or loses
	-- any. Skipped while that tally hasn't loaded. Returns whether the save changed.
	function M.fillBaselines(data: Data, ctx: C.Context): boolean
		local filled = false
		for id, taken in data.taken do
			for _, target in killTargetsOf[id] or {} do
				local tally = ctx.tally(target)
				if taken.baseline[target] == nil and tally ~= nil then
					taken.baseline[target] = tally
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
			if type(id) == "string" and type(done) == "table" and Whole.of(done.n, 0, Whole.MAX) >= 1 then
				data.done[id] = { n = Whole.of(done.n, 1, Whole.MAX), last = Whole.of(done.last, 0, Whole.MAX) }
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
				-- A bad baseline is dropped, never zeroed: zero would count every kill ever made.
				if type(target) == "string" and type(n) == "number" and n == n and n >= 0 then
					baseline[target] = Whole.of(n, 0, Whole.MAX)
				end
			end
			data.taken[id] = { at = Whole.of(taken.at, 0, Whole.MAX), baseline = baseline }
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
