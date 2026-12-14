-- Tests for ReplicatedStorage.Shared.Progression.MapView: what the Map page
-- works out before it draws.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local MapView = require(ReplicatedStorage.Shared.Progression.MapView)
	local Places = require(ReplicatedStorage.Shared.Tables.Places)
	local WorldMap = require(ReplicatedStorage.Shared.Tables.WorldMap)
	local expect = t.expect

	local function rounded(...: number): string
		local out = {}
		for _, value in { ... } do
			table.insert(out, string.format("%d", math.floor(value + 0.5)))
		end
		return table.concat(out, " ")
	end

	local function ids(places: { any }): string
		local out = {}
		for _, place in places do
			table.insert(out, place.id)
		end
		return table.concat(out, ",")
	end

	t.test("read gives the found places in map order and the pinned one", function()
		local state, problems = MapView.read({
			places = { { place = "CoyoteRange" }, { place = "Dustwater" } },
			waypoint = "CoyoteRange",
		})
		expect.equal(ids(state.places), "Dustwater,CoyoteRange")
		expect.equal(state.pinned, Places.byId.CoyoteRange)
		expect.equal(#problems, 0)
	end)

	t.test("read reports what it can't use instead of drawing it", function()
		local state, problems = MapView.read({
			places = { { place = "Dustwater" }, { place = "Atlantis" } },
			waypoint = "Hoodoos", -- not found, so it must not show
		})
		expect.equal(ids(state.places), "Dustwater")
		expect.equal(state.pinned, nil)
		expect.equal(#problems, 2)
		local empty, missing = MapView.read(nil)
		expect.equal(#empty.places, 0)
		expect.equal(#missing, 1)
	end)

	t.test("the picture's corners are the territory's", function()
		local half = WorldMap.SIZE / 2
		expect.equal(rounded(MapView.fraction(WorldMap.CENTRE_X - half, WorldMap.CENTRE_Z - half)), "0 0")
		expect.equal(rounded(MapView.fraction(WorldMap.CENTRE_X + half, WorldMap.CENTRE_Z + half)), "1 1")
	end)

	t.test("the window never leaves a picture larger than it", function()
		local view = MapView.view(1000, 400, 200, 0, 1)
		expect.equal(rounded(MapView.project(view, 0, 1)), "0 200")
		-- a picture smaller than the window sits in the middle
		local small = MapView.view(300, 400, 200, 0.9, 0.5)
		expect.equal(rounded(MapView.project(small, 0.5, 0.5)), "200 100")
	end)

	t.test("north is up: headings and bearings turn clockwise from -Z", function()
		expect.equal(MapView.heading(0, -10), "north")
		expect.equal(MapView.heading(10, 0), "east")
		expect.equal(MapView.heading(-10, 10), "south-west")
		expect.equal(rounded(MapView.bearing(-10, 0)), "270")
	end)

	t.test("the scale bar is the shortest round length still easy to read", function()
		local metres, px = MapView.scaleBar(1080)
		expect.equal(metres, 250)
		expect.truthy(px >= 56 and px < 112)
		expect.equal((MapView.scaleBar(10000000)), 50)
		expect.equal((MapView.scaleBar(10)), 2000)
	end)

	t.test("a line is cut to the window", function()
		expect.equal(rounded(MapView.clip(-50, 50, 150, 50, 100, 100)), "0 50 100 50")
		expect.equal(MapView.clip(-50, -5, 150, -5, 100, 100), nil)
	end)

	t.test("dashes stay inside the window and keep their places along the line", function()
		local dashes = MapView.dashes(-25, 50, 75, 50, 10, 10, 100, 100)
		expect.equal(#dashes, 4)
		expect.equal(rounded(dashes[1].x, dashes[1].length), "3 5") -- cut at the edge
		expect.equal(rounded(dashes[2].x, dashes[2].length, dashes[2].angle), "20 10 0")
		expect.equal(#MapView.dashes(5, 5, 5, 5, 10, 10, 100, 100), 0)
	end)

	t.test("a turned label shows only when all of it is inside", function()
		expect.truthy(MapView.rotatedFits(50, 50, 80, 10, 90, 100, 100))
		expect.truthy(not MapView.rotatedFits(95, 50, 80, 10, 0, 100, 100))
		expect.truthy(MapView.rotatedFits(95, 50, 80, 10, 90, 100, 100))
	end)
end
