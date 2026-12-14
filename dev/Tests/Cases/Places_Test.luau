-- Tests for ReplicatedStorage.Shared.Tables.Places: the places a player can
-- discover. Each sits where WorldMap says, and a visit counts only within reach.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Places = require(ReplicatedStorage.Shared.Tables.Places)
	local WorldMap = require(ReplicatedStorage.Shared.Tables.WorldMap)
	local expect = t.expect

	local KINDS = { town = true, landmark = true, den = true, ["outlaw camp"] = true, ["boss lair"] = true, ["lawless land"] = true }

	local function idsAt(x: number, z: number): string
		local ids = {}
		for _, place in Places.at(x, z) do
			table.insert(ids, place.id)
		end
		table.sort(ids)
		return table.concat(ids, ",")
	end

	t.test("every place has an id, a name and a known kind", function()
		for _, place in Places.list do
			expect.truthy(type(place.id) == "string" and #place.id > 0)
			expect.truthy(type(place.name) == "string" and #place.name > 0)
			expect.equal(place.id .. " " .. tostring(KINDS[place.kind]), place.id .. " true")
			expect.equal(Places.byId[place.id], place)
		end
	end)

	t.test("every creature a place lists is in NpcTypes", function()
		local NpcTypes = require(ReplicatedStorage.Shared.Tables.NpcTypes)
		for _, place in Places.list do
			for _, id in place.creatures do
				expect.equal(place.id .. " " .. id .. " " .. tostring(NpcTypes[id] ~= nil), place.id .. " " .. id .. " true")
			end
		end
	end)

	t.test("each place's pin is inside it, so walking to the pin arrives", function()
		for _, place in Places.list do
			expect.equal(place.id .. " " .. tostring(place.contains(place.x, place.z)), place.id .. " true")
		end
	end)

	t.test("every monster home is a place, found at its middle", function()
		local homes = 0
		for key, home in WorldMap.Homes do
			homes += 1
			expect.equal(key .. " " .. tostring(#Places.at(home.x, home.z) > 0), key .. " true")
		end
		local homePlaces = 0
		for _, place in Places.list do
			if place.kind == "den" or place.kind == "outlaw camp" or place.kind == "boss lair" then
				homePlaces += 1
			end
		end
		expect.equal(homePlaces, homes)
	end)

	t.test("Dustwater, Hollow Mesa and the Dead Man's Zone are found where WorldMap puts them", function()
		local town = WorldMap.Dustwater
		expect.equal(idsAt((town.x0 + town.x1) / 2, (town.z0 + town.z1) / 2), "Dustwater")
		local mesa = WorldMap.Caves.HollowMesa.mesa
		expect.equal(idsAt(mesa.x, mesa.z), "HollowMesa")
		local zone = WorldMap.DeadMansZone
		expect.equal(idsAt(zone.x, zone.z), "DeadMansZone")
	end)

	t.test("a home counts as visited within its reach and not past it", function()
		local home = WorldMap.Homes.Coyotes
		local reach = home.radius + Places.HOME_REACH
		expect.equal(idsAt(home.x + reach - 1, home.z), "CoyoteRange")
		expect.equal(idsAt(home.x + reach + 1, home.z), "")
	end)

	t.test("Hollow Mesa counts from its foot, not from far off", function()
		local mesa = WorldMap.Caves.HollowMesa.mesa
		local edge = mesa.halfZ + Places.MESA_REACH
		expect.equal(idsAt(mesa.x, mesa.z + edge - 1), "HollowMesa")
		expect.equal(idsAt(mesa.x, mesa.z + edge + 1), "")
	end)

	t.test("Dustwater and the Dead Man's Zone use WorldMap's own tests", function()
		expect.equal(Places.byId.Dustwater.contains, WorldMap.inDustwater)
		expect.equal(Places.byId.DeadMansZone.contains, WorldMap.inDeadMansZone)
	end)

	t.test("no two places overlap, so one step never finds two", function()
		local half = WorldMap.SIZE / 2
		local STEP = 61
		local hits = 0
		for x = WorldMap.CENTRE_X - half, WorldMap.CENTRE_X + half, STEP do
			for z = WorldMap.CENTRE_Z - half, WorldMap.CENTRE_Z + half, STEP do
				local here = Places.at(x, z)
				if #here > 1 then
					error(`at {x}, {z}: {idsAt(x, z)}`)
				end
				hits += #here
			end
		end
		expect.truthy(hits > 100) -- a positive control: the sweep did find places
	end)

	t.test("nothing is found far from every place", function()
		local x, z = WorldMap.fromPlan(5, 1395) -- the south-west corner
		expect.equal(idsAt(x, z), "")
	end)
end
