--!strict
--[[
	Achievements (server)
	The lifetime goals of the Quests tab (Tables.Achievements): counts them from
	what the game already saves and pays each tier once, when the player claims
	it.

	Architecture: NPCs and quests.
	Flow: KillTallies, Experience, Discovery, Quests -> Achievements -> Saves
	(section "achievements"), Wallet; the rows travel with the Quests tab's data

	Intent (Shared/Screens/Satchel): Quests.ClaimFeat { feat }.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Flows = require(ReplicatedStorage.Shared.Economy.Flows)
local Rules = require(ReplicatedStorage.Shared.Quests.Achievements)
local AchievementTable = require(ReplicatedStorage.Shared.Tables.Achievements)

local Achievements = {}

Achievements.Needs = { "Saves", "UiBridge", "Quests", "Wallet", "Experience", "KillTallies", "Discovery" }

local SECTION = "achievements"

local services
local books: { [Player]: Rules.Data } = {} -- the save's own table, edited in place

-- How each counter kind is read; nil while what it reads hasn't loaded.
local COUNTERS: { [string]: (Player, AchievementTable.Counter) -> number? } = {
	level = function(player)
		return services.Experience.level(player)
	end,
	jobs = function(player)
		local jobs = services.Quests.finished(player)
		return jobs
	end,
	story = function(player)
		local _, story = services.Quests.finished(player)
		return story
	end,
	kills = function(player, counter)
		local total = 0
		for _, target in counter.targets :: { string } do
			local n = services.KillTallies.count(player, target)
			if n == nil then
				return nil
			end
			total += n
		end
		return total
	end,
	beasts = function(player, counter)
		local felled = 0
		for _, target in counter.targets :: { string } do
			local n = services.KillTallies.count(player, target)
			if n == nil then
				return nil
			end
			felled += math.min(n, 1)
		end
		return felled
	end,
	places = function(player)
		local data = services.Discovery.found(player)
		if data == nil then
			return nil
		end
		local found = 0
		for _ in data.found do
			found += 1
		end
		return found
	end,
	place = function(player, counter)
		local data = services.Discovery.found(player)
		if data == nil then
			return nil
		end
		return if data.found[counter.place :: string] then 1 else 0
	end,
}

local function countFor(player: Player): Rules.Count
	return function(counter)
		return COUNTERS[counter.kind](player, counter)
	end
end

local function claim(player: Player, id: string): (boolean, string?)
	local book = books[player]
	if book == nil then
		return false, "Still loading your save."
	end
	local tier, err = Rules.next(book, id, countFor(player))
	if tier == nil then
		return false, if err == "not ready" then "Not earned yet." else "Nothing to claim."
	end
	if tier.dollars then
		if not services.Wallet.canTake(player, tier.dollars) then
			return false, "Your purse is full."
		end
		local ok, why = services.Wallet.pay(player, tier.dollars, Flows.achievement(id))
		if not ok then
			warn(`[Achievements] {player.Name} got no dollars for {id}: {why}`)
			return false, "That didn't work. Try again."
		end
	end
	Rules.mark(book, id, tier)
	services.Saves.dirty(player)
	services.Quests.refresh(player)
	return true, nil
end

function Achievements.init(registry)
	services = registry
	services.Saves.section(SECTION, Rules.new)
	for id, def in AchievementTable do
		assert(COUNTERS[def.counter.kind], `Achievements: {id} counts '{def.counter.kind}', which nothing reads`)
	end
end

function Achievements.start()
	services.Saves.onLoaded(function(player: Player, save: any)
		local book, fixes = Rules.repair(save[SECTION])
		save[SECTION] = book
		if #fixes > 0 then
			warn(`[Achievements] repaired {player.UserId}'s achievements: {table.concat(fixes, "; ")}`)
			services.Saves.dirty(player)
		end
		books[player] = book
		services.Quests.refresh(player)
	end)
	services.Quests.extendView("feats", function(player)
		local book = books[player]
		return if book then Rules.view(book, countFor(player)) else nil
	end)
	-- A finished quest already refreshes the tab.
	services.KillTallies.onChanged(services.Quests.refresh)
	services.Discovery.onFound(services.Quests.refresh)
	services.UiBridge.on("Quests.ClaimFeat", function(player, payload)
		return claim(player, payload.feat)
	end)
	Players.PlayerRemoving:Connect(function(player)
		books[player] = nil
	end)
end

return Achievements
