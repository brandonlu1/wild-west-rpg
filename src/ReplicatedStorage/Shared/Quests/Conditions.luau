--!strict
--[[
	Quests.Conditions: one small vocabulary for "something true about a
	player right now". Quests use it for what unlocks them (`requires`) and
	what hands them in (`checklist`); the dialogue system will use it for
	which lines and choices show. Plain functions over a Context the server
	gathers, so the server and the tests share it.

	  item    C.item(key, count, take?)     `count` of an item in the bag; `take`:
	                                        handed over at hand-in
	  level   C.level(n)                    level n or more
	  quest   C.quest(id, times?)           finished at least `times` (default 1)
	  kills   C.kills({ npcType... }, n)    n kills of those creatures: since the quest
	                                        was taken in a checklist, lifetime elsewhere
	                                        (KillTallies, loot's damage share)
	  fact    C.fact(name)                  a story fact is set (Tables.Facts)
	  horses  C.horses(n?)                  n horses in the stable (default 1)
	  any     C.any(c1, c2, ...)            at least one holds
	  never   C.never(c)                    must NOT hold

	C.check(cond, ctx, baseline?) -> have, need   (done when have >= need)
	C.holds(cond, ctx, baseline?) -> boolean
	C.label(cond, questName?) -> "Wolf Pelt", "Level 10", ... (names from the tables)
	C.counted(cond) -> whether a line shows "3/5" after the label
	C.each(list, fn) calls fn on every condition, nested ones too
	C.killTargets(list) -> every creature the conditions count kills of

	ctx (gathered by the server, read once per check):
	  level            number
	  bagCount(key)    copies in the bag (worn gear never counts: it can't be handed over)
	  doneCount(id)    times a quest was finished
	  fact(name)       boolean
	  tally(npcType)   lifetime kills of that creature, nil while it hasn't loaded
	  horses()         horses owned
	baseline: npcType -> the tally when the quest was taken (checklist kills only).
]]

local FactTable = require(script.Parent.Parent.Tables.Facts)
local Items = require(script.Parent.Parent.Tables.Items)
local NpcTypes = require(script.Parent.Parent.Tables.NpcTypes)

export type Condition = {
	kind: "item" | "level" | "quest" | "kills" | "fact" | "horses" | "any" | "never",
	item: string?,
	count: number?,
	take: boolean?,
	level: number?,
	quest: string?,
	targets: { string }?,
	fact: string?,
	list: { Condition }?,
	cond: Condition?,
}
export type Context = {
	level: number,
	bagCount: (string) -> number,
	doneCount: (string) -> number,
	fact: (string) -> boolean,
	tally: (string) -> number?,
	horses: () -> number,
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

function C.horses(count: number?): Condition
	return { kind = "horses", count = count or 1 }
end

function C.any(...: Condition): Condition
	return { kind = "any", list = { ... } }
end

function C.never(cond: Condition): Condition
	return { kind = "never", cond = cond }
end

function C.each(list: { Condition }, fn: (Condition) -> ())
	for _, cond in list do
		fn(cond)
		if cond.list then
			C.each(cond.list, fn)
		end
		if cond.cond then
			C.each({ cond.cond }, fn)
		end
	end
end

function C.killTargets(list: { Condition }): { string }
	local out = {}
	C.each(list, function(cond)
		for _, target in cond.targets or {} do
			if not table.find(out, target) then
				table.insert(out, target)
			end
		end
	end)
	return out
end

-- With a baseline (a taken quest's checklist), kills since it; a target the
-- baseline lacks counts from now, so nobody gains or loses kills. With no
-- baseline at all (requires, dialogue), lifetime kills.
local function kills(cond: Condition, ctx: Context, baseline: { [string]: number }?): number
	local n = 0
	for _, target in cond.targets :: { string } do
		local now = ctx.tally(target) or 0
		if baseline == nil then
			n += now
		elseif baseline[target] then
			n += math.max(0, now - baseline[target])
		end
	end
	return n
end

local function flag(on: boolean): (number, number)
	return if on then 1 else 0, 1
end

function C.check(cond: Condition, ctx: Context, baseline: { [string]: number }?): (number, number)
	local kind = cond.kind
	if kind == "item" then
		return ctx.bagCount(cond.item :: string), cond.count :: number
	elseif kind == "level" then
		return math.min(ctx.level, cond.level :: number), cond.level :: number
	elseif kind == "quest" then
		return ctx.doneCount(cond.quest :: string), cond.count :: number
	elseif kind == "kills" then
		return kills(cond, ctx, baseline), cond.count :: number
	elseif kind == "fact" then
		return flag(ctx.fact(cond.fact :: string))
	elseif kind == "horses" then
		return ctx.horses(), cond.count :: number
	elseif kind == "any" then
		local found = false
		for _, inner in cond.list :: { Condition } do
			found = found or C.holds(inner, ctx, baseline)
		end
		return flag(found)
	elseif kind == "never" then
		return flag(not C.holds(cond.cond :: Condition, ctx, baseline))
	end
	error(`Conditions: unknown kind '{tostring(kind)}'`)
end

function C.holds(cond: Condition, ctx: Context, baseline: { [string]: number }?): boolean
	local have, need = C.check(cond, ctx, baseline)
	return have >= need
end

function C.counted(cond: Condition): boolean
	local kind = cond.kind
	return kind == "item" or kind == "kills" or ((kind == "quest" or kind == "horses") and (cond.count :: number) > 1)
end

local function creatureName(key: string): string
	local row = NpcTypes[key]
	return if type(row) == "table" and type(row.name) == "string" then row.name else key
end

-- The words for one condition. Items, creatures and facts are named from
-- their tables; questName names a quest (the Model knows its quests).
function C.label(cond: Condition, questName: ((string) -> string)?): string
	local kind = cond.kind
	if kind == "item" then
		local def = Items[cond.item :: string]
		return if def then def.name else cond.item :: string
	elseif kind == "level" then
		return `Level {cond.level}`
	elseif kind == "quest" then
		local id = cond.quest :: string
		return `Finish {if questName then questName(id) else id}`
	elseif kind == "kills" then
		local names = {}
		for _, target in cond.targets :: { string } do
			table.insert(names, creatureName(target))
		end
		return table.concat(names, " or ")
	elseif kind == "fact" then
		local fact = FactTable[cond.fact :: string]
		return if fact then fact.text else cond.fact :: string
	elseif kind == "horses" then
		return if (cond.count :: number) > 1 then "Horses of your own" else "A horse of your own"
	elseif kind == "any" then
		local parts = {}
		for _, inner in cond.list :: { Condition } do
			table.insert(parts, C.label(inner, questName))
		end
		return table.concat(parts, " or ")
	elseif kind == "never" then
		return `Not: {C.label(cond.cond :: Condition, questName)}`
	end
	return "?"
end

return C
