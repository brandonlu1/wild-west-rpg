--!strict
--[[
	Loot: the rules of creature drops (the numbers are in Tables.Drops),
	shared so the server's Loot service and the tests agree.

	  Loot.eligible(dealt, maxHealth, tier)   dealt enough of a creature's
	      health (its reward tier's share) to get loot
	  Loot.winners(kill)                      the players a kill pays loot,
	      each once (an Entities Kill: killers, damage, fightHealth, reward)
	  Loot.isPity(npcType, item)              whether that drop keeps bad-luck counts
	  Loot.roll(npcType, rng, misses)         one eligible player's drops,
	      { { item, count } }, and whether misses changed. rng is a Random
	      (or a stand-in in tests); misses are that player's bad-luck counts
	      by Loot.pityKey, updated in place: a miss of a `pity` entry adds
	      one, its drop clears it
	  Loot.repair(saved)                      a player's saved loot section
	      made sound: { misses }, keeping only counts for current `pity`
	      entries; also the list of what it fixed
	  Loot.chance(entry, misses)              an entry's chance after
	      bad-luck protection
	  Loot.pityKey(npcType, item)             the key misses are kept under
]]

local Drops = require(script.Parent.Tables.Drops)
local Experience = require(script.Parent.Tables.Experience)
local Items = require(script.Parent.Tables.Items)
local NpcTypes = require(script.Parent.Tables.NpcTypes)

local Loot = {}

export type Drop = { item: string, count: number }
export type Saved = { misses: { [string]: number } }

export type Rng = {
	NextNumber: (self: any) -> number,
	NextInteger: (self: any, least: number, most: number) -> number,
}

-- A typo in the tables would otherwise just never drop: check them once, at load.
for tier in Experience.creatures do
	local share = Drops.SHARE[tier]
	assert(share ~= nil and share >= 0 and share < 1, `Drops.SHARE: tier '{tier}' needs a share from 0 to under 1`)
end
for npcType, entries in Drops.tables do
	assert(NpcTypes[npcType] ~= nil, `Drops.tables: no creature '{npcType}' in Tables.NpcTypes`)
	for _, entry in entries do
		local def = Items[entry.item]
		local where = `Drops.{npcType}.{tostring(entry.item)}`
		assert(def ~= nil and not def.retired, `{where}: not a droppable item (Tables.Items)`)
		local chance = entry.chance
		assert(type(chance) == "number" and chance > 0 and chance <= 1, `{where}: chance must be a number above 0, at most 1`)
		local count = entry.count
		if count ~= nil then
			local least, most = count[1], count[2]
			local whole = #count == 2 and type(least) == "number" and type(most) == "number"
			assert(whole and least >= 1 and least <= most and least % 1 == 0 and most % 1 == 0, `{where}: count is \{ least, most \}, whole numbers from 1`)
		end
	end
end

function Loot.pityKey(npcType: string, item: string): string
	return `{npcType}/{item}`
end

function Loot.eligible(dealt: number, maxHealth: number, tier: string): boolean
	local share = Drops.SHARE[tier]
	if share == nil then
		error(`Loot.eligible: no damage share for reward tier '{tier}' (Tables.Drops)`, 2)
	end
	return maxHealth > 0 and dealt >= maxHealth * share
end

function Loot.winners(kill: { killers: { any }, damage: { [any]: number }, fightHealth: number, reward: string }): { any }
	local winners = {}
	for _, player in kill.killers do
		if not table.find(winners, player) and Loot.eligible(kill.damage[player] or 0, kill.fightHealth, kill.reward) then
			table.insert(winners, player)
		end
	end
	return winners
end

function Loot.chance(entry: Drops.Entry, misses: number): number
	if not entry.pity then
		return entry.chance
	end
	return math.min(1, entry.chance * (1 + misses * Drops.PITY))
end

function Loot.roll(npcType: string, rng: Rng, misses: { [string]: number }): ({ Drop }, boolean)
	local drops: { Drop } = {}
	local pityChanged = false
	for _, entry in Drops.tables[npcType] or {} do
		local key = if entry.pity then Loot.pityKey(npcType, entry.item) else nil
		local missed = if key then misses[key] or 0 else 0
		if rng:NextNumber() < Loot.chance(entry, missed) then
			local count = entry.count
			table.insert(drops, { item = entry.item, count = if count then rng:NextInteger(count[1], count[2]) else 1 })
			if key and missed > 0 then
				misses[key] = nil
				pityChanged = true
			end
		elseif key then
			misses[key] = missed + 1
			pityChanged = true
		end
	end
	return drops, pityChanged
end

-- Every key a bad-luck count may be kept under.
local pityKeys: { [string]: boolean } = {}
for npcType, entries in Drops.tables do
	for _, entry in entries do
		if entry.pity then
			pityKeys[Loot.pityKey(npcType, entry.item)] = true
		end
	end
end

function Loot.isPity(npcType: string, item: string): boolean
	return pityKeys[Loot.pityKey(npcType, item)] == true
end

function Loot.repair(saved: any): (Saved, { string })
	local fixes = {}
	local misses = {}
	local old = if type(saved) == "table" and type(saved.misses) == "table" then saved.misses else nil
	if old == nil then
		if saved ~= nil then
			table.insert(fixes, "not a loot section")
		end
		return { misses = misses }, fixes
	end
	for key, count in old do
		if pityKeys[key] and type(count) == "number" and count >= 1 and count % 1 == 0 then
			misses[key] = count
		else
			table.insert(fixes, `dropped misses '{tostring(key)}'`)
		end
	end
	return { misses = misses }, fixes
end

return Loot
