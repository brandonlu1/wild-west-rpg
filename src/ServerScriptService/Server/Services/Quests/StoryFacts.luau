--!strict
--[[
	StoryFacts (server)
	The story facts that are true for each player ("broke the Sundown Gang").

	Architecture: NPCs and quests.
	Flow: Quests (rewards), later dialogue and missions -> StoryFacts -> Saves;
	Quests and dialogue read it (Conditions.fact)

	Every fact is declared in Shared.Tables.Facts; setting an undeclared one is
	a bug and errors, so a typo can't silently lock a quest. Facts are only
	ever set, never cleared. Saved per player in section "facts" as
	name -> true.

	  StoryFacts.has(player, name)  -> boolean? (nil until the save is in)
	  StoryFacts.set(player, name)  -> ok, error?   "not loaded"; errors on an undeclared name
	  StoryFacts.onChanged(fn(player, name))
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FactTable = require(ReplicatedStorage.Shared.Tables.Facts)

local StoryFacts = {}

StoryFacts.Needs = { "Saves" }

local SECTION = "facts"

local services -- every other service, by name (set in init)
local facts: { [Player]: { [string]: boolean } } = {} -- the save's own table, edited in place
local listeners: { (Player, string) -> () } = {}

-- Keeps every true fact, even one that left the table (nothing is lost).
local function repair(raw: any): ({ [string]: boolean }, { string })
	local out, fixes = {}, {}
	for name, on in if type(raw) == "table" then raw else {} do
		if type(name) == "string" and on == true then
			out[name] = true
		else
			table.insert(fixes, `{tostring(name)}: dropped`)
		end
	end
	return out, fixes
end

function StoryFacts.has(player: Player, name: string): boolean?
	local known = facts[player]
	return if known then known[name] == true else nil
end

function StoryFacts.set(player: Player, name: string): (boolean, string?)
	assert(FactTable[name] ~= nil, `StoryFacts.set: no fact '{name}' in Tables.Facts`)
	local known = facts[player]
	if known == nil then
		return false, "not loaded"
	end
	if known[name] then
		return true, nil
	end
	known[name] = true
	services.Saves.dirty(player)
	for _, fn in listeners do
		task.spawn(fn, player, name)
	end
	return true, nil
end

function StoryFacts.onChanged(fn: (Player, string) -> ())
	table.insert(listeners, fn)
end

function StoryFacts.init(registry)
	services = registry
	services.Saves.section(SECTION, function()
		return {}
	end)
end

function StoryFacts.start()
	services.Saves.onLoaded(function(player, save)
		local known, fixes = repair(save[SECTION])
		save[SECTION] = known
		if #fixes > 0 then
			warn(`[StoryFacts] repaired {player.UserId}'s facts: {table.concat(fixes, "; ")}`)
			services.Saves.dirty(player)
		end
		facts[player] = known
	end)
	Players.PlayerRemoving:Connect(function(player)
		facts[player] = nil
	end)
end

return StoryFacts
