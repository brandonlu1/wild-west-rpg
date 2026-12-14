--!strict
--[[
	SkillRules: the skill tree rules (Tables/SkillTrees) as plain functions
	over a player's saved Build, shared by Server Skills and the tests. Every
	change checks before it writes and returns nil when done, else a short
	reason the client shows.

	`levels` is the level behind each points pool: { skill = the player's
	level, mining = .., gunsmithing = .., ... } (Server Professions).

	  SkillRules.fresh()                              a new player's Build
	  SkillRules.points(build, pool, levels)          total, spent, free
	  SkillRules.addProblem(build, id, levels)        why one more rank can't be bought (nil: it can)
	  SkillRules.addRank(build, id, levels)           buy one rank
	  SkillRules.removeRank(build, id, levels)        take one back (empties its slot at 0, and the
	                                                  slots of skills it locks again)
	  SkillRules.lockProblem(build, id, levels)       why an augment is still locked (nil: unlocked)
	  SkillRules.unlocked(build, levels)              the set of unlocked augments
	  SkillRules.wearNew(build, before, levels, open) wear the augments unlocked since `before` in free
	                                                  slots; each new one and its slot (nil: none free,
	                                                  or byHand: one left for the player, like Roll)
	  SkillRules.assign(build, id, slot, open, levels) put an unlocked augment in a slot
	  SkillRules.clearSlot(build, slot)
	  SkillRules.respecPrice(build)                   "free", "token" or "robux"
	  SkillRules.respec(build, treeId)                refund a tree, paying with the free respec or a token
	  SkillRules.slotCount(level, hasPass)            loadout slots open
	  SkillRules.slotted(build, kind, open)           slotted ids of a kind in the first `open` slots
	  SkillRules.statBonus(build, stat)               summed effects of owned stats and passives
	  SkillRules.repair(raw, levels)                  a valid Build and the list of what was fixed
	  SkillRules.maxOut(build, levels)                testing: every rank of every tree (tester points
	                                                  cover what a pool can't earn); returns what fell short

	Tester points: extra points per pool that a tester gave themselves (the
	/max chat command, Server TesterCommands), saved with the build and
	counted like earned ones, so a maxed build survives repair. Players never
	get any.
]]

local SkillTrees = require(script.Parent.Parent.Tables.SkillTrees)
local Whole = require(script.Parent.Parent.Util.Whole)

type Node = SkillTrees.Node
type TreeId = SkillTrees.TreeId
type Pool = SkillTrees.Pool

export type Levels = { [string]: number } -- by pool
export type Build = {
	ranks: { [string]: number },
	milestones: { [string]: boolean },
	slots: { [string]: string }, -- "1".."5": a data store can't hold an array with gaps
	freeRespecUsed: boolean,
	respecTokens: number,
	testerPoints: { [string]: number }, -- by pool; testing only (see the header)
}

local nodes = SkillTrees.nodes
local POOLS: { Pool } = {} -- every pool once, in tree order
for _, treeId in SkillTrees.TREE_ORDER do
	local pool = SkillTrees.trees[treeId].pool
	if not table.find(POOLS, pool) then
		table.insert(POOLS, pool)
	end
end
local MAX_SLOTS = #SkillTrees.SLOT_LEVELS + SkillTrees.PASS_SLOTS
local POOL_COST: { [string]: number } = {} -- every rank of a pool's trees
for _, node in nodes do
	local pool = SkillTrees.trees[node.tree].pool
	POOL_COST[pool] = (POOL_COST[pool] or 0) + node.maxRank * node.cost
end

local SkillRules = {}

function SkillRules.fresh(): Build
	return { ranks = {}, milestones = {}, slots = {}, freeRespecUsed = false, respecTokens = 0, testerPoints = {} }
end

local function poolOf(node: Node): Pool
	return SkillTrees.trees[node.tree].pool
end

local function rankOf(build: Build, id: string): number
	return build.ranks[id] or 0
end

-- Points spent on the nodes `keep` picks.
local function spentWhere(build: Build, keep: (Node) -> boolean): number
	local sum = 0
	for id, rank in build.ranks do
		local node = nodes[id]
		if node and keep(node) then
			sum += rank * node.cost
		end
	end
	return sum
end

function SkillRules.points(build: Build, pool: Pool, levels: Levels): (number, number, number)
	local total = (levels[pool] or 1) - 1 + (build.testerPoints[pool] or 0)
	if pool == "skill" then
		local milestones = 0
		for _ in build.milestones do
			milestones += 1
		end
		total += math.min(milestones, SkillTrees.MILESTONE_POINTS)
	end
	local spent = spentWhere(build, function(node)
		return poolOf(node) == pool
	end)
	return total, spent, total - spent
end

-- What gateProblem answers: a skill held back by these is locked, not just unaffordable.
-- Augments (skills) are never bought: these gates alone unlock them.
SkillRules.GATE_PROBLEMS = { ["level too low"] = true, ["needs a skill"] = true }

-- Why `node` couldn't be held with the build as it is (nil: it can).
local function gateProblem(build: Build, node: Node, levels: Levels): string?
	if (levels[poolOf(node)] or 1) < node.level then
		return "level too low"
	end
	for id, rank in node.needs or {} do
		if rankOf(build, id) < rank then
			return "needs a skill"
		end
	end
	return nil
end

-- The first node in the tree whose gates no longer hold, if any.
local function brokenNode(build: Build, treeId: TreeId, levels: Levels): string?
	for _, id in SkillTrees.trees[treeId].order do
		if rankOf(build, id) > 0 and gateProblem(build, nodes[id], levels) then
			return id
		end
	end
	return nil
end

local function emptySlotsOf(build: Build, keep: (string) -> boolean)
	for slot, id in build.slots do
		if keep(id) then
			build.slots[slot] = nil
		end
	end
end

-- Why one more rank of `id` can't be bought now (nil: it can); changes nothing.
-- Gates come before points, so a screen shows a skill as locked, not merely unaffordable.
function SkillRules.addProblem(build: Build, id: string, levels: Levels): string?
	local node = nodes[id]
	if node == nil then
		return "no such skill"
	end
	if node.kind == "augment" then
		return "unlocks by itself"
	end
	if rankOf(build, id) >= node.maxRank then
		return "top rank"
	end
	local problem = gateProblem(build, node, levels)
	if problem then
		return problem
	end
	local _, _, free = SkillRules.points(build, poolOf(node), levels)
	if free < node.cost then
		return "not enough points"
	end
	return nil
end

function SkillRules.addRank(build: Build, id: string, levels: Levels): string?
	local problem = SkillRules.addProblem(build, id, levels)
	if problem then
		return problem
	end
	build.ranks[id] = rankOf(build, id) + 1
	return nil
end

function SkillRules.lockProblem(build: Build, id: string, levels: Levels): string?
	local node = nodes[id]
	assert(node and node.kind == "augment", `SkillRules.lockProblem: {tostring(id)} is not an augment`)
	return gateProblem(build, node, levels)
end

function SkillRules.unlocked(build: Build, levels: Levels): { [string]: true }
	local set = {}
	for id, node in nodes do
		if node.kind == "augment" and gateProblem(build, node, levels) == nil then
			set[id] = true
		end
	end
	return set
end

function SkillRules.removeRank(build: Build, id: string, levels: Levels): string?
	local node = nodes[id]
	if node == nil then
		return "no such skill"
	end
	local rank = rankOf(build, id)
	if rank <= 0 then
		return "no rank"
	end
	build.ranks[id] = if rank > 1 then rank - 1 else nil
	if brokenNode(build, node.tree, levels) then
		build.ranks[id] = rank
		return "needed by another"
	end
	-- its own slot at rank 0, and any skill on its track that locks again
	local open = SkillRules.unlocked(build, levels)
	emptySlotsOf(build, function(slotted)
		return (slotted == id and rank == 1) or (nodes[slotted].kind == "augment" and not open[slotted])
	end)
	return nil
end

function SkillRules.slotCount(level: number, hasPass: boolean): number
	local count = 0
	for _, opensAt in SkillTrees.SLOT_LEVELS do
		if level >= opensAt then
			count += 1
		end
	end
	return count + (if hasPass then SkillTrees.PASS_SLOTS else 0)
end

local function slotProblem(build: Build, id: string, slot: number, open: number, levels: Levels): string?
	local node = nodes[id]
	if node == nil then
		return "no such skill"
	end
	if slot % 1 ~= 0 or slot < 1 or slot > open then
		return "slot closed"
	end
	if node.kind ~= "augment" then
		return "not slottable"
	end
	if gateProblem(build, node, levels) then
		return "locked"
	end
	return nil
end

-- Moves the node if it already sits in another slot.
function SkillRules.assign(build: Build, id: string, slot: number, open: number, levels: Levels): string?
	local problem = slotProblem(build, id, slot, open, levels)
	if problem then
		return problem
	end
	emptySlotsOf(build, function(slotted)
		return slotted == id
	end)
	build.slots[tostring(slot)] = id
	return nil
end

-- slot: where it was worn. byHand: left for the player to wear (nil with no slot: the slots were full).
export type NewUnlock = { id: string, slot: number?, byHand: boolean? }

-- Whether an unlocked augment may be worn without the player choosing it, given what's worn.
local function wearsItself(node: SkillTrees.Node, worn: { [string]: true }): boolean
	if node.byHand then
		return false
	end
	return node.upgrades == nil or worn[node.upgrades] == true
end

-- Augments unlocked now but not in `before`, each worn in the lowest free open slot (in
-- tab order) unless already worn or left to the player. A skill taken off stays off until it
-- locks and unlocks again.
function SkillRules.wearNew(build: Build, before: { [string]: true }, levels: Levels, open: number): { NewUnlock }
	local now = SkillRules.unlocked(build, levels)
	local worn: { [string]: true } = {}
	for _, id in build.slots do
		worn[id] = true
	end
	local news: { NewUnlock } = {}
	for _, treeId in SkillTrees.TREE_ORDER do
		for _, id in SkillTrees.trees[treeId].order do
			if now[id] and not before[id] then
				if worn[id] then
					table.insert(news, { id = id })
				elseif not wearsItself(SkillTrees.nodes[id], worn) then
					table.insert(news, { id = id, byHand = true })
				else
					local slot: number? = nil
					for i = 1, open do
						if build.slots[tostring(i)] == nil then
							build.slots[tostring(i)] = id
							worn[id] = true
							slot = i
							break
						end
					end
					table.insert(news, { id = id, slot = slot })
				end
			end
		end
	end
	return news
end

function SkillRules.clearSlot(build: Build, slot: number): string?
	if build.slots[tostring(slot)] == nil then
		return "slot empty"
	end
	build.slots[tostring(slot)] = nil
	return nil
end

-- Refunds every rank in the tree and empties its nodes' slots, for free.
local function refundTree(build: Build, treeId: TreeId)
	for _, id in SkillTrees.trees[treeId].order do
		build.ranks[id] = nil
	end
	emptySlotsOf(build, function(slotted)
		return nodes[slotted].tree == treeId
	end)
end

function SkillRules.respecPrice(build: Build): "free" | "token" | "robux"
	if not build.freeRespecUsed then
		return "free"
	end
	return if build.respecTokens > 0 then "token" else "robux"
end

function SkillRules.respec(build: Build, treeId: string): string?
	if SkillTrees.trees[treeId :: TreeId] == nil then
		return "no such tree"
	end
	local tree = treeId :: TreeId
	if spentWhere(build, function(node)
		return node.tree == tree
	end) == 0 then
		return "nothing to refund"
	end
	local price = SkillRules.respecPrice(build)
	if price == "robux" then
		return "respec costs robux"
	elseif price == "free" then
		build.freeRespecUsed = true
	else
		build.respecTokens -= 1
	end
	refundTree(build, tree)
	return nil
end

-- Only open slots count: a skill left in a slot past the count (a lapsed pass) does nothing.
function SkillRules.slotted(build: Build, kind: SkillTrees.Kind, open: number): { string }
	local list = {}
	for slot = 1, open do
		local id = build.slots[tostring(slot)]
		if id and nodes[id].kind == kind then
			table.insert(list, id)
		end
	end
	return list
end

function SkillRules.statBonus(build: Build, stat: string): number
	local sum = 0
	for id, rank in build.ranks do
		local node = nodes[id]
		if node and node.effect and node.effect.stat == stat and (node.kind == "stat" or node.kind == "passive") then
			sum += node.effect.perRank * rank
		end
	end
	return sum
end

-- A valid Build from any saved value, and what was fixed (for a warning).
-- Unknown nodes go, ranks are clamped, a tree whose gates no longer hold is
-- refunded free, and so is every tree of a pool spent past its points (a
-- retune: which tree caused it can't be told).
function SkillRules.repair(raw: any, levels: Levels): (Build, { string })
	local build, fixes = SkillRules.fresh(), {}
	if type(raw) ~= "table" then
		return build, fixes
	end
	for id, rank in if type(raw.ranks) == "table" then raw.ranks else {} do
		local node = nodes[id]
		local kept = if node then Whole.of(rank, 0, node.maxRank) else 0
		if kept ~= rank then
			table.insert(fixes, `{tostring(id)} rank {tostring(rank)} -> {kept}`)
		end
		if kept > 0 then
			build.ranks[id] = kept
		end
	end
	for id, on in if type(raw.milestones) == "table" then raw.milestones else {} do
		if table.find(SkillTrees.MILESTONES, id) and on == true then
			build.milestones[id] = true
		else
			table.insert(fixes, `unknown milestone {tostring(id)} dropped`)
		end
	end
	build.freeRespecUsed = raw.freeRespecUsed == true
	build.respecTokens = Whole.of(raw.respecTokens, 0, Whole.MAX)
	-- Before the overspent check below: a tester's maxed build counts them.
	for pool, extra in if type(raw.testerPoints) == "table" then raw.testerPoints else {} do
		local kept = if table.find(POOLS, pool) then Whole.of(extra, 0, Whole.MAX) else 0
		if kept ~= extra then
			table.insert(fixes, `tester points {tostring(pool)} {tostring(extra)} -> {kept}`)
		end
		if kept > 0 then
			build.testerPoints[pool] = kept
		end
	end
	for _, treeId in SkillTrees.TREE_ORDER do
		local broken = brokenNode(build, treeId, levels)
		if broken then
			table.insert(fixes, `{treeId} refunded: {broken} no longer meets its gates`)
			refundTree(build, treeId)
		end
	end
	for _, pool in POOLS do
		local _, _, free = SkillRules.points(build, pool, levels)
		if free < 0 then
			table.insert(fixes, `{pool} points overspent by {-free}: its trees refunded`)
			for _, treeId in SkillTrees.TREE_ORDER do
				if SkillTrees.trees[treeId].pool == pool then
					refundTree(build, treeId)
				end
			end
		end
	end
	-- Slots last, so they only keep what survived the refunds.
	local slots = if type(raw.slots) == "table" then raw.slots else {}
	for slot = 1, MAX_SLOTS do
		local id = slots[tostring(slot)]
		if id ~= nil and (type(id) ~= "string" or SkillRules.assign(build, id, slot, MAX_SLOTS, levels)) then
			table.insert(fixes, `slot {slot} ({tostring(id)}) emptied`)
		end
	end
	return build, fixes
end

function SkillRules.maxOut(build: Build, levels: Levels): { string }
	for _, pool in POOLS do
		build.testerPoints[pool] = nil
		local earned = SkillRules.points(build, pool, levels)
		local short = POOL_COST[pool] - earned
		build.testerPoints[pool] = if short > 0 then short else nil
	end
	-- A gate opens once the skills under it are bought, so sweep until a pass buys nothing.
	local boughtAny = true
	while boughtAny do
		boughtAny = false
		for _, treeId in SkillTrees.TREE_ORDER do
			for _, id in SkillTrees.trees[treeId].order do
				while SkillRules.addRank(build, id, levels) == nil do
					boughtAny = true
				end
			end
		end
	end
	local fellShort = {}
	for id, node in nodes do
		if rankOf(build, id) < node.maxRank then
			table.insert(fellShort, `{id}: {SkillRules.addProblem(build, id, levels)}`)
		end
	end
	table.sort(fellShort)
	return fellShort
end

return SkillRules
