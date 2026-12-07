-- Tests for ReplicatedStorage.Shared.Screens.TradeLayouts against Tables.SkillTrees:
-- every skill of a laid-out tree has exactly one spot on its station screen,
-- a mine shaft's depths match the levels its skills open at, and a
-- blueprint's lines join real spots and draw every "needs" link.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)
	local TradeLayouts = require(ReplicatedStorage.Shared.Screens.TradeLayouts)
	local expect = t.expect

	local function sameSkills(trade, spots)
		local order = SkillTrees.trees[trade].order
		for _, id in order do
			expect.truthy(spots[id], `{trade}: {id} has no spot`)
		end
		local count = 0
		for id in spots do
			count += 1
			expect.equal(SkillTrees.nodes[id] and SkillTrees.nodes[id].tree, trade)
		end
		expect.equal(count, #order)
	end

	t.test("a shaft holds its tree, each skill at the depth of its level", function()
		for trade, layout in TradeLayouts.shaft do
			sameSkills(trade, layout.spots)
			for i = 2, #layout.depths do
				expect.truthy(layout.depths[i] > layout.depths[i - 1], `{trade}: depths go deeper`)
			end
			for id, spot in layout.spots do
				local level = SkillTrees.nodes[id].level
				local top, below = layout.depths[spot.depth], layout.depths[spot.depth + 1]
				expect.truthy(top ~= nil and level >= top and (below == nil or level < below), `{trade}: {id} (level {level}) at depth {spot.depth}`)
				expect.truthy(spot.x >= 0 and spot.x <= 1, `{trade}: {id} inside the shaft`)
			end
		end
	end)

	t.test("a blueprint holds its tree; its lines join spots and draw every needs link", function()
		for trade, layout in TradeLayouts.blueprint do
			sameSkills(trade, layout.spots)
			local drawn = {}
			for _, link in layout.links do
				expect.truthy(layout.spots[link[1]] and layout.spots[link[2]], `{trade}: a line to nowhere`)
				drawn[link[1] .. ">" .. link[2]] = true
			end
			for id, spot in layout.spots do
				expect.truthy(spot.x >= 0 and spot.x <= 1 and spot.y >= 0 and spot.y <= 1, `{trade}: {id} on the paper`)
				for need in SkillTrees.nodes[id].needs or {} do
					expect.truthy(drawn[need .. ">" .. id], `{trade}: {need} to {id} isn't drawn`)
				end
			end
		end
	end)

	t.test("Mining and Gunsmithing have their screens laid out", function()
		expect.truthy(TradeLayouts.shaft.mining)
		expect.truthy(TradeLayouts.blueprint.gunsmithing)
	end)
end
