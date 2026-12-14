--!strict
--[[
	SkillTrees: the skill trees (V1 agreed with the user 2026-12-06; the tab's
	four columns 2026-12-14; skills that unlock on a stat's track, the user's
	pick from the page "Skills tab: stat list with tabs" the same day). The
	rules that read this are Shared/Progression/SkillRules.

	  quick, tough, sharp, blade
	            the Skills tab's tabs. Each is a list of stats you climb
	            (each needs a rank in the one below). A skill sits on one
	            stat's track: it unlocks by itself once that stat reaches its
	            rank and the player its level, and is never bought. Blade
	            waits for melee combat, so it has no nodes yet. Only what works
	            in the game is listed: the rest of the design (Flash Step,
	            Ground Slam, Fast Hands) joins as each is built
	            (docs/skill-trees.md).
	  mining, gunsmithing, leatherworking, apothecary
	            each from its own level, spent only at its station
	            (Tables/Professions; the trades wait for the crafting system).

	The tab's trees share the "skill" pool (points from the player's level);
	every profession has its own pool, named like its tree, from its own level.

	Node kinds: stat and passive are bought a rank at a time and are always
	on; an augment (a skill) has no ranks, unlocks by its gates alone and works
	only from a loadout slot. Numbers are first guesses.

	Roll is how a player picks their dodge (user, 2026-12-14): worn, the dodge
	rolls instead of dashing, so it is only ever worn by hand (`byHand`).
]]

export type TreeId = "quick" | "tough" | "sharp" | "blade" | "mining" | "gunsmithing" | "leatherworking" | "apothecary"
export type Pool = "skill" | "mining" | "gunsmithing" | "leatherworking" | "apothecary"
export type Kind = "stat" | "passive" | "augment"

export type Node = {
	id: string,
	tree: TreeId,
	name: string,
	kind: Kind,
	maxRank: number, -- 0 for an augment: it is unlocked, never bought
	cost: number, -- points per rank (0 for an augment)
	level: number, -- player level (the tab's trees) or the profession's level
	needs: { [string]: number }?, -- every one of these nodes at this rank (an augment: its one stat)
	effect: { stat: string, perRank: number }?, -- for Skills.statBonus
	-- An augment that swaps a move the player already has (Roll): never worn by itself on unlock.
	byHand: boolean?,
	-- The augment this one upgrades: it does nothing without it, so it is worn by itself only beside it.
	upgrades: string?,
	text: string,
}

export type UnlockOptions = { byHand: boolean?, upgrades: string? }

export type Tree = { name: string, pool: Pool, order: { string } }

local SkillTrees = {}

-- The story milestones that each give a skill point on top of one a level from level 2.
-- TODO: the ids are placeholders until the story's acts are final (only these are granted).
SkillTrees.MILESTONES = { "act1_end", "act2_end", "act3_end" }
SkillTrees.MILESTONE_POINTS = #SkillTrees.MILESTONES
-- Seconds after buying that a rank can still be taken back (and only until its tree's screen reopens).
SkillTrees.UNDO_SECONDS = 60

-- Loadout slots: open by player level; one more with the Robux pass.
SkillTrees.SLOT_LEVELS = { 1, 1, 5, 10 }
SkillTrees.PASS_SLOTS = 1

local nodes: { [string]: Node } = {}
local trees: { [TreeId]: Tree } = {
	quick = { name = "Quick", pool = "skill", order = {} },
	tough = { name = "Tough", pool = "skill", order = {} },
	sharp = { name = "Sharp", pool = "skill", order = {} },
	blade = { name = "Blade", pool = "skill", order = {} },
	mining = { name = "Mining", pool = "mining", order = {} },
	gunsmithing = { name = "Gunsmithing", pool = "gunsmithing", order = {} },
	leatherworking = { name = "Leatherworking", pool = "leatherworking", order = {} },
	apothecary = { name = "Apothecary", pool = "apothecary", order = {} },
}

local function add(node: Node)
	assert(nodes[node.id] == nil, `SkillTrees: {node.id} twice`)
	nodes[node.id] = node
	table.insert(trees[node.tree].order, node.id)
end

-- A stat's ranks, each a point. Five, so the tab's 35 outrun the 32 points a level 30 player earns.
SkillTrees.STAT_RANKS = 5

-- A column's stats, bottom first: STAT_RANKS ranks at 1 point each, and each needs a rank in the one below.
local function climb(tree: TreeId, stats: { { any } })
	local below: string? = nil
	for _, row in stats do
		local id, name, effectStat, perRank, text = row[1], row[2], row[3], row[4], row[5]
		add({
			id = id,
			tree = tree,
			name = name,
			kind = "stat",
			maxRank = SkillTrees.STAT_RANKS,
			cost = 1,
			level = 1,
			needs = if below then { [below] = 1 } else nil,
			effect = { stat = effectStat, perRank = perRank },
			text = text,
		})
		below = id
	end
end

-- A skill on one stat's track: that stat's rank and a level unlock it, free.
local function unlock(
	tree: TreeId,
	id: string,
	name: string,
	level: number,
	onStat: string,
	rank: number,
	text: string,
	options: UnlockOptions?
)
	local stat = nodes[onStat]
	assert(stat and stat.tree == tree and stat.kind == "stat", `SkillTrees: {id} sits on {onStat}, not a {tree} stat`)
	assert(rank >= 1 and rank <= stat.maxRank, `SkillTrees: {id} unlocks at {onStat} rank {rank}, off its track`)
	local upgrades = options and options.upgrades
	assert(upgrades == nil or (nodes[upgrades] and nodes[upgrades].kind == "augment"), `SkillTrees: {id} upgrades {tostring(upgrades)}, not an earlier skill`)
	add({
		id = id,
		tree = tree,
		name = name,
		kind = "augment",
		maxRank = 0,
		cost = 0,
		level = level,
		needs = { [onStat] = rank },
		byHand = options and options.byHand,
		upgrades = upgrades,
		text = text,
	})
end

-- Per rank, so the top rank gives about what three ranks did before.
climb("quick", {
	{ "Speed", "Speed", "runSpeed", 0.02, "+2% run speed a rank." },
	{ "Jump", "Jump", "jumpHeight", 0.05, "+5% jump height a rank." },
	{ "Footwork", "Footwork", "moveCooldown", -0.05, "Dash and roll come back 5% sooner a rank." },
})
-- Worn, the dodge input rolls instead of dashing (Movement/Dodge). Speed's track: the page holds one skill a track.
unlock("quick", "Roll", "Roll", 1, "Speed", 1, "Wear it and your dodge rolls instead of dashing.", { byHand = true })
unlock("quick", "DoubleJump", "Double Jump", 8, "Jump", 3, "Jump again in the air.")
unlock(
	"quick",
	"DoubleRoll",
	"Double Roll",
	12,
	"Footwork",
	3,
	"With Roll worn, chain a second roll right after the first.",
	{ upgrades = "Roll" }
)

climb("tough", {
	{ "Toughness", "Toughness", "maxHealth", 6, "+6 max health a rank." },
	{ "Stamina", "Stamina", "energyMax", 0.09, "+9% energy a rank." },
	{ "Recovery", "Recovery", "energyRecovery", 0.09, "Energy comes back 9% sooner a rank." },
})

climb("sharp", {
	{ "Focus", "Focus", "aimSway", -0.06, "6% less spread a rank." },
})
unlock("sharp", "SteadyAim", "Steady Aim", 6, "Focus", 3, "Stand still while aiming and your spread closes to a pin.")

-- Professions: gated by their own level; points start at level 2, so nothing opens at 1.
local function prof(tree: TreeId, id: string, name: string, maxRank: number, level: number, text: string, effect: { stat: string, perRank: number }?, needs: { [string]: number }?)
	add({ id = id, tree = tree, name = name, kind = "passive", maxRank = maxRank, cost = 1, level = level, effect = effect, needs = needs, text = text })
end
prof("mining", "SureSwing", "Sure Swing", 3, 2, "Good-swing window 15% wider a rank.", { stat = "swingWindow", perRank = 0.15 })
prof("mining", "RichSeams", "Rich Seams", 3, 2, "20% chance a rank of one extra ore.", { stat = "extraOreChance", perRank = 0.2 })
prof("mining", "ProspectorsEye", "Prospector's Eye", 2, 5, "Veins within 40, then 80 studs show on your compass.", { stat = "veinSight", perRank = 40 })
prof("mining", "PanMaster", "Pan Master", 3, 6, "+15% gold dust a rank when panning.", { stat = "panYield", perRank = 0.15 })
prof("mining", "HardRock", "Hard Rock", 2, 8, "One fewer good swing to break copper and silver, then every vein.", { stat = "fewerSwings", perRank = 1 })
prof("mining", "LuckyStrike", "Lucky Strike", 1, 12, "5% chance a vein also gives a gem.", { stat = "gemChance", perRank = 0.05 })
prof("mining", "Blasting", "Blasting", 1, 15, "Blast a seam open with dynamite.")
prof("gunsmithing", "GunPartsI", "Gun Parts I", 1, 2, "Repairs and basic gun parts.")
prof("gunsmithing", "ThriftyBench", "Thrifty Bench", 3, 3, "10% chance a rank to keep a material.", { stat = "gunKeepMaterial", perRank = 0.1 })
prof("gunsmithing", "QuickBench", "Quick Hands", 2, 4, "Bench work 20% faster a rank.", { stat = "gunWorkSpeed", perRank = 0.2 })
prof("gunsmithing", "FineGuns", "Fine Work", 3, 5, "+5% a rank for a Fine gun.", { stat = "gunFineChance", perRank = 0.05 })
prof("gunsmithing", "GunPartsII", "Gun Parts II", 1, 8, "Sidearm and long-gun parts.", nil, { GunPartsI = 1 })
prof("gunsmithing", "Engraving", "Engraving", 1, 12, "Engrave your guns (looks only).")
prof("gunsmithing", "GunPartsIII", "Gun Parts III", 1, 15, "Fine guns.", nil, { GunPartsII = 1 })
prof("leatherworking", "PatternsI", "Patterns I", 1, 2, "Hats and boots.")
prof("leatherworking", "ThriftyHides", "Thrifty", 3, 3, "10% chance a rank to keep a hide.", { stat = "hideKeepMaterial", perRank = 0.1 })
prof("leatherworking", "QuickStitch", "Quick Hands", 2, 4, "Stitching 20% faster a rank.", { stat = "stitchSpeed", perRank = 0.2 })
prof("leatherworking", "FineStitch", "Fine Stitch", 3, 5, "+5% a rank for a Fine piece.", { stat = "stitchFineChance", perRank = 0.05 })
prof("leatherworking", "DeepPockets", "Deep Pockets", 2, 6, "Bags you make hold 2 more a rank.", { stat = "bagSlots", perRank = 2 })
prof("leatherworking", "PatternsII", "Patterns II", 1, 8, "Shirts, trousers and gloves.", nil, { PatternsI = 1 })
prof("leatherworking", "PatternsIII", "Patterns III", 1, 15, "Dusters, saddlebags and big packs.", nil, { PatternsII = 1 })
prof("apothecary", "RemediesI", "Remedies I", 1, 2, "Bandages and smelling salts.")
prof("apothecary", "ThriftyHerbs", "Thrifty", 3, 3, "10% chance a rank to keep an herb.", { stat = "herbKeepMaterial", perRank = 0.1 })
prof("apothecary", "Potent", "Potent", 3, 5, "Tonics heal 10% more a rank.", { stat = "tonicHealing", perRank = 0.1 })
prof("apothecary", "RemediesII", "Remedies II", 1, 8, "Tonics.", nil, { RemediesI = 1 })
prof("apothecary", "BrewBatch", "Batch", 1, 10, "Brew up to 5 at once.")
prof("apothecary", "FieldMedic", "Field Medic", 1, 12, "Bandage a posse member.")
prof("apothecary", "RemediesIII", "Remedies III", 1, 15, "Antidotes and fire salve: cure poison and burning.", nil, { RemediesII = 1 })

SkillTrees.nodes = nodes
SkillTrees.trees = trees
SkillTrees.TREE_ORDER = { "quick", "tough", "sharp", "blade", "mining", "gunsmithing", "leatherworking", "apothecary" } :: { TreeId }
-- The Skills tab's tabs, in order; professions show at their stations.
SkillTrees.TAB_TREES = { "quick", "tough", "sharp", "blade" } :: { TreeId }

return SkillTrees
