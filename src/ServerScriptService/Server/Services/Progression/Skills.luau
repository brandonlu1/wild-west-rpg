--!strict
--[[
	Skills (server)
	The four skill trees, their points, the loadout slots and respecs
	(page "Skill Trees V1", agreed with the user 2026-12-06). The rules are
	Shared/Progression/SkillRules; the trees are Tables/SkillTrees.

	Architecture: progression (server side).
	Flow: UiBridge (Skills tab) -> Skills -> Saves; Experience, Professions -> Skills

	Points: one a player level from level 2 plus up to three story milestones
	feed Combat and Body; Mining and Crafting points come from their
	profession levels (Server Professions). Ranks bought since the Skills tab
	last opened can be undone; older ones only by a respec, which refunds a
	whole tree: the first is free, later ones spend a respec token (bought
	with Robux, not on sale yet). Loadout slots open at levels 1, 1, 5 and
	10; the Robux pass adds one. The Player attribute Augments lists the
	slotted augments (comma separated) for movement code on both sides.

	For other services (false, "not loaded" until the save is in):
	  Skills.statBonus(player, stat)        summed effects of owned stats and passives
	  Skills.slotted(player, kind)          slotted ids of a kind, open slots only
	  Skills.onChanged(fn(player))          after any change to the build or the open slots
	  Skills.grantMilestone(player, id)     story milestones (three count)
	  Skills.grantRespecToken(player)       the respec product's receipt
	  Skills.setPassOwned(player, owned)    the fifth slot, until a Passes service owns passes

	To build:
	  [ ] Body stats into movement, health and aim (statBonus)
	  [ ] Augments (Double Jump, Double Roll, Steady Aim; Flash Step and Ground Slam after art)
	  [ ] Mining tree effects in Mining; Crafting once crafting exists
	  [ ] Combat skill effects and the skill bar's activation (the design names them; numbers to design)
	  [ ] The respec product and the fifth-slot pass (Robux items need the user's go)
	  [ ] The Skills tab and the skill bar (UI on hold)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SkillRules = require(ReplicatedStorage.Shared.Progression.SkillRules)
local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)

local Skills = {}

Skills.Needs = { "Saves", "UiBridge", "Experience", "Professions" }

local SECTION = "skills"
local SHAPES = { stat = "circle", passive = "circle", active = "square", augment = "square", ultimate = "diamond" }
local RESPEC_PRICES = { free = "Free", token = "1 respec token", robux = "Robux" }

local services
local undoable: { [Player]: { [string]: number } } = {} -- ranks bought since the tab last opened
local passOwners: { [Player]: true } = {}
local changedListeners: { (Player) -> () } = {}

local function buildOf(player: Player): SkillRules.Build?
	local save = services.Saves.get(player)
	return save and save[SECTION]
end

local function levelsOf(player: Player): SkillRules.Levels
	return {
		skill = services.Experience.level(player) or 1,
		mining = services.Professions.level(player, "mining") or 1,
		crafting = services.Professions.level(player, "crafting") or 1,
	}
end

local function openSlots(player: Player): number
	return SkillRules.slotCount(levelsOf(player).skill, passOwners[player] == true)
end

local function tabData(player: Player, build: SkillRules.Build)
	local levels = levelsOf(player)
	local function free(pool)
		return select(3, SkillRules.points(build, pool, levels))
	end
	local bar = {}
	for slot = 1, openSlots(player) do
		local id = build.slots[tostring(slot)]
		table.insert(bar, { slot = slot, skill = if id then SkillTrees.nodes[id].name else "-" })
	end
	local rows = {}
	for _, treeId in SkillTrees.TREE_ORDER do
		local tree = SkillTrees.trees[treeId]
		for _, id in tree.order do
			local node = SkillTrees.nodes[id]
			table.insert(rows, {
				skill = id,
				branch = node.branch or tree.name,
				name = node.name,
				shape = SHAPES[node.kind],
				rank = build.ranks[id] or 0,
				maxRank = node.maxRank,
				tier = node.tier or 1,
			})
		end
	end
	return {
		points = free("skill"),
		spent = select(2, SkillRules.points(build, "skill", levels)),
		miningPoints = free("mining"),
		craftingPoints = free("crafting"),
		respecPrice = RESPEC_PRICES[SkillRules.respecPrice(build)],
		bar = bar,
		skills = rows,
	}
end

local function pushTab(player: Player, build: SkillRules.Build)
	services.UiBridge.set(player, "Skills", tabData(player, build))
end

-- Everything derived from the build and the open slots: the Augments attribute and listeners.
local function publish(player: Player, build: SkillRules.Build)
	local augments = table.concat(SkillRules.slotted(build, "augment", openSlots(player)), ",")
	if player:GetAttribute("Augments") ~= augments then
		player:SetAttribute("Augments", augments)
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
	services.Saves.dirty(player)
	publish(player, build)
	pushTab(player, build)
	return true
end

local function refresh(player: Player)
	local build = buildOf(player)
	if build then
		publish(player, build)
		pushTab(player, build)
	end
end

function Skills.addRank(player: Player, id: string): (boolean, string?)
	return edit(player, function(build)
		local problem = SkillRules.addRank(build, id, levelsOf(player))
		if problem == nil then
			local bought = undoable[player] or {}
			undoable[player] = bought
			bought[id] = (bought[id] or 0) + 1
		end
		return problem
	end)
end

-- Only ranks bought since the Skills tab last opened; older ones need a respec.
function Skills.undoRank(player: Player, id: string): (boolean, string?)
	return edit(player, function(build)
		local bought = undoable[player]
		if bought == nil or (bought[id] or 0) < 1 then
			return "older ranks need a respec"
		end
		local problem = SkillRules.removeRank(build, id, levelsOf(player))
		if problem == nil then
			bought[id] -= 1
		end
		return problem
	end)
end

function Skills.assign(player: Player, id: string, slot: number): (boolean, string?)
	return edit(player, function(build)
		return SkillRules.assign(build, id, slot, openSlots(player))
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
			undoable[player] = nil
		end
		return problem
	end)
end

function Skills.grantMilestone(player: Player, milestoneId: string): (boolean, string?)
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
		refresh(player)
	end)
	services.Experience.onLevelChanged(refresh) -- new points, maybe a new slot
	services.Professions.onLevelChanged(refresh)

	local UiBridge = services.UiBridge
	UiBridge.on("Skills.Open", function(player)
		undoable[player] = nil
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
	end)
end

return Skills
