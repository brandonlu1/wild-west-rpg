--!strict
--[[
	Quests.Conditions: one small vocabulary for "something true about a
	player right now". Quests use it for what unlocks them (`requires`) and
	what hands them in (`checklist`); the dialogue system will use it for
	which lines and choices show. Plain functions over facts the server
	gathers, so the server and the tests share it.

	  item   C.item(key, count, take?)     `count` of an item in the bag; `take`:
	                                       handed over at hand-in
	  level  C.level(n)                    level n or more
	  quest  C.quest(id, times?)           finished at least `times` (default 1)
	  kills  C.kills({ npcType... }, n)    n kills of those creatures since the
	                                       quest was taken (Tallies, Loot's damage share)
	  fact   C.fact(name)                  a story fact is set (Tables.Facts)
	  owns   C.owns("horse", n?)           n horses in the stable (default 1)
	  any    C.any(c1, c2, ...)            at least one holds
	  never  C.never(c)                    must NOT hold

	C.check(cond, facts, baseline?) -> have, need   (done when have >= need)
	C.holds(cond, facts, baseline?) -> boolean
	C.label(cond, nameOf) -> "Wolf Pelt", "Level 10", ...
	C.counted(cond) -> whether a line shows "3/5" after the label (things you gather or kill)

	facts (gathered by the server, read once per check):
	  level            number
	  bagCount(key)    copies in the bag (worn gear never counts: it can't be handed over)
	  doneCount(id)    times a quest was finished
	  fact(name)       boolean
	  tally(npcType)   lifetime kills of that creature
	  stable()         horses owned
	baseline: npcType -> the tally when the quest was taken (kills only).
]]

export type Condition = {
	kind: "item" | "level" | "quest" | "kills" | "fact" | "owns" | "any" | "never",
	item: string?,
	count: number?,
	take: boolean?,
	level: number?,
	quest: string?,
	targets: { string }?,
	fact: string?,
	what: string?,
	list: { Condition }?,
	cond: Condition?,
}
export type Facts = {
	level: number,
	bagCount: (string) -> number,
	doneCount: (string) -> number,
	fact: (string) -> boolean,
	tally: (string) -> number,
	stable: () -> number,
}

local C = {}

function C.item(key: string, count: number, take: boolean?): Condition
	return { kind = "item", item = key, count = count, take = take == true }
end

function C.level(n: number): Condition
	return { kind = "level", level = n }
end

function C.quest(id: string, times: number?): Condition
	return { kind = "quest", quest = id, count = times or 1 }
end

function C.kills(targets: { string }, count: number): Condition
	return { kind = "kills", targets = targets, count = count }
end

function C.fact(name: string): Condition
	return { kind = "fact", fact = name }
end

function C.owns(what: string, count: number?): Condition
	return { kind = "owns", what = what, count = count or 1 }
end

function C.any(...: Condition): Condition
	return { kind = "any", list = { ... } }
end

function C.never(cond: Condition): Condition
	return { kind = "never", cond = cond }
end

-- Kills of `targets` since the baseline. A target with no baseline (added to
-- the quest after it was taken) counts from now: nobody gains or loses kills.
local function killsSince(cond: Condition, facts: Facts, baseline: { [string]: number }?): number
	local n = 0
	for _, target in cond.targets :: { string } do
		local now = facts.tally(target)
		local from = baseline and baseline[target]
		n += if from then math.max(0, now - from) else 0
	end
	return n
end

local function flag(on: boolean): (number, number)
	return if on then 1 else 0, 1
end

function C.check(cond: Condition, facts: Facts, baseline: { [string]: number }?): (number, number)
	local kind = cond.kind
	if kind == "item" then
		return facts.bagCount(cond.item :: string), cond.count :: number
	elseif kind == "level" then
		return math.min(facts.level, cond.level :: number), cond.level :: number
	elseif kind == "quest" then
		return facts.doneCount(cond.quest :: string), cond.count :: number
	elseif kind == "kills" then
		return killsSince(cond, facts, baseline), cond.count :: number
	elseif kind == "fact" then
		return flag(facts.fact(cond.fact :: string))
	elseif kind == "owns" then
		return facts.stable(), cond.count :: number
	elseif kind == "any" then
		for _, inner in cond.list :: { Condition } do
			if C.holds(inner, facts, baseline) then
				return 1, 1
			end
		end
		return 0, 1
	elseif kind == "never" then
		return flag(not C.holds(cond.cond :: Condition, facts, baseline))
	end
	error(`Conditions: unknown kind '{tostring(kind)}'`)
end

function C.holds(cond: Condition, facts: Facts, baseline: { [string]: number }?): boolean
	local have, need = C.check(cond, facts, baseline)
	return have >= need
end

-- The words for one condition; nameOf(kind, key) names an item, quest or creature.
function C.label(cond: Condition, nameOf: (string, string) -> string): string
	local kind = cond.kind
	if kind == "item" then
		return nameOf("item", cond.item :: string)
	elseif kind == "level" then
		return `Level {cond.level}`
	elseif kind == "quest" then
		return `Finish {nameOf("quest", cond.quest :: string)}`
	elseif kind == "kills" then
		local names = {}
		for _, target in cond.targets :: { string } do
			table.insert(names, nameOf("creature", target))
		end
		return table.concat(names, " or ")
	elseif kind == "fact" then
		return nameOf("fact", cond.fact :: string)
	elseif kind == "owns" then
		return if (cond.count or 1) > 1 then "Horses of your own" else "A horse of your own"
	elseif kind == "any" then
		local parts = {}
		for _, inner in cond.list :: { Condition } do
			table.insert(parts, C.label(inner, nameOf))
		end
		return table.concat(parts, " or ")
	elseif kind == "never" then
		return `Not: {C.label(cond.cond :: Condition, nameOf)}`
	end
	return "?"
end

function C.counted(cond: Condition): boolean
	local kind = cond.kind
	return kind == "item" or kind == "kills" or ((kind == "quest" or kind == "owns") and (cond.count or 1) > 1)
end

-- Every creature a list of conditions counts kills of (for the baseline at take).
function C.killTargets(list: { Condition }): { string }
	local out = {}
	local function walk(cond: Condition)
		if cond.kind == "kills" then
			for _, target in cond.targets :: { string } do
				if not table.find(out, target) then
					table.insert(out, target)
				end
			end
		end
		for _, inner in cond.list or {} do
			walk(inner)
		end
		if cond.cond then
			walk(cond.cond)
		end
	end
	for _, cond in list do
		walk(cond)
	end
	return out
end

return C
