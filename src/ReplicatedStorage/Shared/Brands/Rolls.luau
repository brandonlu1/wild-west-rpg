--!strict
--[[
	Rolls: the rules of Brand rolls (design p6) as plain functions, on the
	save section "rolls" (Server Progression/BrandRolls keeps it). The numbers
	are Tables.BrandRolls; the Brands are Tables.Brands.pool.

	A roll picks a rarity by the odds, then a Brand of that rarity: one the
	player doesn't own; once they own them all, one not yet mastered, which
	gains mastery (a repeat); once all are mastered, the roll has nothing to
	give and is marked `returned`, so it isn't charged.

	Pity counts every roll that is charged, however it was paid (a `returned`
	roll brings no guarantee closer, though it uses up one it lands on):
	  - the legendaryBy-th roll since the last Legendary is a Legendary;
	  - every epicEvery-th roll (10th, 20th, ...) is Epic or better, with the
	    Legendary chance unchanged and the rest of it Epic.

	  state = { rolls, sinceLegendary, tokens }
	  Rolls.fresh()
	  Rolls.repair(raw)                   -> state, fixes
	  Rolls.untilLegendary(state)         -> 1 when the next roll is certain to be one
	  Rolls.untilEpic(state)              -> 1 when the next roll is certain to be Epic or better
	  Rolls.brandsOf(rarity)              -> the pool's keys of that rarity
	  Rolls.odds(state)                   -> { {rarity, percent, usual} }  the next roll's
	  Rolls.packGuarantees(state, count)  -> { {roll, odds, ifLegendarySooner?} }
	      the rolls of a `count`-roll purchase a guarantee changes, by their place
	      in it, if none before is free; `odds` are rows like Tables.BrandRolls.odds;
	      `ifLegendarySooner` is a Legendary guarantee's odds once an earlier
	      Legendary has reset its counter
	  Rolls.mayGiveNothing(owned, count)  -> whether any of the next `count` rolls could be
	      free (nothing to give), which moves each later guarantee one roll on
	  Rolls.brandOdds(state, owned)       -> { {key, name, rarity, percent, owned} }  the next roll's
	  Rolls.draw(state, owned, count, random) -> results, after
	      `count` rolls. Changes nothing passed in; `random()` is in [0, 1).
	      result = { key, name, rarity, isNew, mastery?, returned?, pity?, waited? }
	        mastery  xp a repeat gives that Brand
	        returned nothing left to give: not charged
	        pity     the guarantee on that roll ("Legendary" or "Epic")
	        waited   for a Legendary, the rolls it took since the one before

	`owned` maps each owned Brand's key to its mastery xp.
]]

local BrandRolls = require(script.Parent.Parent.Tables.BrandRolls)
local Brands = require(script.Parent.Parent.Tables.Brands)
local Whole = require(script.Parent.Parent.Util.Whole)
local Mastery = require(script.Parent.Mastery)

export type State = { rolls: number, sinceLegendary: number, tokens: number }
export type OwnedXp = { [string]: number }
export type Pity = "Legendary" | "Epic"
export type Chance = { outcome: string, percent: number }
export type PackGuarantee = { roll: number, odds: { Chance }, ifLegendarySooner: { Chance }? }
export type Result = {
	key: string,
	name: string,
	rarity: string,
	isNew: boolean,
	mastery: number?,
	returned: boolean?,
	pity: Pity?,
	waited: number?,
}

local Rolls = {}

-- The order odds are listed and picked in.
Rolls.RARITIES = Brands.RARITIES

local usualPercent: { [string]: number } = {}
do
	local total = 0
	for _, chance in BrandRolls.odds do
		assert(table.find(Rolls.RARITIES, chance.outcome), `BrandRolls.odds: '{chance.outcome}' is not a rarity`)
		usualPercent[chance.outcome] = chance.percent
		total += chance.percent
	end
	assert(total == 100, `BrandRolls.odds add to {total}, not 100`)
end

local keysOf: { [string]: { string } } = {}
for _, rarity in Rolls.RARITIES do
	assert(usualPercent[rarity] ~= nil, `BrandRolls.odds: no chance for {rarity}`)
	local keys = {}
	for key, entry in Brands.pool do
		if entry.rarity == rarity then
			table.insert(keys, key)
		end
	end
	assert(#keys > 0, `Brands.pool has no {rarity} Brand to roll`)
	table.sort(keys)
	keysOf[rarity] = keys
end

function Rolls.brandsOf(rarity: string): { string }
	return table.clone(keysOf[rarity])
end

function Rolls.fresh(): State
	return { rolls = 0, sinceLegendary = 0, tokens = 0 }
end

function Rolls.repair(raw: any): (State, { string })
	local fixes: { string } = {}
	local state = Rolls.fresh()
	if type(raw) ~= "table" then
		table.insert(fixes, "no rolls section: started fresh")
		return state, fixes
	end
	-- A count too high since a Legendary clamps to "one is next", so it stays due.
	local most = { rolls = Whole.MAX, sinceLegendary = BrandRolls.legendaryBy - 1, tokens = Whole.MAX }
	for name, high in most do
		local value = raw[name]
		local kept = Whole.of(value, 0, high)
		if value ~= nil and value ~= kept then
			table.insert(fixes, `{name} was {tostring(value)}: set to {kept}`)
		end
		(state :: any)[name] = kept
	end
	return state, fixes
end

function Rolls.untilLegendary(state: State): number
	return BrandRolls.legendaryBy - state.sinceLegendary
end

function Rolls.untilEpic(state: State): number
	return BrandRolls.epicEvery - state.rolls % BrandRolls.epicEvery
end

local function pityOf(state: State): Pity?
	if Rolls.untilLegendary(state) <= 1 then
		return "Legendary"
	elseif Rolls.untilEpic(state) == 1 then
		return "Epic"
	end
	return nil
end

-- The next roll's chance of each rarity, in whole percent.
local function percentsOf(state: State): { [string]: number }
	local pity = pityOf(state)
	if pity == "Legendary" then
		return { Common = 0, Rare = 0, Epic = 0, Legendary = 100 }
	elseif pity == "Epic" then
		local legendary = usualPercent.Legendary
		return { Common = 0, Rare = 0, Epic = 100 - legendary, Legendary = legendary }
	end
	return usualPercent
end

local function isMastered(xp: number): boolean
	return (Mastery.levelOf(xp)) >= Brands.MASTERY.maxLevel
end

assert(BrandRolls.repeatMasteryXp > 0, "BrandRolls.repeatMasteryXp must be above 0")

-- The fewest rolls that take one Brand to mastered: one to own it, then repeats.
local function rollsToMaster(xp: number?): number
	if xp == nil then
		return 1 + math.ceil(Mastery.FULL_XP / BrandRolls.repeatMasteryXp)
	end
	return math.max(0, math.ceil((Mastery.FULL_XP - xp) / BrandRolls.repeatMasteryXp))
end

-- The counters after one roll; a free one off a guarantee isn't `counted`.
local function advance(state: State, legendary: boolean, counted: boolean)
	if counted then
		state.rolls += 1
		state.sinceLegendary += 1
	end
	if legendary then
		state.sinceLegendary = 0
	end
end

-- The Brands a roll of `rarity` can give a player who owns `owned`.
local function candidatesOf(rarity: string, owned: OwnedXp): { string }
	local unowned, unmastered = {}, {}
	for _, key in keysOf[rarity] do
		local xp = owned[key]
		if xp == nil then
			table.insert(unowned, key)
		elseif not isMastered(xp) then
			table.insert(unmastered, key)
		end
	end
	if #unowned > 0 then
		return unowned
	end
	return if #unmastered > 0 then unmastered else keysOf[rarity]
end

local function chancesOf(percents: { [string]: number }): { Chance }
	local rows = {}
	for _, rarity in Rolls.RARITIES do
		table.insert(rows, { outcome = rarity, percent = percents[rarity] })
	end
	return rows
end

function Rolls.packGuarantees(state: State, count: number): { PackGuarantee }
	local guarantees: { PackGuarantee } = {}
	local walk = table.clone(state)
	for roll = 1, count do
		local pity = pityOf(walk)
		if pity ~= nil then
			local guarantee: PackGuarantee = { roll = roll, odds = chancesOf(percentsOf(walk)) }
			if pity == "Legendary" and roll > 1 then
				guarantee.ifLegendarySooner = chancesOf(percentsOf({ rolls = walk.rolls, sinceLegendary = 0, tokens = walk.tokens }))
			end
			table.insert(guarantees, guarantee)
		end
		advance(walk, pity == "Legendary", true)
	end
	return guarantees
end

-- A roll gives nothing only once its rarity is all mastered, and each roll
-- takes one Brand at most one step closer.
function Rolls.mayGiveNothing(owned: OwnedXp, count: number): boolean
	for _, rarity in Rolls.RARITIES do
		local needed = 0
		for _, key in keysOf[rarity] do
			needed += rollsToMaster(owned[key])
		end
		if needed < count then
			return true
		end
	end
	return false
end

function Rolls.odds(state: State): { { rarity: string, percent: number, usual: number } }
	local percents = percentsOf(state)
	local rows = {}
	for _, rarity in Rolls.RARITIES do
		table.insert(rows, { rarity = rarity, percent = percents[rarity], usual = usualPercent[rarity] })
	end
	return rows
end

function Rolls.brandOdds(state: State, owned: OwnedXp)
	local percents = percentsOf(state)
	local rows: { { key: string, name: string, rarity: string, percent: number, owned: boolean } } = {}
	for _, rarity in Rolls.RARITIES do
		local candidates = candidatesOf(rarity, owned)
		for _, key in keysOf[rarity] do
			table.insert(rows, {
				key = key,
				name = Brands.pool[key].name,
				rarity = rarity,
				percent = if table.find(candidates, key) then percents[rarity] / #candidates else 0,
				owned = owned[key] ~= nil,
			})
		end
	end
	return rows
end

local function pickRarity(percents: { [string]: number }, sample: number): string
	local reached = 0
	for _, rarity in Rolls.RARITIES do
		reached += percents[rarity]
		if sample * 100 < reached then
			return rarity
		end
	end
	error(`Rolls: random() gave {sample}, outside [0, 1)`)
end

function Rolls.draw(state: State, owned: OwnedXp, count: number, random: () -> number): ({ Result }, State)
	local after = table.clone(state)
	local has = table.clone(owned)
	local results: { Result } = {}
	for _ = 1, count do
		local pity = pityOf(after)
		local rarity = pickRarity(percentsOf(after), random())
		local candidates = candidatesOf(rarity, has)
		local key = candidates[math.floor(random() * #candidates) + 1]
		local xp = has[key]
		local isNew, mastery, returned = xp == nil, nil, nil
		if xp == nil then
			has[key] = 0
		elseif isMastered(xp) then
			returned = true
		else
			mastery = BrandRolls.repeatMasteryXp
			has[key] = xp + mastery
		end
		-- Free rolls mustn't walk a player to a guarantee. One on a guaranteed
		-- roll still counts, or that guarantee would stay due for ever.
		local counted = not returned or pity ~= nil
		local waited = if rarity == "Legendary" and counted then after.sinceLegendary + 1 else nil
		advance(after, rarity == "Legendary", counted)
		table.insert(results, {
			key = key,
			name = Brands.pool[key].name,
			rarity = rarity,
			isNew = isNew,
			mastery = mastery,
			returned = returned,
			pity = pity,
			waited = waited,
		})
	end
	return results, after
end

return Rolls
