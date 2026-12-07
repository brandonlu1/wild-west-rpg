--!strict
--[[
	KillTallies (server)
	How many of each creature every player has killed, for as long as they play.

	Architecture: NPCs and quests.
	Flow: Entities.onKilled -> KillTallies -> Saves; Quests read it (kill quests)

	A kill counts for every player credited with it who dealt their share of
	the fight (Shared.Loot.winners: the same damage-share rule loot uses), so
	tagging a creature in a crowd doesn't tick anyone's quest. Practice targets
	and players never fire the kill hook. Saved per player in section
	"tallies" as creature type -> kills (one number per creature type).

	  KillTallies.count(player, npcType)  -> number? (nil until the save is in)
	  KillTallies.onChanged(fn(player, npcType))

	To build:
	  [ ] Only count in region places, not the Missions place, once places
	      exist (decision D07: mission kills can't be farmed for quests)
	  [ ] The bestiary and achievements read it
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Entities = require(script.Parent.Parent.Core.Entities) -- for its Kill type; the service comes from the registry
local Loot = require(ReplicatedStorage.Shared.Loot)
local Whole = require(ReplicatedStorage.Shared.Util.Whole)

local KillTallies = {}

KillTallies.Needs = { "Saves", "Entities" }

local SECTION = "tallies"

local services -- every other service, by name (set in init)
local tallies: { [Player]: { [string]: number } } = {} -- the save's own table, edited in place
local listeners: { (Player, string) -> () } = {}

local function repair(raw: any): ({ [string]: number }, { string })
	local out, fixes = {}, {}
	for key, n in if type(raw) == "table" then raw else {} do
		if type(key) == "string" and type(n) == "number" and n == n and n >= 0 then
			out[key] = Whole.of(n, 0, Whole.MAX)
		else
			table.insert(fixes, `{tostring(key)}: dropped`)
		end
	end
	return out, fixes
end

local function onKilled(kill: Entities.Kill)
	for _, player in Loot.winners(kill) do
		local tally = tallies[player]
		if tally == nil then
			continue
		end
		tally[kill.type] = (tally[kill.type] or 0) + 1
		services.Saves.dirty(player)
		for _, fn in listeners do
			task.spawn(fn, player, kill.type)
		end
	end
end

function KillTallies.count(player: Player, npcType: string): number?
	local tally = tallies[player]
	return if tally then tally[npcType] or 0 else nil
end

function KillTallies.onChanged(fn: (Player, string) -> ())
	table.insert(listeners, fn)
end

function KillTallies.init(registry)
	services = registry
	services.Saves.section(SECTION, function()
		return {}
	end)
end

function KillTallies.start()
	services.Saves.onLoaded(function(player, save)
		local tally, fixes = repair(save[SECTION])
		save[SECTION] = tally
		if #fixes > 0 then
			warn(`[KillTallies] repaired {player.UserId}'s tallies: {table.concat(fixes, "; ")}`)
			services.Saves.dirty(player)
		end
		tallies[player] = tally
	end)
	services.Entities.onKilled(onKilled)
	Players.PlayerRemoving:Connect(function(player)
		tallies[player] = nil
	end)
end

return KillTallies
