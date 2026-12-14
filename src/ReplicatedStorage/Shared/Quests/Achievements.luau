--!strict
--[[
	Quests.Achievements: the rules of the lifetime goals (Tables.Achievements)
	as plain functions over the save (section "achievements"):
	  claimed  achievement id -> tiers paid out
	  titles   titles earned, oldest first
]]

local Table = require(script.Parent.Parent.Tables.Achievements)
local Whole = require(script.Parent.Parent.Util.Whole)

export type Data = { claimed: { [string]: number }, titles: { string } }
-- What the game has counted for a player; nil while it hasn't loaded.
export type Count = (Table.Counter) -> number?
export type Row = {
	feat: string,
	name: string,
	ask: string,
	category: string,
	icon: string,
	have: number,
	need: number,
	tier: number, -- the tier being worked on (the last one once complete)
	tiers: number,
	claimed: number,
	prize: string,
	claimable: boolean,
	complete: boolean,
}

local Achievements = {}

function Achievements.new(): Data
	return { claimed = {}, titles = {} }
end

local function prizeText(tier: Table.Tier): string
	return if tier.title then `Title: {tier.title}` else `${tier.dollars}`
end

-- One row per achievement, in table order.
function Achievements.view(data: Data, count: Count): { Row }
	local ids = {}
	for id in Table do
		table.insert(ids, id)
	end
	table.sort(ids, function(a, b)
		return Table[a].order < Table[b].order
	end)
	local rows = {}
	for _, id in ids do
		local def = Table[id]
		local claimed = math.min(data.claimed[id] or 0, #def.tiers)
		local complete = claimed >= #def.tiers
		local index = math.min(claimed + 1, #def.tiers)
		local tier = def.tiers[index]
		local have = math.min(count(def.counter) or 0, tier.goal)
		table.insert(rows, {
			feat = id,
			name = def.name,
			ask = (string.gsub(def.ask, "{n}", tostring(tier.goal))),
			category = def.category,
			icon = def.icon,
			have = have,
			need = tier.goal,
			tier = index,
			tiers = #def.tiers,
			claimed = claimed,
			prize = if complete then "" else prizeText(tier),
			claimable = not complete and have >= tier.goal,
			complete = complete,
		})
	end
	return rows
end

-- The tier a claim would pay now; nil and why when there is none.
function Achievements.next(data: Data, id: string, count: Count): (Table.Tier?, string?)
	local def = Table[id]
	if def == nil then
		return nil, "unknown"
	end
	local tier = def.tiers[(data.claimed[id] or 0) + 1]
	if tier == nil then
		return nil, "complete"
	end
	local have = count(def.counter)
	if have == nil then
		return nil, "not loaded"
	end
	if have < tier.goal then
		return nil, "not ready"
	end
	return tier, nil
end

-- Records the tier Achievements.next answered as paid.
function Achievements.mark(data: Data, id: string, tier: Table.Tier)
	data.claimed[id] = (data.claimed[id] or 0) + 1
	if tier.title and not table.find(data.titles, tier.title) then
		table.insert(data.titles, tier.title)
	end
end

-- Claims of an achievement that left the table are kept, so it never pays twice if it returns.
function Achievements.repair(raw: any): (Data, { string })
	if type(raw) ~= "table" then
		return Achievements.new(), if raw == nil then {} else { "no achievement data: a new one" }
	end
	local data, fixes = Achievements.new(), {}
	for id, n in if type(raw.claimed) == "table" then raw.claimed else {} do
		if type(id) == "string" and type(n) == "number" and n == n and n >= 0 then
			data.claimed[id] = Whole.of(n, 0, Whole.MAX)
		else
			table.insert(fixes, `claimed {tostring(id)}: dropped`)
		end
	end
	for _, title in if type(raw.titles) == "table" then raw.titles else {} do
		if type(title) == "string" and not table.find(data.titles, title) then
			table.insert(data.titles, title)
		end
	end
	return data, fixes
end

return Achievements
