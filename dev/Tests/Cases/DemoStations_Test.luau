-- Tests for ReplicatedStorage.Shared.Tables.DemoStations: the demo key's (B)
-- spots. A boss at its map home must stand you past its aggro (it stays
-- asleep until you walk in) and still on its home's flat pad.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local DemoStations = require(ReplicatedStorage.Shared.Tables.DemoStations)
	local Judge = require(ReplicatedStorage.Shared.Monsters.Judge)
	local SnakeBoss = require(ReplicatedStorage.Shared.Monsters.SnakeBoss)
	local WorldMap = require(ReplicatedStorage.Shared.Tables.WorldMap)
	local expect = t.expect

	local AGGRO_BY_HOME = {
		Judge = Judge.ARENA.aggro,
		SnakeBoss = SnakeBoss.ARENA.aggro,
	}

	local function named(name: string)
		for _, station in DemoStations do
			if station.name == name then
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

	t.test("the Judge and Old Rattlebarrel are stations at their homes", function()
		expect.equal((named("The Judge") :: any).home, "Judge")
		expect.equal((named("Old Rattlebarrel") :: any).home, "SnakeBoss")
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

	t.test("the spawn is the last station", function()
		expect.equal(DemoStations[#DemoStations].name, "Spawn")
	end)
end
