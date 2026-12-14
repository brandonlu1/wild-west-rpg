--!strict
--[[
	Professions (server)
	Mining and the trades (Gunsmithing, Leatherworking, Apothecary), each with
	a level earned only by doing it (Tables/Professions, rules in
	Shared/Progression/ProfessionLevels). Each level from 2 is a point in
	that profession's skill tree (Server Skills), spent only at its station.

	Architecture: progression (server side).
	Flow: Mining (and later the trades) -> Professions -> Saves; Professions -> Skills

	The save section "professions" holds { [id] = { level, xp } } for every
	profession (repairAll drops the old single Crafting entry).

	Working: the profession a player is working right now. markWorking
	(Mining on every swing, Stations when a screen opens) sends the HUD bit
	"Working" (badge: name, level, XP), which the level badge swaps to; XP
	gained while working updates it. It clears WORK_LINGER seconds later
	unless the player is still at that station. The HUD swaps back by itself
	when a gun is drawn or the player is hit, until the next swing.

	  Professions.award(player, id, amount)   -> levels gained, or nil, "not loaded"
	  Professions.level(player, id)           -> the level, or nil until the save is in
	  Professions.badge(player, id)           -> { trade, name, level, xp, xpMax }, or nil until the save is in
	  Professions.atStation(player, id)       -> standing within reach of one of its stations
	  Professions.stationPosition(station)    -> where a station (part or model) stands
	  Professions.markWorking(player, id)
	  Professions.onLevelChanged(fn(player, id, level))
	  Professions.setLevel(player, id, level) -> true, or false, "not loaded"; test tools only

	To build:
	  [ ] XP for the trades once crafting exists
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local ProfessionLevels = require(ReplicatedStorage.Shared.Progression.ProfessionLevels)
local ProfessionsTable = require(ReplicatedStorage.Shared.Tables.Professions)
local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)

local Professions = {}

Professions.Needs = { "Saves", "UiBridge", "LiveConfig" }

local SECTION = "professions"
local BADGE = "Working" -- the HUD bit the level badge swaps to (Shared/Screens/Hud)
local CHECK_EVERY = 1 -- seconds between checks that clear Working

local services
local levelListeners: { (Player, string, number) -> () } = {}
local working: { [Player]: { id: string, untilAt: number } } = {}
local warnedTags: { [Instance]: true } = setmetatable({}, { __mode = "k" }) :: any -- destroyed ones may go

local function fresh()
	return (ProfessionLevels.repairAll(nil))
end

local function known(id: string)
	assert(ProfessionsTable.INFO[id :: any], `Professions: no profession '{tostring(id)}'`)
end

function Professions.badge(player: Player, id: string): { [string]: any }?
	known(id)
	local save = services.Saves.get(player)
	if save == nil then
		return nil
	end
	local badge: { [string]: any } = ProfessionLevels.hud(save[SECTION][id])
	badge.trade = id
	badge.name = SkillTrees.trees[id :: SkillTrees.TreeId].name
	return badge
end

local function showBadge(player: Player, id: string)
	local badge = Professions.badge(player, id)
	if badge then
		services.UiBridge.set(player, BADGE, badge)
	end
end

function Professions.award(player: Player, id: string, amount: number): (number?, string?)
	known(id)
	local save = services.Saves.get(player)
	if save == nil then
		return nil, "not loaded"
	end
	amount = services.LiveConfig.scale("XpScale", amount) -- the live double-XP scale (Tables.LiveSettings)
	if amount <= 0 then
		return 0
	end
	local progress, gained = ProfessionLevels.add(save[SECTION][id], amount)
	save[SECTION][id] = progress
	services.Saves.dirty(player)
	local entry = working[player]
	if entry and entry.id == id then
		showBadge(player, id)
	end
	if gained > 0 then
		for _, fn in levelListeners do
			task.spawn(fn, player, id, progress.level)
		end
	end
	return gained
end

-- Test tools only (Server TesterCommands): a level outright, XP 0. No level-up card and no
-- onLevelChanged: a tester sets every level at once, then changes the build (Skills.onChanged).
function Professions.setLevel(player: Player, id: string, level: number): (boolean, string?)
	known(id)
	local save = services.Saves.get(player)
	if save == nil then
		return false, "not loaded"
	end
	save[SECTION][id] = ProfessionLevels.repair({ level = level, xp = 0 })
	services.Saves.dirty(player)
	local entry = working[player]
	if entry and entry.id == id then
		showBadge(player, id)
	end
	return true
end

function Professions.level(player: Player, id: string): number?
	known(id)
	local save = services.Saves.get(player)
	return save and save[SECTION][id].level
end

function Professions.stationPosition(station: PVInstance): Vector3
	return if station:IsA("BasePart") then station.Position else station:GetPivot().Position
end

function Professions.atStation(player: Player, id: string): boolean
	known(id)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") then
		return false
	end
	local tag = ProfessionsTable.INFO[id :: any].tag
	for _, station in CollectionService:GetTagged(tag) do
		if not station:IsDescendantOf(Workspace) then
			continue -- a template in storage isn't a place to stand
		end
		if station:IsA("PVInstance") then
			if (Professions.stationPosition(station) - root.Position).Magnitude <= ProfessionsTable.STATION_REACH then
				return true
			end
		elseif not warnedTags[station] then
			warnedTags[station] = true
			warn(`[Professions] {station:GetFullName()} is tagged {tag} but isn't a part or model; it's not a station`)
		end
	end
	return false
end

function Professions.markWorking(player: Player, id: string)
	known(id)
	local entry = working[player]
	if entry then
		entry.id, entry.untilAt = id, os.clock() + ProfessionsTable.WORK_LINGER
	else
		working[player] = { id = id, untilAt = os.clock() + ProfessionsTable.WORK_LINGER }
	end
	-- Every time, not only on a change: the HUD drops the badge on a hit or a drawn gun.
	showBadge(player, id)
end

function Professions.onLevelChanged(fn: (Player, string, number) -> ())
	table.insert(levelListeners, fn)
end

local function clearIdle()
	local now = os.clock()
	for player, entry in working do
		if now > entry.untilAt and not Professions.atStation(player, entry.id) then
			working[player] = nil
			services.UiBridge.close(player, BADGE)
		end
	end
end

function Professions.init(registry)
	services = registry
	services.Saves.section(SECTION, fresh)
	services.Saves.onLoaded(function(player, save)
		local all, fixes = ProfessionLevels.repairAll(save[SECTION])
		save[SECTION] = all
		if #fixes > 0 then
			warn(`[Professions] {player.UserId}'s professions repaired: {table.concat(fixes, "; ")}`)
			services.Saves.dirty(player)
		end
	end)
end

function Professions.start()
	Players.PlayerRemoving:Connect(function(player)
		working[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(CHECK_EVERY)
			clearIdle()
		end
	end)
end

return Professions
