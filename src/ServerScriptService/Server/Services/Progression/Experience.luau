--!strict
--[[
	Experience (server)
	XP, levels 1 to 30, then Renown (design p4). The rules are
	Shared/Progression/Levels; the numbers are Tables/Experience.

	Architecture: progression (server side).
	Flow: Entities.onKilled, other services -> Experience -> Saves, UiBridge

	Where XP comes from:
	  creature kills   each player credited with a kill (Entities.onKilled)
	                   gets the creature's tier worth at its level (at most
	                   OVER_GAP above theirs), cut by how far below them it
	                   is. Players and practice targets never pay.
	  everything else  Experience.award(player, source): a key of
	                   Tables/Experience.sources (storyQuest, discovery,
	                   mining, ...), priced at the player's own level.
	Every award is multiplied by the player's XP boosts (XpBoosts: the XP
	Tonic, the 2x XP pass, a Round on the House) and the live XpScale, then
	rounded once.

	The save section "progression" is { level, xp, renown }. The Player
	attribute Level mirrors the level (Inventory and vendors read it) and
	the HUD bit "Level" gets { level, xp, xpMax, renown }, at most once a
	frame: past the cap the level stays 30 and the bar fills Renown. Each
	grant also shows its XP as a chip by the XP line (UiBridge.gain).

	  Experience.award(player, source)  -> XP granted, or nil, "not loaded"
	  Experience.level(player)          -> the level, or nil until the save is in
	  Experience.onLevelChanged(fn(player, level))   after a level up
	  Experience.set(player, level, renown)  -> true, or false, "not loaded"; test tools only

	To build:
	  [ ] Hand out Renown rewards (Tables/Renown) once titles and cosmetics exist
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BodyStats = require(ReplicatedStorage.Shared.Progression.BodyStats)
local EagleIncome = require(ReplicatedStorage.Shared.Economy.EagleIncome)
local Entities = require(script.Parent.Parent.Core.Entities) -- for its Kill type; the service comes from the registry
local ExperienceTable = require(ReplicatedStorage.Shared.Tables.Experience)
local Levels = require(ReplicatedStorage.Shared.Progression.Levels)
local Renown = require(ReplicatedStorage.Shared.Tables.Renown)
local SkillRules = require(ReplicatedStorage.Shared.Progression.SkillRules)
local Words = require(ReplicatedStorage.Shared.Notices.Words)

local Experience = {}

Experience.Needs = { "Saves", "Entities", "UiBridge", "LiveConfig", "XpBoosts" }

local SECTION = "progression"

local services
local levelListeners: { (Player, number) -> () } = {}
local showPending: { [Player]: true } = {}

local function show(player: Player, progress: Levels.Progress)
	if player:GetAttribute("Level") ~= progress.level then
		player:SetAttribute("Level", progress.level)
	end
	services.UiBridge.set(player, "Level", Levels.hud(progress))
end

-- One HUD update a frame: a Brand that drops a whole pack pays once per kill.
local function showSoon(player: Player)
	if showPending[player] then
		return
	end
	showPending[player] = true
	task.defer(function()
		showPending[player] = nil
		local save = services.Saves.get(player)
		if save and player.Parent then
			show(player, save[SECTION])
		end
	end)
end

-- BodyStats.compute's bonus for a character with no Body ranks: health from the level alone.
local function levelOnly(_stat: string): number
	return 0
end

-- What climbing from `from` to `level` gives, worked out by the rules that give it (a skill
-- point a level, max health, the Eagles service's level-up pay), so the card can't disagree.
local function levelReward(from: number, level: number): Words.LevelReward
	local fresh = SkillRules.fresh()
	local pointsBefore = SkillRules.points(fresh, "skill", { skill = from })
	local pointsAfter = SkillRules.points(fresh, "skill", { skill = level })
	return {
		points = pointsAfter - pointsBefore,
		health = BodyStats.compute(level, 0, levelOnly).maxHealth - BodyStats.compute(from, 0, levelOnly).maxHealth,
		eagles = (EagleIncome.levelUps(from, level)),
	}
end

-- The title cards go out after this step, so whatever paid the XP (a quest handed in, a place
-- found) shows its own card first.
local function celebrate(player: Player, progress: Levels.Progress, levelsGained: number, renownGained: number)
	local moments: { Words.Moment } = {}
	if levelsGained > 0 then
		table.insert(moments, Words.levelUp(progress.level, levelReward(progress.level - levelsGained, progress.level)))
	end
	if renownGained > 0 then
		local rewards = Renown.between(progress.renown - renownGained, progress.renown)
		if #rewards == 0 then
			table.insert(moments, Words.renown(progress.renown))
		end
		for _, reward in rewards do -- title cards queue, one each
			local what = if reward.kind == "title" then `Title: {reward.name}` else reward.name
			table.insert(moments, Words.renown(reward.renown, what))
		end
	end
	if #moments == 0 then
		return
	end
	task.defer(function()
		if player.Parent then
			for _, moment in moments do
				services.UiBridge.moment(player, moment)
			end
		end
	end)
end

-- Adds XP after the live XpScale (Tables.LiveSettings) and the player's boosts; returns what was added.
local function grant(player: Player, save: any, base: number): number
	local amount = services.LiveConfig.scale("XpScale", base * services.XpBoosts.multiplier(player))
	if amount <= 0 then
		return 0
	end
	local progress, levelsGained, renownGained = Levels.add(save[SECTION], amount)
	save[SECTION] = progress
	services.Saves.dirty(player)
	showSoon(player)
	services.UiBridge.gain(player, "xp", amount)
	celebrate(player, progress, levelsGained, renownGained)
	if levelsGained > 0 then
		for _, fn in levelListeners do
			task.spawn(fn, player, progress.level)
		end
	end
	return amount
end

local function onKilled(kill: Entities.Kill)
	for _, player in kill.killers do
		local save = services.Saves.get(player)
		if save then
			grant(player, save, Levels.forCreature(save[SECTION].level, kill.level, kill.reward))
		else
			warn(`[Experience] {player.Name} got no XP for {kill.name}: their save isn't loaded`)
		end
	end
end

function Experience.award(player: Player, source: string): (number?, string?)
	assert(typeof(player) == "Instance" and player:IsA("Player"), "Experience.award: player must be a Player")
	assert(ExperienceTable.sources[source] ~= nil, `Experience.award: no source '{source}' in Tables/Experience`)
	local save = services.Saves.get(player)
	if save == nil then
		return nil, "not loaded"
	end
	return grant(player, save, Levels.forSource(save[SECTION].level, source))
end

function Experience.level(player: Player): number?
	local save = services.Saves.get(player)
	return save and save[SECTION].level
end

-- Test tools only (Server TesterCommands): the level and Renown outright, XP 0. No title cards;
-- level listeners fire when the level went up, as after a level up (they assume a gain).
function Experience.set(player: Player, level: number, renown: number): (boolean, string?)
	local save = services.Saves.get(player)
	if save == nil then
		return false, "not loaded"
	end
	local before = save[SECTION].level
	local progress = Levels.repair({ level = level, xp = 0, renown = renown })
	save[SECTION] = progress
	services.Saves.dirty(player)
	show(player, progress)
	if progress.level > before then
		for _, fn in levelListeners do
			task.spawn(fn, player, progress.level)
		end
	end
	return true
end

function Experience.onLevelChanged(fn: (Player, number) -> ())
	table.insert(levelListeners, fn)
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
