--!strict
--[[
	Shape: where each node of a column sits, as plain numbers, from the tree's
	data alone. A private part of SkillsController.

	The stats are the trunk, climbed in the tree's order (step 1 at the
	bottom). A skill branches off the stat it needs, a little further up,
	alternately right then left of the trunk (lane +1, -1).

	  Shape.of(treeId) -> { spots = { [id] = { step, lane } }, links = { { from, to } }, steps }
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)

export type Spot = { step: number, lane: number } -- lane 0 is the trunk; a branch's step is its stat's
export type Shape = { spots: { [string]: Spot }, links: { { string } }, steps: number }

local Shape = {}

-- The stat a skill branches off: its one need (SkillTrees.branch makes exactly one).
local function stemOf(node: SkillTrees.Node): string
	local stem: string? = nil
	for id in node.needs or {} do
		assert(stem == nil, `SkillsController.Shape: {node.id} needs two nodes; a branch grows off one stat`)
		stem = id
	end
	assert(stem, `SkillsController.Shape: {node.id} needs no stat, so it has nowhere to branch from`)
	return stem
end

function Shape.of(treeId: string): Shape
	local tree = SkillTrees.trees[treeId :: SkillTrees.TreeId]
	assert(tree, `SkillsController.Shape: no tree '{treeId}'`)
	local spots: { [string]: Spot } = {}
	local links: { { string } } = {}
	local steps = 0
	local below: string? = nil
	for _, id in tree.order do
		if SkillTrees.nodes[id].kind == "stat" then
			steps += 1
			spots[id] = { step = steps, lane = 0 }
			if below then
				table.insert(links, { below, id })
			end
			below = id
		end
	end
	local side = 1
	for _, id in tree.order do
		local node = SkillTrees.nodes[id]
		if node.kind ~= "stat" then
			local stem = stemOf(node)
			local at = spots[stem]
			assert(at and at.lane == 0, `SkillsController.Shape: {id} branches off {stem}, which isn't on {treeId}'s trunk`)
			spots[id] = { step = at.step, lane = side }
			table.insert(links, { stem, id })
			side = -side
		end
	end
	return { spots = spots, links = links, steps = steps }
end

return Shape
