-- Tests for ReplicatedStorage.Shared.Progression.Waypoint: the pinned place
-- behind the compass. Only found places can be pinned, and arriving unpins.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local FoundPlaces = require(ReplicatedStorage.Shared.Progression.FoundPlaces)
	local Waypoint = require(ReplicatedStorage.Shared.Progression.Waypoint)
	local Places = require(ReplicatedStorage.Shared.Tables.Places)
	local expect = t.expect

	local coyotes = Places.byId.CoyoteRange
	local FAR_X, FAR_Z = coyotes.x + 2000, coyotes.z

	local function foundOnly(...: string): FoundPlaces.Data
		local found = FoundPlaces.fresh()
		for _, id in { ... } do
			FoundPlaces.mark(found, id)
		end
		return found
	end

	t.test("nothing is pinned at first: the compass hides its pin", function()
		local data = Waypoint.fresh()
		local found = foundOnly("CoyoteRange")
		expect.deepEqual(Waypoint.compass(data, found), {})
		expect.equal(Waypoint.mapData(data, found).waypoint, "-")
	end)

	t.test("a found place can be pinned, and feeds the compass and the Map tab", function()
		local data = Waypoint.fresh()
		local found = foundOnly("CoyoteRange")
		expect.truthy(Waypoint.set(data, found, "CoyoteRange"))
		expect.deepEqual(Waypoint.compass(data, found), { objective = coyotes.name, x = coyotes.x, z = coyotes.z })
		local mapData = Waypoint.mapData(data, found)
		expect.equal(mapData.waypoint, coyotes.name)
		expect.equal(#mapData.places, 1)
	end)

	t.test("an unfound or made-up place can't be pinned, and the old pin stays", function()
		local data = Waypoint.fresh()
		local found = foundOnly("CoyoteRange")
		expect.falsy(Waypoint.set(data, found, "Dustwater"))
		expect.falsy(Waypoint.set(data, found, "Atlantis"))
		expect.equal(data.place, nil)
		Waypoint.set(data, found, "CoyoteRange")
		expect.falsy(Waypoint.set(data, found, "Dustwater"))
		expect.equal(data.place, "CoyoteRange")
	end)

	t.test("another found place replaces the pin, and clearing removes it", function()
		local data = Waypoint.fresh()
		local found = foundOnly("CoyoteRange", "Dustwater")
		Waypoint.set(data, found, "CoyoteRange")
		Waypoint.set(data, found, "Dustwater")
		expect.equal(data.place, "Dustwater")
		expect.truthy(Waypoint.clear(data))
		expect.falsy(Waypoint.clear(data))
		expect.deepEqual(Waypoint.compass(data, found), {})
	end)

	t.test("arriving at the pinned place unpins it, standing elsewhere doesn't", function()
		local data = Waypoint.fresh()
		local found = foundOnly("CoyoteRange")
		Waypoint.set(data, found, "CoyoteRange")
		expect.falsy(Waypoint.arrive(data, found, FAR_X, FAR_Z))
		expect.equal(data.place, "CoyoteRange")
		expect.truthy(Waypoint.arrive(data, found, coyotes.x, coyotes.z))
		expect.equal(data.place, nil)
		expect.falsy(Waypoint.arrive(data, found, coyotes.x, coyotes.z))
	end)

	t.test("a saved pin this server can't show is kept, not shown", function()
		local data, fixes = Waypoint.repair({ place = "BootHill" })
		expect.equal(#fixes, 0)
		expect.equal(data.place, "BootHill")
		local found = foundOnly("CoyoteRange")
		expect.deepEqual(Waypoint.compass(data, found), {})
		expect.equal(Waypoint.mapData(data, found).waypoint, "-")
		-- nor is a listed place whose discovery was lost
		expect.deepEqual(Waypoint.compass({ place = "Dustwater" }, found), {})
	end)

	t.test("repair keeps a good save and clears junk", function()
		local kept, none = Waypoint.repair({ place = "Dustwater" })
		expect.deepEqual(kept, { place = "Dustwater" })
		expect.equal(#none, 0)
		for _, junk in { "oops", { place = 7 } } :: { any } do
			local data, fixes = Waypoint.repair(junk)
			expect.deepEqual(data, {})
			expect.equal(#fixes, 1)
		end
		local data, fixes = Waypoint.repair(nil)
		expect.deepEqual(data, {})
		expect.equal(#fixes, 0)
	end)
end
