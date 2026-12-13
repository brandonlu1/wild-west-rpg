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
	  mining, gunsmithing, leatherworking, apothecary
	            each from its own level, spent only at its station
	            (Tables/Professions; the trades wait for the crafting system).

	Combat and body share the "skill" pool (points from the player's level);
	every profession has its own pool, named like its tree, from its own level.

	Node kinds: stat and passive are always on; active, augment and ultimate
	work only from a loadout slot. Numbers are first guesses.
]]

export type TreeId = "combat" | "body" | "mining" | "gunsmithing" | "leatherworking" | "apothecary"
export type Pool = "skill" | "mining" | "gunsmithing" | "leatherworking" | "apothecary"
export type Kind = "stat" | "passive" | "active" | "augment" | "ultimate"

export type Node = {
	id: string,
	tree: TreeId,
	name: string,
	kind: Kind,
	maxRank: number,
	cost: number, -- points per rank
	level: number, -- player level (combat, body) or the profession's level
	branch: string?, -- combat only
	tier: number?, -- combat only
	branchPoints: number?, -- points needed in the branch's lower tiers (combat)
	needs: { [string]: number }?, -- every one of these nodes at this rank
	needsAny: { string }?, -- at least one rank in one of these
	effect: { stat: string, perRank: number }?, -- for Skills.statBonus
	text: string,
}

export type Tree = { name: string, pool: Pool, order: { string } }

local SkillTrees = {}

SkillTrees.ULTIMATE_COST = 3
-- The story milestones that each give a skill point on top of one a level from level 2.
-- TODO: the ids are placeholders until the story's acts are final (only these are granted).
SkillTrees.MILESTONES = { "act1_end", "act2_end", "act3_end" }
SkillTrees.MILESTONE_POINTS = #SkillTrees.MILESTONES
-- Seconds after buying that a rank can still be taken back (and only until its tree's screen reopens).
SkillTrees.UNDO_SECONDS = 60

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

local nodes: { [string]: Node } = {}
local trees: { [TreeId]: Tree } = {
	combat = { name = "Combat", pool = "skill", order = {} },
	body = { name = "Body", pool = "skill", order = {} },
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

-- Combat: each branch is two columns over tiers 1 to 4, then its ultimate.
-- Kinds are a first pass (the design names the skills, not their shapes).
local function branch(name: string, columns: { { { any } } }, ultimate: { any })
	local tops = {} -- each column's last skill: an ultimate needs a rank in one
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
		table.insert(tops, above)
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
		needsAny = tops,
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
SkillTrees.TREE_ORDER = { "combat", "body", "mining", "gunsmithing", "leatherworking", "apothecary" } :: { TreeId }

return SkillTrees
