--!strict
--[[
	SkillRules: the skill tree rules (Tables/SkillTrees) as plain functions
	over a player's saved Build, shared by Server Skills and the tests.
	Functions that check return nil when the change is allowed, else a
	reason code the client puts into words.

	  SkillRules.fresh()                          a new player's Build
	  SkillRules.repair(raw)                      a valid Build from whatever a save holds
	  SkillRules.poolOf(treeId)                   "skill", "mining" or "crafting"
	  SkillRules.points(build, pool, level)       total, spent, free
	  SkillRules.addProblem(build, id, level)     why one more rank can't be bought
	  SkillRules.removeProblem(build, id, level)  why a rank can't be taken back
	  SkillRules.brokenTree(build, treeId, level) the first node whose gates no longer hold
	  SkillRules.slotCount(level, hasPass)        loadout slots open
	  SkillRules.slotProblem(build, id, slot, level, hasPass)
	  SkillRules.respecCost(build)                "free", "token" or "robux"
	  SkillRules.respec(build, treeId)            refund a tree; returns the points refunded
	  SkillRules.addProfessionXp(build, prof, n)  levels gained
	  SkillRules.statBonus(build, stat)           summed effects of owned stats and passives
	  SkillRules.slotted(build, kind, open)       slotted node ids of a kind in the first `open` slots
	  SkillRules.treeRanks(build, treeId)         points spent in one tree

	Reason codes: "unknown", "max", "points", "level", "branch", "needs",
	"rank", "depends", "slot", "kind", "owned", "ultimate".
]]

local SkillTrees = require(script.Parent.Parent.Tables.SkillTrees)

type Node = SkillTrees.Node
type TreeId = SkillTrees.TreeId
type Pool = SkillTrees.Pool

export type Profession = { level: number, xp: number }
export type Build = {
	ranks: { [string]: number },
	milestones: { [string]: boolean },
	slots: { [string]: string }, -- "1".."5": string keys, since a data store can't hold an array with gaps
	freeRespecUsed: boolean,
	respecTokens: number,
	professions: { [string]: Profession }, -- "mining", "crafting"
}

local nodes = SkillTrees.nodes
local SLOTTABLE = { active = true, augment = true, ultimate = true }
local MAX_SLOTS = #SkillTrees.SLOT_LEVELS + SkillTrees.PASS_SLOTS
local MAX_WHOLE = 2 ^ 31

local SkillRules = {}

function SkillRules.fresh(): Build
	return {
		ranks = {},
		milestones = {},
		slots = {},
		freeRespecUsed = false,
		respecTokens = 0,
		professions = { mining = { level = 1, xp = 0 }, crafting = { level = 1, xp = 0 } },
	}
end

function SkillRules.poolOf(treeId: TreeId): Pool
	return SkillTrees.trees[treeId].pool
end

local function whole(value: any, low: number, high: number): number
	if type(value) ~= "number" or value ~= value then
		return low
	end
	return math.clamp(math.floor(value), low, high)
end

local function rankOf(build: Build, id: string): number
	return build.ranks[id] or 0
end

-- The level a node's gate reads: the player's for combat and body, the profession's otherwise.
local function gateLevel(build: Build, node: Node, level: number): number
	if node.tree == "mining" or node.tree == "crafting" then
		return build.professions[node.tree].level
	end
	return level
end

function SkillRules.points(build: Build, pool: Pool, level: number): (number, number, number)
	local total
	if pool == "skill" then
		local milestones = 0
		for _ in build.milestones do
			milestones += 1
		end
		total = math.max(0, level - 1) + math.min(milestones, SkillTrees.MILESTONE_POINTS)
	else
		total = build.professions[pool].level - 1
	end
	local spent = 0
	for id, rank in build.ranks do
		local node = nodes[id]
		if node and SkillTrees.trees[node.tree].pool == pool then
			spent += rank * node.cost
		end
	end
	return total, spent, total - spent
end

-- Points spent in a combat branch's tiers below `tier`.
local function lowerBranchPoints(build: Build, branch: string, tier: number): number
	local sum = 0
	for id, rank in build.ranks do
		local node = nodes[id]
		if node and node.branch == branch and (node.tier :: number) < tier then
			sum += rank * node.cost
		end
	end
	return sum
end

-- Why `node` couldn't be held with the build as it is (nil: it can).
local function gateProblem(build: Build, node: Node, level: number): string?
	if gateLevel(build, node, level) < node.level then
		return "level"
	end
	if node.branchPoints and lowerBranchPoints(build, node.branch :: string, node.tier :: number) < node.branchPoints then
		return "branch"
	end
	if node.needs then
		for id, rank in node.needs do
			if rankOf(build, id) < rank then
				return "needs"
			end
		end
	end
	if node.needsAny then
		local any = false
		for _, id in node.needsAny do
			any = any or rankOf(build, id) > 0
		end
		if not any then
			return "needs"
		end
	end
	return nil
end

function SkillRules.addProblem(build: Build, id: string, level: number): string?
	local node = nodes[id]
	if node == nil then
		return "unknown"
	end
	if rankOf(build, id) >= node.maxRank then
		return "max"
	end
	local _, _, free = SkillRules.points(build, SkillTrees.trees[node.tree].pool, level)
	if free < node.cost then
		return "points"
	end
	return gateProblem(build, node, level)
end

function SkillRules.brokenTree(build: Build, treeId: TreeId, level: number): string?
	for _, id in SkillTrees.trees[treeId].order do
		if rankOf(build, id) > 0 and gateProblem(build, nodes[id], level) then
			return id
		end
	end
	return nil
end

function SkillRules.removeProblem(build: Build, id: string, level: number): string?
	local node = nodes[id]
	if node == nil then
		return "unknown"
	end
	local rank = rankOf(build, id)
	if rank <= 0 then
		return "rank"
	end
	build.ranks[id] = if rank > 1 then rank - 1 else nil
	local broken = SkillRules.brokenTree(build, node.tree, level)
	build.ranks[id] = rank
	return if broken then "depends" else nil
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

function SkillRules.slotProblem(build: Build, id: string, slot: number, level: number, hasPass: boolean): string?
	local node = nodes[id]
	if node == nil then
		return "unknown"
	end
	if slot % 1 ~= 0 or slot < 1 or slot > SkillRules.slotCount(level, hasPass) then
		return "slot"
	end
	if not SLOTTABLE[node.kind] then
		return "kind"
	end
	if rankOf(build, id) < 1 then
		return "owned"
	end
	if node.kind == "ultimate" then
		for other, otherId in build.slots do
			if other ~= tostring(slot) and otherId ~= id and nodes[otherId].kind == "ultimate" then
				return "ultimate"
			end
		end
	end
	return nil
end

function SkillRules.respecCost(build: Build): string
	if not build.freeRespecUsed then
		return "free"
	end
	return if build.respecTokens > 0 then "token" else "robux"
end

-- Refunds every rank in the tree and empties slots that held its nodes. Pays nothing; see respecCost.
function SkillRules.respec(build: Build, treeId: TreeId): number
	local refunded = 0
	for _, id in SkillTrees.trees[treeId].order do
		refunded += rankOf(build, id) * nodes[id].cost
		build.ranks[id] = nil
	end
	for slot, id in build.slots do
		if nodes[id].tree == treeId then
			build.slots[slot] = nil
		end
	end
	return refunded
end

function SkillRules.treeRanks(build: Build, treeId: TreeId): number
	local spent = 0
	for _, id in SkillTrees.trees[treeId].order do
		spent += rankOf(build, id) * nodes[id].cost
	end
	return spent
end

function SkillRules.addProfessionXp(build: Build, prof: string, amount: number): number
	local p = build.professions[prof]
	assert(p ~= nil, `SkillRules.addProfessionXp: no profession '{prof}' (mining or crafting)`)
	assert(amount >= 0 and amount % 1 == 0, `SkillRules.addProfessionXp: {amount} isn't a whole amount`)
	local gained = 0
	p.xp += amount
	while p.level < SkillTrees.PROFESSION_CAP and p.xp >= SkillTrees.PROFESSION_XP_STEP * p.level do
		p.xp -= SkillTrees.PROFESSION_XP_STEP * p.level
		p.level += 1
		gained += 1
	end
	if p.level >= SkillTrees.PROFESSION_CAP then
		p.xp = 0
	end
	return gained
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

-- Only open slots count: a slot past the count (a pass that lapsed) keeps its skill but does nothing.
function SkillRules.slotted(build: Build, kind: SkillTrees.Kind, open: number): { string }
	local list = {}
	for slot = 1, math.min(open, MAX_SLOTS) do
		local id = build.slots[tostring(slot)]
		if id and nodes[id].kind == kind then
			table.insert(list, id)
		end
	end
	return list
end

-- A valid shape from any saved value: unknown nodes dropped, ranks clamped,
-- slots kept only for owned slottable nodes. Gates and points need the
-- player's level, so Server Skills checks those after this.
function SkillRules.repair(raw: any): Build
	local build = SkillRules.fresh()
	if type(raw) ~= "table" then
		return build
	end
	if type(raw.ranks) == "table" then
		for id, rank in raw.ranks do
			local node = nodes[id]
			local r = if node then whole(rank, 0, node.maxRank) else 0
			if r > 0 then
				build.ranks[id] = r
			end
		end
	end
	if type(raw.milestones) == "table" then
		for id, on in raw.milestones do
			if type(id) == "string" and on == true then
				build.milestones[id] = true
			end
		end
	end
	if type(raw.slots) == "table" then
		local ultimate = false
		for slot = 1, MAX_SLOTS do
			local id = raw.slots[slot] or raw.slots[tostring(slot)]
			local node = if type(id) == "string" then nodes[id] else nil
			if node and SLOTTABLE[node.kind] and rankOf(build, id) > 0 and not (node.kind == "ultimate" and ultimate) then
				build.slots[tostring(slot)] = id
				ultimate = ultimate or node.kind == "ultimate"
			end
		end
	end
	build.freeRespecUsed = raw.freeRespecUsed == true
	build.respecTokens = whole(raw.respecTokens, 0, MAX_WHOLE)
	if type(raw.professions) == "table" then
		for _, prof in { "mining", "crafting" } do
			local p = raw.professions[prof]
			if type(p) == "table" then
				build.professions[prof].level = whole(p.level, 1, SkillTrees.PROFESSION_CAP)
				build.professions[prof].xp = whole(p.xp, 0, MAX_WHOLE)
			end
		end
	end
	return build
end

return SkillRules
