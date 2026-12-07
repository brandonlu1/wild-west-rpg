--!strict
--[[
	SkillTrees: the four skill trees of V1 (agreed with the user 2026-12-06;
	page "Skill Trees V1"). The rules that read this are
	Shared/Progression/SkillRules.

	  combat    Gunslinger, Desperado, Frontier (design p4): tiers open with
	            points in the branch and a level; each skill needs the one
	            above it; an ultimate needs a rank in a tier-4 skill of its
	            branch and costs 3.
	  body      seven stats (always on) and five augments (slotted); an
	            augment needs its stat ranks and a level.
	  mining    from the Mining level.
	  crafting  from the Crafting level (no crafting system yet).

	Combat and body share the "skill" pool (points from the player's level);
	mining and crafting each have their own pool from their own level.

	Node kinds: stat and passive are always on; active, augment and ultimate
	work only from a loadout slot. Numbers are first guesses.
]]

export type TreeId = "combat" | "body" | "mining" | "crafting"
export type Pool = "skill" | "mining" | "crafting"
export type Kind = "stat" | "passive" | "active" | "augment" | "ultimate"

export type Node = {
	id: string,
	tree: TreeId,
	name: string,
	kind: Kind,
	maxRank: number,
	cost: number, -- points per rank
	level: number, -- player level (combat, body) or profession level (mining, crafting)
	branch: string?, -- combat only
	tier: number?, -- combat only
	branchPoints: number?, -- points needed in the branch's lower tiers (combat)
	needs: { [string]: number }?, -- every one of these nodes at this rank
	needsAny: { string }?, -- at least one rank in one of these
	effect: { stat: string, perRank: number }?, -- for Skills.statBonus
	text: string,
}

export type Tree = { id: TreeId, name: string, pool: Pool, order: { string } }

local SkillTrees = {}

SkillTrees.ULTIMATE_COST = 3
SkillTrees.MILESTONE_POINTS = 3 -- story milestones on top of one point a level from level 2
SkillTrees.PROFESSION_CAP = 20
SkillTrees.PROFESSION_XP_STEP = 100 -- XP from profession level n to n + 1 is STEP x n

-- Loadout slots: open by player level; one more with the Robux pass.
SkillTrees.SLOT_LEVELS = { 1, 1, 5, 10 }
SkillTrees.PASS_SLOTS = 1

-- Combat tier gates (design p4): points in the branch's lower tiers, and level.
SkillTrees.TIERS = {
	{ points = 0, level = 1 },
	{ points = 3, level = 5 },
	{ points = 6, level = 10 },
	{ points = 10, level = 18 },
	{ points = 15, level = 25 },
}

-- Mining XP per vein, by ore (Items ids).
SkillTrees.MINING_XP = { CopperOre = 10, SilverOre = 20, GoldOre = 40 }

local nodes: { [string]: Node } = {}
local trees: { [TreeId]: Tree } = {
	combat = { id = "combat", name = "Combat", pool = "skill", order = {} },
	body = { id = "body", name = "Body", pool = "skill", order = {} },
	mining = { id = "mining", name = "Mining", pool = "mining", order = {} },
	crafting = { id = "crafting", name = "Crafting", pool = "crafting", order = {} },
}

local function add(node: Node)
	assert(nodes[node.id] == nil, `SkillTrees: {node.id} twice`)
	nodes[node.id] = node
	table.insert(trees[node.tree].order, node.id)
end

-- Combat: each branch is two columns over tiers 1 to 4, then its ultimate.
-- Kinds are a first pass (the design names the skills, not their shapes).
local function branch(name: string, columns: { { { any } } }, ultimate: { any })
	for _, column in columns do
		local above: string? = nil
		for tier, row in column do
			local id, display, kind, maxRank = row[1], row[2], row[3], row[4]
			local gate = SkillTrees.TIERS[tier]
			add({
				id = id,
				tree = "combat",
				name = display,
				kind = kind,
				maxRank = maxRank,
				cost = 1,
				level = gate.level,
				branch = name,
				tier = tier,
				branchPoints = gate.points,
				needs = if above then { [above] = 1 } else nil,
				text = "Effect to design.",
			})
			above = id
		end
	end
	local gate = SkillTrees.TIERS[5]
	add({
		id = ultimate[1],
		tree = "combat",
		name = ultimate[2],
		kind = "ultimate",
		maxRank = 1,
		cost = SkillTrees.ULTIMATE_COST,
		level = gate.level,
		branch = name,
		tier = 5,
		branchPoints = gate.points,
		needsAny = { columns[1][4][1], columns[2][4][1] },
		text = "Effect to design.",
	})
end

branch("Gunslinger", {
	{ { "SteadyHand", "Steady Hand", "passive", 3 }, { "MarkForDeath", "Mark for Death", "active", 2 }, { "TrickShot", "Trick Shot", "active", 2 }, { "TwoGunStyle", "Two-Gun Style", "passive", 1 } },
	{ { "FastHands", "Fast Hands", "passive", 3 }, { "CalledShot", "Called Shot", "active", 2 }, { "QuickDraw", "Quick Draw", "active", 2 }, { "DeadeyeFocus", "Deadeye Focus", "passive", 3 } },
}, { "LastLight", "Last Light" })
branch("Desperado", {
	{ { "Scattergun", "Scattergun", "passive", 3 }, { "LitFuse", "Lit Fuse", "active", 2 }, { "ShortFuse", "Short Fuse", "passive", 2 }, { "SawedOff", "Sawed-Off", "passive", 3 } },
	{ { "ThickHide", "Thick Hide", "passive", 3 }, { "BarBrawler", "Bar Brawler", "passive", 2 }, { "SecondWind", "Second Wind", "active", 1 }, { "Intimidate", "Intimidate", "active", 2 } },
}, { "PowderKeg", "Powder Keg" })
branch("Frontier", {
	{ { "TrailSense", "Trail Sense", "passive", 3 }, { "Hogtie", "Hogtie", "active", 2 }, { "BearTrap", "Bear Trap", "active", 2 }, { "BountySense", "Bounty Sense", "passive", 2 } },
	{ { "HardyRider", "Hardy Rider", "passive", 3 }, { "FieldTonic", "Field Tonic", "active", 2 }, { "MountedShooting", "Mounted Shooting", "passive", 2 }, { "RallyCry", "Rally Cry", "active", 2 } },
}, { "ThunderHerd", "Thunder Herd" })

-- Body: stats (3 ranks, 1 point each), then augments gated by stat ranks and level.
local function stat(id: string, name: string, effectStat: string, perRank: number, text: string)
	add({ id = id, tree = "body", name = name, kind = "stat", maxRank = 3, cost = 1, level = 1, effect = { stat = effectStat, perRank = perRank }, text = text })
end
stat("Stamina", "Stamina", "energyMax", 0.15, "+15% energy a rank.")
stat("Recovery", "Recovery", "energyRecovery", 0.15, "Energy comes back 15% sooner a rank.")
stat("Speed", "Speed", "runSpeed", 0.03, "+3% run speed a rank.")
stat("Jump", "Jump", "jumpHeight", 0.08, "+8% jump height a rank.")
stat("Toughness", "Toughness", "maxHealth", 10, "+10 max health a rank.")
stat("Footwork", "Footwork", "moveCooldown", -0.08, "Dash and roll cooldowns 8% shorter a rank.")
stat("Focus", "Focus", "aimSway", -0.10, "10% less aim sway and spread a rank.")

local function augment(id: string, name: string, level: number, cost: number, needs: { [string]: number }, text: string)
	add({ id = id, tree = "body", name = name, kind = "augment", maxRank = 1, cost = cost, level = level, needs = needs, text = text })
end
augment("SteadyAim", "Steady Aim", 6, 2, { Focus = 2 }, "Hold still while aiming and your spread closes to a pin.")
augment("DoubleJump", "Double Jump", 8, 2, { Jump = 2 }, "Jump again in the air.")
augment("DoubleRoll", "Double Roll", 12, 2, { Footwork = 2 }, "Chain a second roll right after the first.")
augment("FlashStep", "Flash Step", 18, 3, { Footwork = 3, Speed = 2 }, "Your dash becomes a short blink.")
augment("GroundSlam", "Ground Slam", 22, 3, { Jump = 3 }, "Roll in the air to slam down and knock enemies back.")

-- Professions: gated by their own level; points start at level 2, so nothing opens at 1.
local function prof(tree: TreeId, id: string, name: string, maxRank: number, level: number, text: string, effect: { stat: string, perRank: number }?)
	add({ id = id, tree = tree, name = name, kind = "passive", maxRank = maxRank, cost = 1, level = level, effect = effect, text = text })
end
prof("mining", "SureSwing", "Sure Swing", 3, 2, "Good-swing window 15% wider a rank.", { stat = "swingWindow", perRank = 0.15 })
prof("mining", "RichSeams", "Rich Seams", 3, 2, "20% chance a rank of one extra ore.", { stat = "extraOreChance", perRank = 0.2 })
prof("mining", "ProspectorsEye", "Prospector's Eye", 2, 5, "Veins within 40, then 80 studs show on your compass.", { stat = "veinSight", perRank = 40 })
prof("mining", "PanMaster", "Pan Master", 3, 6, "+15% gold dust a rank when panning.", { stat = "panYield", perRank = 0.15 })
prof("mining", "HardRock", "Hard Rock", 2, 8, "One fewer good swing to break copper and silver, then every vein.", { stat = "fewerSwings", perRank = 1 })
prof("mining", "LuckyStrike", "Lucky Strike", 1, 12, "5% chance a vein also gives a gem.", { stat = "gemChance", perRank = 0.05 })
prof("mining", "Blasting", "Blasting", 1, 15, "Blast a seam open with dynamite.")
prof("crafting", "WorkbenchI", "Workbench I", 1, 2, "Basic recipes: ammo, bandages, tonics.")
prof("crafting", "Thrifty", "Thrifty", 3, 3, "10% chance a rank to keep a material.", { stat = "keepMaterial", perRank = 0.1 })
prof("crafting", "QuickHands", "Quick Hands", 2, 4, "Crafting 20% faster a rank.", { stat = "craftSpeed", perRank = 0.2 })
prof("crafting", "FineWork", "Fine Work", 3, 5, "+5% a rank for a Fine result.", { stat = "fineChance", perRank = 0.05 })
prof("crafting", "WorkbenchII", "Workbench II", 1, 8, "Gun parts and leather goods.")
prof("crafting", "Batch", "Batch", 1, 10, "Make up to 5 at once.")
prof("crafting", "WorkbenchIII", "Workbench III", 1, 15, "Fine guns and gear.")
nodes.WorkbenchII.needs = { WorkbenchI = 1 }
nodes.WorkbenchIII.needs = { WorkbenchII = 1 }

SkillTrees.nodes = nodes
SkillTrees.trees = trees
SkillTrees.TREE_ORDER = { "combat", "body", "mining", "crafting" } :: { TreeId }

return SkillTrees
