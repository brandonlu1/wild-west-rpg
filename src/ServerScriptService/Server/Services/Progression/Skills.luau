--!strict
--[[
	Skills (server)
	The four skill trees, their points, the loadout slots and respecs
	(page "Skill Trees V1", agreed with the user 2026-12-06). The rules are
	Shared/Progression/SkillRules; the trees are Tables/SkillTrees.

	Architecture: progression (server side).
	Flow: UiBridge (Skills tab) -> Skills -> Saves; Experience, Professions -> Skills

	Points: one a player level from level 2 plus up to three story milestones
	feed the Skills tab's trees (Quick, Tough, Sharp, Blade); Mining and the trades each get points from their
	own level (Server Professions) and spend them only at their station
	(Professions.atStation). The Skills tab (SkillsController) shows the
	tab's trees; each
	station's screen shows its own tree (stationView). A profession's level
	up shows its card ("MINING 8", the points to spend). A rank can be undone
	for UNDO_SECONDS after buying it, timed here, and only until its tree's
	screen opens again; older ones only by a respec, which works anywhere
	and refunds a
	whole tree: the first is free, later ones spend a respec token (bought
	with Robux, not on sale yet). Loadout slots open at levels 1, 1, 5 and
	10; the Robux pass adds one. Skills (augments) are never bought: one
	unlocks when its stat's rank and the player's level reach its mark,
	from a point spent or a level up, and is worn at once in a free slot
	(a toast says so). The Player attribute Augments holds the slotted
	augments as a bit set for code on both sides (read it with
	Progression/Augments).

	For other services (false, "not loaded" until the save is in):
	  Skills.statBonus(player, stat)        summed effects of owned stats and passives
	  Skills.slotted(player, kind)          slotted ids of a kind, open slots only
	  Skills.onChanged(fn(player))          after any change to the build or the open slots
	  Skills.grantMilestone(player, id)     a story milestone (SkillTrees.MILESTONES; others are refused)
	  Skills.grantRespecToken(player)       the respec product's receipt
	  Skills.setPassOwned(player, owned)    the fifth slot, until a Passes service owns passes
	  Skills.stationView(player, id)        a station screen's tree: free points and { skill, rank, problem } rows
	  Skills.treeOpened(player, treeId)     a screen showing this tree opened: earlier buys can no longer be undone
	  Skills.maxOut(player)                 test tools only: every rank of every tree (SkillRules.maxOut);
	                                        the skills that fell short, or nil, "not loaded"

	To build:
	  [x] Body stats into movement, health and aim (Progression/PlayerBody, T21)
	  [x] Steady Aim (Progression/SteadyAim, drawn by the device's AimController; T35)
	  [x] Double Jump and Double Roll (Movement/DoubleJump and Movement/Roll, in the simulation; T36)
	  [ ] Flash Step, Ground Slam and the rest of the tab's design, each as it is built
	  [x] Mining tree effects in Mining (World/Mining, T34; Lucky Strike, Prospector's Eye, Pan Master later)
	  [ ] The trades' effects once crafting exists
	  [ ] The respec product and the fifth-slot pass (Robux items need the user's go)
	  [x] The Skills tab (Client SkillsController, 2026-12-14)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Augments = require(ReplicatedStorage.Shared.Progression.Augments)
local ProfessionsTable = require(ReplicatedStorage.Shared.Tables.Professions)
local SkillRules = require(ReplicatedStorage.Shared.Progression.SkillRules)
local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)

local Skills = {}

Skills.Needs = { "Saves", "UiBridge", "Experience", "Professions" }

local SECTION = "skills"
local TAB_TREES = SkillTrees.TAB_TREES -- professions show at their stations
local MAX_SLOTS = #SkillTrees.SLOT_LEVELS + SkillTrees.PASS_SLOTS

local services
-- When each rank still undoable was bought (os.clock), per skill, oldest first.
local undoable: { [Player]: { [string]: { number } } } = {}
local passOwners: { [Player]: true } = {}
-- The augments unlocked when the build was last published, so a new unlock is worn once.
local unlockedBefore: { [Player]: { [string]: true } } = {}
local changedListeners: { (Player) -> () } = {}

local function buildOf(player: Player): SkillRules.Build?
	local save = services.Saves.get(player)
	return save and save[SECTION]
end

local function levelsOf(player: Player): SkillRules.Levels
	local levels = { skill = services.Experience.level(player) or 1 }
	for _, id in ProfessionsTable.LIST do
		levels[id] = services.Professions.level(player, id) or 1
	end
	return levels
end

-- A profession's points spend only at its station.
local function stationProblem(player: Player, id: string): string?
	local node = SkillTrees.nodes[id]
	local pool = node and SkillTrees.trees[node.tree].pool
	if pool and pool ~= "skill" and not services.Professions.atStation(player, pool) then
		return `only at the {ProfessionsTable.INFO[pool :: ProfessionsTable.Id].station}`
	end
	return nil
end

local function openSlots(player: Player): number
	return SkillRules.slotCount(services.Experience.level(player) or 1, passOwners[player] == true)
end

-- Seconds left to take back the newest rank of `id` bought since its tree's screen opened (0: none).
local function undoLeft(player: Player, id: string): number
	local times = undoable[player] and undoable[player][id]
	local newest = times and times[#times]
	return if newest then math.max(0, SkillTrees.UNDO_SECONDS - (os.clock() - newest)) else 0
end

-- The Skills tab's data (the Satchel spec's sample has the same shape).
local function tabData(player: Player, build: SkillRules.Build)
	local levels = levelsOf(player)
	local _, _, free = SkillRules.points(build, "skill", levels)
	local open = openSlots(player)
	local slots = {}
	for slot = 1, MAX_SLOTS do
		table.insert(slots, { slot = slot, skill = build.slots[tostring(slot)] or "", open = slot <= open })
	end
	local skills = {}
	for _, treeId in TAB_TREES do
		for _, id in SkillTrees.trees[treeId].order do
			-- a stat's problem is why it can't rank up; an augment's, why it is still locked
			local problem = if SkillTrees.nodes[id].kind == "augment"
				then SkillRules.lockProblem(build, id, levels)
				else SkillRules.addProblem(build, id, levels)
			table.insert(skills, {
				skill = id,
				rank = build.ranks[id] or 0,
				problem = problem or "",
				undo = undoLeft(player, id),
			})
		end
	end
	return { level = levels.skill, points = free, respec = SkillRules.respecPrice(build), slots = slots, skills = skills }
end

local function pushTab(player: Player, build: SkillRules.Build)
	services.UiBridge.set(player, "Skills", tabData(player, build))
end

-- Wears what has unlocked since the last publish and tells the player. Returns whether the build changed.
local function wearUnlocks(player: Player, build: SkillRules.Build): boolean
	local levels = levelsOf(player)
	local news = SkillRules.wearNew(build, unlockedBefore[player] or {}, levels, openSlots(player))
	unlockedBefore[player] = SkillRules.unlocked(build, levels)
	local changed = false
	for _, new in news do
		local name = SkillTrees.nodes[new.id].name
		if new.slot then
			changed = true
			services.UiBridge.toast(player, `{name} unlocked and worn`, "good")
		elseif new.byHand then
			services.UiBridge.toast(player, `{name} unlocked: wear it from Skills to use it.`, "good")
		else
			services.UiBridge.toast(player, `{name} unlocked. Your slots are full: wear it from Skills.`, "good")
		end
	end
	return changed
end

-- Everything derived from the build and the open slots: the Augments attribute and listeners.
local function publish(player: Player, build: SkillRules.Build)
	local augments = Augments.setOf(SkillRules.slotted(build, "augment", openSlots(player)))
	if player:GetAttribute(Augments.ATTRIBUTE) ~= augments then
		player:SetAttribute(Augments.ATTRIBUTE, augments)
	end
	for _, fn in changedListeners do
		task.spawn(fn, player)
	end
end

-- Runs a rule that edits the build; on success the save is dirty, the build published and the tab refreshed.
local function edit(player: Player, fn: (SkillRules.Build) -> string?): (boolean, string?)
	local build = buildOf(player)
	if build == nil then
		return false, "not loaded"
	end
	local problem = fn(build)
	if problem then
		return false, problem
	end
	wearUnlocks(player, build)
	services.Saves.dirty(player)
	publish(player, build)
	pushTab(player, build)
	return true
end

local function refresh(player: Player)
	local build = buildOf(player)
	if build then
		if wearUnlocks(player, build) then
			services.Saves.dirty(player)
		end
		publish(player, build)
		pushTab(player, build)
	end
end

-- Ends the undo window for these trees: their screen has just opened, or the tree was respecced.
local function closeUndo(player: Player, treeIds: { string })
	local bought = undoable[player]
	if bought == nil then
		return
	end
	for id in bought do
		if table.find(treeIds, SkillTrees.nodes[id].tree) then
			bought[id] = nil
		end
	end
end

function Skills.addRank(player: Player, id: string): (boolean, string?)
	return edit(player, function(build)
		local problem = stationProblem(player, id) or SkillRules.addRank(build, id, levelsOf(player))
		if problem == nil then
			local bought = undoable[player] or {}
			undoable[player] = bought
			bought[id] = bought[id] or {}
			table.insert(bought[id], os.clock())
		end
		return problem
	end)
end

-- Only a rank bought in the last UNDO_SECONDS, since its tree's screen opened; older ones need a respec.
function Skills.undoRank(player: Player, id: string): (boolean, string?)
	return edit(player, function(build)
		local bought = undoable[player]
		local times = bought and bought[id]
		local oldest = os.clock() - SkillTrees.UNDO_SECONDS
		while times and times[1] and times[1] < oldest do
			table.remove(times, 1)
		end
		if times == nil or #times == 0 then
			return "older ranks need a respec"
		end
		local problem = stationProblem(player, id) or SkillRules.removeRank(build, id, levelsOf(player))
		if problem == nil then
			table.remove(times)
		end
		return problem
	end)
end

function Skills.assign(player: Player, id: string, slot: number): (boolean, string?)
	return edit(player, function(build)
		return SkillRules.assign(build, id, slot, openSlots(player), levelsOf(player))
	end)
end

function Skills.clearSlot(player: Player, slot: number): (boolean, string?)
	return edit(player, function(build)
		return SkillRules.clearSlot(build, slot)
	end)
end

function Skills.respec(player: Player, treeId: string): (boolean, string?)
	return edit(player, function(build)
		local problem = SkillRules.respec(build, treeId)
		if problem == nil then
			closeUndo(player, { treeId })
		end
		return problem
	end)
end

function Skills.grantMilestone(player: Player, milestoneId: string): (boolean, string?)
	if not table.find(SkillTrees.MILESTONES, milestoneId) then
		warn(`[Skills] no milestone '{tostring(milestoneId)}' (SkillTrees.MILESTONES)`)
		return false, "no such milestone"
	end
	return edit(player, function(build)
		build.milestones[milestoneId] = true
		return nil
	end)
end

function Skills.grantRespecToken(player: Player): (boolean, string?)
	return edit(player, function(build)
		build.respecTokens += 1
		return nil
	end)
end

function Skills.setPassOwned(player: Player, owned: boolean)
	passOwners[player] = if owned then true else nil
	refresh(player)
end

-- problem: why one more rank can't be learned (SkillRules.addProblem), nil when it can.
function Skills.stationView(player: Player, tradeId: string)
	assert(ProfessionsTable.INFO[tradeId :: ProfessionsTable.Id], `Skills.stationView: no profession '{tostring(tradeId)}'`)
	local build = buildOf(player)
	if build == nil then
		return nil
	end
	local levels = levelsOf(player)
	local skills = {}
	for _, id in SkillTrees.trees[tradeId :: SkillTrees.TreeId].order do
		table.insert(skills, { skill = id, rank = build.ranks[id] or 0, problem = SkillRules.addProblem(build, id, levels) })
	end
	return { points = select(3, SkillRules.points(build, tradeId :: SkillTrees.Pool, levels)), skills = skills }
end

function Skills.maxOut(player: Player): ({ string }?, string?)
	local fellShort: { string } = {}
	local ok, problem = edit(player, function(build)
		fellShort = SkillRules.maxOut(build, levelsOf(player))
		return nil
	end)
	if not ok then
		return nil, problem
	end
	return fellShort
end

function Skills.treeOpened(player: Player, treeId: string)
	assert(SkillTrees.trees[treeId :: SkillTrees.TreeId], `Skills.treeOpened: no tree '{tostring(treeId)}'`)
	closeUndo(player, { treeId })
end

local function announceLevel(player: Player, profession: string, level: number)
	local build = buildOf(player)
	if build == nil then
		return
	end
	local name = SkillTrees.trees[profession :: SkillTrees.TreeId].name
	local _, _, free = SkillRules.points(build, profession :: SkillTrees.Pool, levelsOf(player))
	services.UiBridge.moment(player, `{string.upper(name)} {level}`, `{free} {string.lower(name)} point{if free == 1 then "" else "s"} to spend`)
end

function Skills.statBonus(player: Player, stat: string): number
	local build = buildOf(player)
	return if build then SkillRules.statBonus(build, stat) else 0
end

function Skills.slotted(player: Player, kind: SkillTrees.Kind): { string }
	local build = buildOf(player)
	return if build then SkillRules.slotted(build, kind, openSlots(player)) else {}
end

function Skills.onChanged(fn: (Player) -> ())
	table.insert(changedListeners, fn)
end

function Skills.init(registry)
	services = registry
	services.Saves.section(SECTION, SkillRules.fresh)
	-- Professions and Experience load first (Needs), so the levels are real here.
	services.Saves.onLoaded(function(player, save)
		local build, fixes = SkillRules.repair(save[SECTION], levelsOf(player))
		save[SECTION] = build
		if #fixes > 0 then
			warn(`[Skills] {player.UserId}'s skills repaired: {table.concat(fixes, "; ")}`)
			services.Saves.dirty(player)
		end
		-- what was unlocked before this session isn't new: only later unlocks are worn by themselves
		unlockedBefore[player] = SkillRules.unlocked(build, levelsOf(player))
		refresh(player)
	end)
	services.Experience.onLevelChanged(refresh) -- new points, maybe a new slot
	services.Professions.onLevelChanged(announceLevel)

	local UiBridge = services.UiBridge
	UiBridge.on("Skills.Open", function(player)
		closeUndo(player, TAB_TREES)
		local build = buildOf(player)
		if build == nil then
			return false, "not loaded"
		end
		pushTab(player, build)
		return true
	end)
	UiBridge.on("Skills.AddRank", function(player, payload)
		return Skills.addRank(player, payload.skill)
	end)
	UiBridge.on("Skills.RemoveRank", function(player, payload)
		return Skills.undoRank(player, payload.skill)
	end)
	UiBridge.on("Skills.Assign", function(player, payload)
		return Skills.assign(player, payload.skill, payload.slot)
	end)
	UiBridge.on("Skills.ClearSlot", function(player, payload)
		return Skills.clearSlot(player, payload.slot)
	end)
	UiBridge.on("Skills.Respec", function(player, payload)
		return Skills.respec(player, payload.tree)
	end)
end

function Skills.start()
	Players.PlayerRemoving:Connect(function(player)
		undoable[player] = nil
		passOwners[player] = nil
		unlockedBefore[player] = nil
	end)
end

return Skills
