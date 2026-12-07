--!strict
--[[
	Skills (server)
	The four skill trees, their points, the loadout slots and respecs
	(page "Skill Trees V1", agreed with the user 2026-12-06). The rules are
	Shared/Progression/SkillRules; the trees are Tables/SkillTrees.

	Architecture: progression (server side).
	Flow: UiBridge (Skills tab) -> Skills -> Saves; Mining -> Skills (Mining XP)

	Points: one a player level from level 2 plus up to three story milestones
	feed Combat and Body; Mining and Crafting points come from their own
	levels. Ranks bought since the Skills tab last opened can be taken back;
	older ones only by a respec, which refunds a whole tree: the first is
	free, later ones spend a respec token (bought with Robux, not on sale
	yet). Loadout slots open at levels 1, 1, 5 and 10; the Robux pass adds
	one. The Player attribute Augments lists the slotted augments (comma
	separated) for movement code on both sides.

	For other services (nil/false with "not loaded" until the save is in):
	  Skills.addRank(player, id) / removeRank(player, id)   -> ok, reason?
	  Skills.assign(player, id, slot) / clearSlot(player, slot)
	  Skills.respec(player, treeId)                        -> ok, reason?
	  Skills.grantMilestone(player, milestoneId)           story milestones (3 count)
	  Skills.grantRespecToken(player)                      the respec product's receipt
	  Skills.setPassOwned(player, owned)                   the fifth-slot pass
	  Skills.addProfessionXp(player, "mining" | "crafting", amount)
	  Skills.rank(player, id), Skills.statBonus(player, stat), Skills.slotted(player, kind)
	  Skills.onChanged(fn(player))                         after any change
	  Skills.onUse(id, fn(player, rank)) / Skills.use(player, slot)   an active or ultimate fires

	To build:
	  [ ] Body stats into movement, health and aim (statBonus)
	  [ ] Augments (Double Jump, Double Roll, Steady Aim; Flash Step and Ground Slam after art)
	  [ ] Mining tree effects in Mining; Crafting once crafting exists
	  [ ] Combat skill effects (the design names them; numbers to design)
	  [ ] The respec product and the fifth-slot pass (Robux items need the user's go)
	  [ ] The Skills tab and the skill bar (UI on hold)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SkillRules = require(ReplicatedStorage.Shared.Progression.SkillRules)
local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)

local Skills = {}

Skills.Needs = { "Saves", "UiBridge", "Experience" }

local SECTION = "skills"
local SHAPES = { stat = "circle", passive = "circle", active = "square", augment = "square", ultimate = "diamond" }
local WORDS = {
	unknown = "That skill doesn't exist.",
	max = "That skill is at its top rank.",
	points = "Not enough points.",
	level = "Your level is too low for that.",
	branch = "Spend more points in this branch first.",
	needs = "Learn the skill it grows from first.",
	rank = "Nothing to take back.",
	depends = "Another skill needs this one.",
	locked = "Only ranks bought since you opened this tab can be taken back; respec to change older ones.",
	slot = "That slot isn't open.",
	kind = "Only actives, augments and ultimates go in slots.",
	owned = "Learn it first.",
	ultimate = "One ultimate at a time.",
	tree = "Pick a tree: combat, body, mining or crafting.",
	robux = "Your free respec is used; more respecs cost Robux.",
	empty = "That slot is empty.",
	nothing = "That tree has nothing to refund.",
	handler = "That skill does nothing yet.",
	["not loaded"] = "Still loading.",
}

local services
local undoable: { [Player]: { [string]: number } } = {} -- ranks bought since the tab last opened
local passOwners: { [Player]: true } = {}
local changedListeners: { (Player) -> () } = {}
local useHandlers: { [string]: (Player, number) -> () } = {}

local function buildOf(player: Player): SkillRules.Build?
	local save = services.Saves.get(player)
	return save and save[SECTION]
end

local function levelOf(player: Player): number
	return services.Experience.level(player) or 1
end

local function openSlots(player: Player): number
	return SkillRules.slotCount(levelOf(player), passOwners[player] == true)
end

local function tabData(player: Player, build: SkillRules.Build)
	local level = levelOf(player)
	local _, spent, free = SkillRules.points(build, "skill", level)
	local _, _, miningFree = SkillRules.points(build, "mining", level)
	local _, _, craftingFree = SkillRules.points(build, "crafting", level)
	local cost = SkillRules.respecCost(build)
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
		points = free,
		spent = spent,
		miningPoints = miningFree,
		craftingPoints = craftingFree,
		respecPrice = if cost == "free" then "Free" elseif cost == "token" then "1 respec token" else "Robux",
		bar = bar,
		skills = rows,
	}
end

local function changed(player: Player, build: SkillRules.Build)
	services.Saves.dirty(player)
	local augments = table.concat(SkillRules.slotted(build, "augment", openSlots(player)), ",")
	if player:GetAttribute("Augments") ~= augments then
		player:SetAttribute("Augments", augments)
	end
	services.UiBridge.set(player, "Skills", tabData(player, build))
	for _, fn in changedListeners do
		task.spawn(fn, player)
	end
end

-- Runs `fn(build)` on a loaded save; a reason string from fn means nothing changed.
local function edit(player: Player, fn: (SkillRules.Build) -> string?): (boolean, string?)
	local build = buildOf(player)
	if build == nil then
		return false, "not loaded"
	end
	local problem = fn(build)
	if problem then
		return false, problem
	end
	changed(player, build)
	return true
end

-- Empties the slot holding `id`, if any (its last rank was refunded or it moves).
local function unslot(build: SkillRules.Build, id: string)
	for slot, slotted in build.slots do
		if slotted == id then
			build.slots[slot] = nil
		end
	end
end

function Skills.addRank(player: Player, id: string): (boolean, string?)
	return edit(player, function(build)
		local problem = SkillRules.addProblem(build, id, levelOf(player))
		if problem then
			return problem
		end
		build.ranks[id] = (build.ranks[id] or 0) + 1
		local bought = undoable[player] or {}
		undoable[player] = bought
		bought[id] = (bought[id] or 0) + 1
		return nil
	end)
end

function Skills.removeRank(player: Player, id: string): (boolean, string?)
	return edit(player, function(build)
		local bought = undoable[player]
		if bought == nil or (bought[id] or 0) < 1 then
			return "locked"
		end
		local problem = SkillRules.removeProblem(build, id, levelOf(player))
		if problem then
			return problem
		end
		local rank = build.ranks[id] - 1
		build.ranks[id] = if rank > 0 then rank else nil
		bought[id] -= 1
		if rank == 0 then
			unslot(build, id)
		end
		return nil
	end)
end

function Skills.assign(player: Player, id: string, slot: number): (boolean, string?)
	return edit(player, function(build)
		local problem = SkillRules.slotProblem(build, id, slot, levelOf(player), passOwners[player] == true)
		if problem then
			return problem
		end
		unslot(build, id)
		build.slots[tostring(slot)] = id
		return nil
	end)
end

function Skills.clearSlot(player: Player, slot: number): (boolean, string?)
	return edit(player, function(build)
		if build.slots[tostring(slot)] == nil then
			return "empty"
		end
		build.slots[tostring(slot)] = nil
		return nil
	end)
end

function Skills.respec(player: Player, treeId: string): (boolean, string?)
	if SkillTrees.trees[treeId :: any] == nil then
		return false, "tree"
	end
	return edit(player, function(build)
		if SkillRules.treeRanks(build, treeId :: any) == 0 then
			return "nothing"
		end
		local cost = SkillRules.respecCost(build)
		if cost == "robux" then
			return "robux"
		elseif cost == "free" then
			build.freeRespecUsed = true
		else
			build.respecTokens -= 1
		end
		SkillRules.respec(build, treeId :: any)
		undoable[player] = nil
		return nil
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
	local build = buildOf(player)
	if build then
		changed(player, build)
	end
end

function Skills.addProfessionXp(player: Player, prof: string, amount: number): (boolean, string?)
	assert(prof == "mining" or prof == "crafting", `Skills.addProfessionXp: no profession '{tostring(prof)}'`)
	return edit(player, function(build)
		SkillRules.addProfessionXp(build, prof, amount)
		return nil
	end)
end

function Skills.rank(player: Player, id: string): number
	local build = buildOf(player)
	return build and build.ranks[id] or 0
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

-- The system behind an active skill or ultimate registers what it does.
function Skills.onUse(id: string, fn: (Player, number) -> ())
	local node = SkillTrees.nodes[id]
	assert(node and (node.kind == "active" or node.kind == "ultimate"), `Skills.onUse: {id} isn't an active or ultimate`)
	assert(useHandlers[id] == nil, `Skills.onUse: {id} already has a handler`)
	useHandlers[id] = fn
end

-- Fires the active or ultimate in a slot (the skill bar's buttons, once built).
function Skills.use(player: Player, slot: number): (boolean, string?)
	local build = buildOf(player)
	if build == nil then
		return false, "not loaded"
	end
	local id = build.slots[tostring(slot)]
	if id == nil or slot > openSlots(player) then
		return false, "empty"
	end
	local kind = SkillTrees.nodes[id].kind
	if kind ~= "active" and kind ~= "ultimate" then
		return false, "kind"
	end
	local handler = useHandlers[id]
	if handler == nil then
		return false, "handler"
	end
	handler(player, build.ranks[id] or 0)
	return true
end

-- After a load: a tree whose gates no longer hold is refunded for free; then
-- a pool spent past its points (a retune) refunds every tree in it, since
-- which one caused it can't be told.
local function settle(player: Player, build: SkillRules.Build)
	local level = levelOf(player)
	for _, treeId in SkillTrees.TREE_ORDER do
		local broken = SkillRules.brokenTree(build, treeId, level)
		if broken then
			warn(`[Skills] {player.UserId}'s {treeId} tree no longer fits its gates ({broken}); refunded free`)
			SkillRules.respec(build, treeId)
		end
	end
	for _, pool in { "skill", "mining", "crafting" } :: { SkillTrees.Pool } do
		local _, _, free = SkillRules.points(build, pool, level)
		if free < 0 then
			warn(`[Skills] {player.UserId}'s {pool} points are overspent by {-free}; its trees refunded free`)
			for _, treeId in SkillTrees.TREE_ORDER do
				if SkillRules.poolOf(treeId) == pool then
					SkillRules.respec(build, treeId)
				end
			end
		end
	end
end

local function word(reason: string?): string
	return WORDS[reason or ""] or "That didn't work."
end

local function answer(ok: boolean, reason: string?): (boolean, string?)
	if ok then
		return true
	end
	return false, word(reason)
end

function Skills.init(registry)
	services = registry
	services.Saves.section(SECTION, SkillRules.fresh)
	services.Experience.onLevelChanged(function(player)
		local build = buildOf(player)
		if build then
			services.UiBridge.set(player, "Skills", tabData(player, build)) -- new points and slots
		end
	end)
	services.Saves.onLoaded(function(player, save)
		local build = SkillRules.repair(save[SECTION])
		save[SECTION] = build
		settle(player, build)
		changed(player, build)
	end)

	local UiBridge = services.UiBridge
	UiBridge.on("Skills.Open", function(player)
		undoable[player] = nil
		local build = buildOf(player)
		if build == nil then
			return false, word("not loaded")
		end
		UiBridge.set(player, "Skills", tabData(player, build))
		return true
	end)
	UiBridge.on("Skills.AddRank", function(player, payload)
		return answer(Skills.addRank(player, payload.skill))
	end)
	UiBridge.on("Skills.RemoveRank", function(player, payload)
		return answer(Skills.removeRank(player, payload.skill))
	end)
	UiBridge.on("Skills.Assign", function(player, payload)
		return answer(Skills.assign(player, payload.skill, payload.slot))
	end)
	UiBridge.on("Skills.ClearSlot", function(player, payload)
		return answer(Skills.clearSlot(player, payload.slot))
	end)
	UiBridge.on("Skills.Respec", function(player, payload)
		return answer(Skills.respec(player, payload.tree))
	end)
end

function Skills.start()
	Players.PlayerRemoving:Connect(function(player)
		undoable[player] = nil
		passOwners[player] = nil
	end)
end

return Skills
