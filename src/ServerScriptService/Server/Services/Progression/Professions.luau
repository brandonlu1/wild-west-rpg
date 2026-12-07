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
	profession. A save from before the split carries its Crafting progress
	to Gunsmithing (Professions.RENAMED).

	Working: the Player attribute Working names the profession a player is
	working right now (the HUD's level badge swaps to it). markWorking sets
	it (Mining on every swing, a station when its screen opens); it clears
	WORK_LINGER seconds later unless the player is still at that station.
	The HUD swaps back by itself when a gun is drawn or the player is hit.

	  Professions.award(player, id, amount)   -> levels gained, or nil, "not loaded"
	  Professions.level(player, id)           -> the level, or nil until the save is in
	  Professions.atStation(player, id)       -> standing within reach of one of its stations
	  Professions.markWorking(player, id)
	  Professions.onLevelChanged(fn(player, id, level))

	To build:
	  [ ] The stations themselves (claim boards, benches, tables, counters) and their screens (T20)
	  [ ] XP for the trades once crafting exists
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local ProfessionLevels = require(ReplicatedStorage.Shared.Progression.ProfessionLevels)
local ProfessionsTable = require(ReplicatedStorage.Shared.Tables.Professions)

local Professions = {}

Professions.Needs = { "Saves" }

local SECTION = "professions"
local CHECK_EVERY = 1 -- seconds between checks that clear Working

local services
local levelListeners: { (Player, string, number) -> () } = {}
local working: { [Player]: { id: string, untilAt: number } } = {}
local warnedTags: { [Instance]: true } = {}

local function fresh()
	return (ProfessionLevels.repairAll(nil))
end

local function known(id: string)
	assert(ProfessionsTable.INFO[id :: any], `Professions: no profession '{tostring(id)}'`)
end

function Professions.award(player: Player, id: string, amount: number): (number?, string?)
	known(id)
	local save = services.Saves.get(player)
	if save == nil then
		return nil, "not loaded"
	end
	local progress, gained = ProfessionLevels.add(save[SECTION][id], amount)
	save[SECTION][id] = progress
	services.Saves.dirty(player)
	if gained > 0 then
		for _, fn in levelListeners do
			task.spawn(fn, player, id, progress.level)
		end
	end
	return gained
end

function Professions.level(player: Player, id: string): number?
	known(id)
	local save = services.Saves.get(player)
	return save and save[SECTION][id].level
end

function Professions.atStation(player: Player, id: string): boolean
	known(id)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") then
		return false
	end
	local points = {}
	local tag = ProfessionsTable.INFO[id :: any].tag
	for _, station in CollectionService:GetTagged(tag) do
		if not station:IsDescendantOf(Workspace) then
			continue -- a template in storage isn't a place to stand
		end
		if station:IsA("BasePart") then
			table.insert(points, station.Position)
		elseif station:IsA("Model") then
			table.insert(points, station:GetPivot().Position)
		elseif not warnedTags[station] then
			warnedTags[station] = true
			warn(`[Professions] {station:GetFullName()} is tagged {tag} but isn't a part or model; it's not a station`)
		end
	end
	return ProfessionLevels.withinReach(root.Position, points, ProfessionsTable.STATION_REACH)
end

function Professions.markWorking(player: Player, id: string)
	known(id)
	working[player] = { id = id, untilAt = os.clock() + ProfessionsTable.WORK_LINGER }
	if player:GetAttribute("Working") ~= id then
		player:SetAttribute("Working", id)
	end
end

function Professions.onLevelChanged(fn: (Player, string, number) -> ())
	table.insert(levelListeners, fn)
end

local function clearIdle()
	local now = os.clock()
	for player, entry in working do
		if now > entry.untilAt and not Professions.atStation(player, entry.id) then
			working[player] = nil
			player:SetAttribute("Working", nil)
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
