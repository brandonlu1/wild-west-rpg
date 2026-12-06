--!strict
--[[
	Experience (server)
	XP, levels 1 to 30, then Renown (design p4). The rules are
	Shared/Progression/Levels; the numbers are Tables/Experience.

	Architecture: progression (server side).
	Flow: Entities.onKilled, other services -> Experience -> Saves, UiBridge

	Where XP comes from:
	  creature kills   each player credited with a kill (Entities.onKilled)
	                   gets the creature's tier worth at its level, cut by
	                   how far below them it is. Players and practice
	                   targets never pay.
	  everything else  Experience.award(player, source): a key of
	                   Tables/Experience.sources (storyQuest, discovery,
	                   mining, ...), priced at the player's own level.

	The save section "progression" is { level, xp, renown }. The Player
	attribute Level mirrors the level (Inventory's gear checks read it) and
	the HUD bit "Level" gets { level, xp, xpMax, renown }: past the cap the
	level stays 30 and the bar fills the next Renown level.

	  Experience.award(player, source)  -> XP granted, or nil, "not loaded"
	  Experience.level(player)          -> the level, or nil until the save is in

	To build:
	  [ ] XP boosts (the 2x XP pass, the XP Tonic) once monetization exists
	  [ ] Hand out Renown rewards (Tables/Renown) once titles and cosmetics exist
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ExperienceTable = require(ReplicatedStorage.Shared.Tables.Experience)
local Levels = require(ReplicatedStorage.Shared.Progression.Levels)
local Renown = require(ReplicatedStorage.Shared.Tables.Renown)

local Experience = {}

Experience.Needs = { "Saves", "Entities", "UiBridge" }

local SECTION = "progression"

local services

local function progressOf(player: Player): Levels.Progress?
	local save = services.Saves.get(player)
	return save and save[SECTION]
end

local function show(player: Player, progress: Levels.Progress)
	player:SetAttribute("Level", progress.level)
	services.UiBridge.set(player, "Level", Levels.hud(progress))
end

-- The newest Renown reward earned between `from` (exclusive) and `to`.
local function rewardBetween(from: number, to: number): Renown.Reward?
	local found = nil
	for _, reward in Renown.rewards do
		if reward.renown > from and reward.renown <= to then
			found = reward
		end
	end
	return found
end

local function celebrate(player: Player, progress: Levels.Progress, levelsGained: number, renownGained: number)
	if levelsGained > 0 then
		services.UiBridge.moment(player, "LEVEL UP", `Level {progress.level}`)
	end
	if renownGained > 0 then
		local reward = rewardBetween(progress.renown - renownGained, progress.renown)
		local sub = `Renown {progress.renown}`
		if reward then
			sub ..= if reward.kind == "title" then `: title '{reward.name}'` else `: {reward.name}`
		end
		services.UiBridge.moment(player, "RENOWN", sub)
	end
end

local function grant(player: Player, amount: number)
	local save = services.Saves.get(player)
	if save == nil or amount <= 0 then
		return
	end
	local progress, levelsGained, renownGained = Levels.add(save[SECTION], amount)
	save[SECTION] = progress
	services.Saves.dirty(player)
	show(player, progress)
	celebrate(player, progress, levelsGained, renownGained)
end

local function onKilled(kill)
	for _, player in kill.killers do
		local progress = progressOf(player)
		if progress then
			grant(player, Levels.forCreature(progress.level, kill.level, kill.reward :: ExperienceTable.Tier))
		end
	end
end

function Experience.award(player: Player, source: string): (number?, string?)
	assert(typeof(player) == "Instance" and player:IsA("Player"), "Experience.award: player must be a Player")
	assert(ExperienceTable.sources[source] ~= nil, `Experience.award: no source '{source}' in Tables/Experience`)
	local progress = progressOf(player)
	if progress == nil then
		return nil, "not loaded"
	end
	local amount = Levels.forSource(progress.level, source)
	grant(player, amount)
	return amount
end

function Experience.level(player: Player): number?
	local progress = progressOf(player)
	return progress and progress.level
end

function Experience.init(registry)
	services = registry
	services.Saves.section(SECTION, Levels.fresh)
	services.Saves.onLoaded(function(player, save)
		save[SECTION] = Levels.repair(save[SECTION])
		show(player, save[SECTION])
	end)
	services.Entities.onKilled(onKilled)
end

function Experience.start() end

return Experience
