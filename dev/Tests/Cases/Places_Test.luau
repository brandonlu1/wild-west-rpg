-- Tests for ReplicatedStorage.Shared.Tables.Places: the places a player can
-- discover. Each sits where WorldMap says, a visit counts only within reach,
-- and the lookup grid finds exactly what a scan of every place finds.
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

	local function scanIdsAt(x: number, z: number): string
		local ids = {}
		for _, place in Places.list do
			if place.contains(x, z) then
				table.insert(ids, place.id)
			end
		end
		table.sort(ids)
		return table.concat(ids, ",")
	end

	t.test("every place has a unique id, a name and a known kind", function()
		local seen = {}
		for _, place in Places.list do
			expect.truthy(type(place.id) == "string" and #place.id > 0)
			expect.falsy(seen[place.id])
			seen[place.id] = true
			expect.truthy(type(place.name) == "string" and #place.name > 0)
			expect.equal(place.id .. " " .. tostring(KINDS[place.kind]), place.id .. " true")
			expect.equal(Places.byId[place.id], place)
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

	t.test("the Dead Man's Zone's whole border lies inside its bounds", function()
		local zone = WorldMap.DeadMansZone
		local bounds = Places.byId.DeadMansZone.bounds
		local STEPS = 720
		for i = 0, STEPS - 1 do
			local angle = i / STEPS * 2 * math.pi
			-- depth grows in step with distance along a ray, so 1 / depth at one stud is the border
			local depthAtOneStud = WorldMap.deadMansDepth(zone.x + math.cos(angle), zone.z + math.sin(angle))
			local border = 1 / depthAtOneStud
			local x, z = zone.x + border * math.cos(angle), zone.z + border * math.sin(angle)
			expect.truthy(x > bounds.x0 and x < bounds.x1 and z > bounds.z0 and z < bounds.z1)
		end
	end)

	t.test("the grid finds exactly what scanning every place finds", function()
		local half = WorldMap.SIZE / 2
		local STEP = 61 -- not a divisor of the grid cell, so points land all over the cells
		local checked, hits = 0, 0
		for x = WorldMap.CENTRE_X - half, WorldMap.CENTRE_X + half, STEP do
			for z = WorldMap.CENTRE_Z - half, WorldMap.CENTRE_Z + half, STEP do
				local fromGrid, fromScan = idsAt(x, z), scanIdsAt(x, z)
				if fromGrid ~= fromScan then
					error(`at {x}, {z}: grid {fromGrid}, scan {fromScan}`)
				end
				checked += 1
				if fromScan ~= "" then
					hits += 1
				end
			end
		end
		expect.truthy(checked > 10000)
		expect.truthy(hits > 100) -- a positive control: the scan did find places
	end)

	t.test("nothing is found far from every place", function()
		local x, z = WorldMap.fromPlan(5, 1395) -- the south-west corner
		expect.equal(idsAt(x, z), "")
		expect.equal(#Places.near(x + 1e6, z + 1e6), 0) -- off the map entirely
	end)
end
