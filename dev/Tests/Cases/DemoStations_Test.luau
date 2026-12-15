-- Tests for ReplicatedStorage.Shared.Tables.DemoStations: the demo key's (\)
-- spots. A boss at its map home must stand you past its aggro (it stays
-- asleep until you walk in) and still on its home's flat pad; a den's spot is
-- past the circle its creatures guard. Every den and boss lair has a spot.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Canine = require(ReplicatedStorage.Shared.Monsters.Canine)
	local DemoStations = require(ReplicatedStorage.Shared.Tables.DemoStations)
	local Judge = require(ReplicatedStorage.Shared.Monsters.Judge)
	local Places = require(ReplicatedStorage.Shared.Tables.Places)
	local Scorpion = require(ReplicatedStorage.Shared.Monsters.Scorpion)
	local Snake = require(ReplicatedStorage.Shared.Monsters.Snake)
	local SnakeBoss = require(ReplicatedStorage.Shared.Monsters.SnakeBoss)
	local Tarantula = require(ReplicatedStorage.Shared.Monsters.Tarantula)
	local WorldMap = require(ReplicatedStorage.Shared.Tables.WorldMap)
	local expect = t.expect

	local AGGRO_BY_HOME = {
		Judge = Judge.ARENA.aggro,
		SnakeBoss = SnakeBoss.ARENA.aggro,
	}

	-- How far from its middle each den's creatures still go after a player.
	local REACH_BY_HOME = {
		[Canine.DENS.coyote.home] = Canine.DENS.coyote.leash,
		[Canine.DENS.wolf.home] = Canine.DENS.wolf.leash,
		[Canine.DENS.direWolf.home] = Canine.DENS.direWolf.leash,
		[Scorpion.DEN.home] = Scorpion.DEN.leash,
		[Snake.PIT.home] = Snake.PIT.leash,
		[Tarantula.NEST.home] = Tarantula.NEST.leash,
	}

	-- The station standing at a place's home, matched by where the home is.
	local function stationAt(place: Places.Place)
		for _, station in DemoStations do
			local spot = station.home and WorldMap.Homes[station.home]
			if spot and spot.x == place.x and spot.z == place.z then
				return station
			end
		end
		return nil
	end

	t.test("every station is either off the map or at a map home", function()
		for _, station in DemoStations do
			expect.truthy((station.offset == nil) ~= (station.home == nil))
			if station.home then
				expect.truthy(WorldMap.Homes[station.home] ~= nil)
			end
		end
	end)

	t.test("every den and boss lair has a station at its home", function()
		for _, place in Places.list do
			if place.kind == "den" or place.kind == "boss lair" then
				local station = stationAt(place)
				expect.equal(station and place.id, place.id)
			end
		end
	end)

	t.test("a den's station is named as the Map tab names the den", function()
		for _, place in Places.list do
			local station = place.kind == "den" and stationAt(place)
			if station then
				expect.equal(station.name, place.name)
			end
		end
	end)

	t.test("a boss home station stands past its aggro and on its home's pad", function()
		for _, station in DemoStations do
			local aggro = station.home and AGGRO_BY_HOME[station.home]
			if aggro then
				expect.truthy(station.keep > aggro)
				expect.truthy(station.keep < WorldMap.Homes[station.home :: string].radius)
			end
		end
	end)

	t.test("a den station stands past the circle its creatures guard", function()
		for _, station in DemoStations do
			local reach = station.home and REACH_BY_HOME[station.home]
			if reach then
				expect.truthy(station.keep > reach)
			end
		end
	end)

	t.test("every home station is checked as a boss or as a den", function()
		for _, station in DemoStations do
			if station.home then
				expect.truthy(AGGRO_BY_HOME[station.home] or REACH_BY_HOME[station.home])
			end
		end
	end)

	t.test("the spawn is the last station", function()
		expect.equal(DemoStations[#DemoStations].name, "Spawn")
	end)
end
