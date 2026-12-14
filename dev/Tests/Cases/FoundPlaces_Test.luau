-- Tests for ReplicatedStorage.Shared.Progression.FoundPlaces: the save
-- section of discovered places. A place is new once, a save survives junk
-- and rollbacks, and the Map tab's rows fit its screen.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local ExperienceTable = require(ReplicatedStorage.Shared.Tables.Experience)
	local FoundPlaces = require(ReplicatedStorage.Shared.Progression.FoundPlaces)
	local Levels = require(ReplicatedStorage.Shared.Progression.Levels)
	local Places = require(ReplicatedStorage.Shared.Tables.Places)
	local Screens = require(ReplicatedStorage.Shared.Screens)
	local WorldMap = require(ReplicatedStorage.Shared.Tables.WorldMap)
	local expect = t.expect

	local town = WorldMap.Dustwater
	local TOWN_X, TOWN_Z = (town.x0 + town.x1) / 2, (town.z0 + town.z1) / 2

	t.test("a fresh section has found nothing", function()
		local data = FoundPlaces.fresh()
		for _, place in Places.list do
			expect.falsy(FoundPlaces.has(data, place.id))
		end
		expect.equal(#FoundPlaces.mapRows(data), 0)
		expect.falsy(FoundPlaces.fresh().found == data.found) -- never one shared table
	end)

	t.test("a place is new until it is marked, then never again", function()
		local data = FoundPlaces.fresh()
		local fresh = FoundPlaces.unfoundAt(data, TOWN_X, TOWN_Z)
		expect.equal(#fresh, 1)
		expect.equal(fresh[1].id, "Dustwater")
		expect.truthy(FoundPlaces.mark(data, "Dustwater"))
		expect.falsy(FoundPlaces.mark(data, "Dustwater"))
		expect.truthy(FoundPlaces.has(data, "Dustwater"))
		expect.equal(#FoundPlaces.unfoundAt(data, TOWN_X, TOWN_Z), 0)
	end)

	t.test("unknown place ids are refused", function()
		local data = FoundPlaces.fresh()
		expect.throws(function()
			FoundPlaces.mark(data, "Atlantis")
		end)
		expect.throws(function()
			FoundPlaces.has(data, "Atlantis")
		end)
	end)

	t.test("repair keeps a good save as it is", function()
		local data, fixes = FoundPlaces.repair({ found = { Dustwater = true, HollowMesa = true } })
		expect.equal(#fixes, 0)
		expect.deepEqual(data, { found = { Dustwater = true, HollowMesa = true } })
		local fresh, none = FoundPlaces.repair(nil)
		expect.equal(#none, 0)
		expect.deepEqual(fresh, FoundPlaces.fresh())
	end)

	t.test("repair starts over from junk and drops bad entries", function()
		local data, fixes = FoundPlaces.repair("oops")
		expect.deepEqual(data, FoundPlaces.fresh())
		expect.equal(#fixes, 1)
		data, fixes = FoundPlaces.repair({ found = 7 })
		expect.deepEqual(data, FoundPlaces.fresh())
		expect.equal(#fixes, 1)
		data, fixes = FoundPlaces.repair({ found = { Dustwater = true, HollowMesa = "yes", [3] = true } })
		expect.deepEqual(data, { found = { Dustwater = true } })
		expect.equal(#fixes, 2)
	end)

	t.test("repair keeps places this server doesn't know, so a rollback can't pay twice", function()
		local data, fixes = FoundPlaces.repair({ found = { Dustwater = true, BootHill = true } })
		expect.equal(#fixes, 0)
		expect.truthy(data.found.BootHill)
		local rows = FoundPlaces.mapRows(data)
		expect.equal(#rows, 1) -- listed only once this server knows it
		expect.equal(rows[1].place, "Dustwater")
	end)

	t.test("the Map rows list found places in map order, shaped for the Map tab", function()
		local data = FoundPlaces.fresh()
		local last = Places.list[#Places.list]
		FoundPlaces.mark(data, last.id)
		FoundPlaces.mark(data, Places.list[1].id)
		local rows = FoundPlaces.mapRows(data)
		expect.equal(#rows, 2)
		expect.equal(rows[1].place, Places.list[1].id)
		expect.equal(rows[2].place, last.id)

		local placesBlock
		for _, block in (Screens.get("Map") :: any).blocks do
			if block.key == "places" then
				placesBlock = block
			end
		end
		expect.truthy(placesBlock)
		for _, row in rows do
			for _, field in placesBlock.show do
				expect.equal(field .. " " .. tostring(row[field] ~= nil), field .. " true")
			end
			for _, action in placesBlock.actions do
				for arg, kind in action.args or {} do
					expect.equal(`{action.intent} {arg} {type(row[arg])}`, `{action.intent} {arg} {kind}`)
				end
			end
		end
	end)

	t.test("a discovery is worth 5 kills at the player's level", function()
		expect.equal(ExperienceTable.sources.discovery, 5)
		for _, level in { 1, 10, 30 } do
			expect.equal(Levels.forSource(level, "discovery"), 5 * Levels.killWorth(level))
		end
	end)
end
