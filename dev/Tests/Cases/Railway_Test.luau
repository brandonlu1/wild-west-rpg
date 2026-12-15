-- Tests for ReplicatedStorage.Shared.Railway: timetable, motion and fares.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Railway = require(ReplicatedStorage.Shared.Railway)
	local Data = require(ReplicatedStorage.Shared.Tables.Railway)
	local expect = t.expect

	local east = Railway.route("DustwaterRelay") :: any
	local west = Railway.route("RelayDustwater") :: any

	t.test("every route runs both ways between real stations", function()
		expect.truthy(east)
		expect.truthy(west)
		for _, r in Data.ROUTES do
			expect.truthy(Railway.route(r.to .. r.from))
			expect.truthy(r.skip > r.ticket)
		end
	end)

	t.test("a rider always gets BOARD_MIN on board, on the timetable", function()
		for _, now in { 0, 1, 15.9, 16, 29.99, 1000.5 } do
			local leaves = Railway.leavesAt(now)
			expect.truthy(leaves - now >= Data.BOARD_MIN)
			expect.truthy(leaves - now < Data.BOARD_MIN + Data.EVERY)
			expect.equal(leaves % Data.EVERY, 0)
		end
	end)

	t.test("the train starts and ends at its stations, smoothly", function()
		local ride = Railway.rideSeconds(east)
		expect.equal(Railway.trainX(east, -5), Data.STATIONS.Dustwater.trainX)
		expect.equal(Railway.trainX(east, ride + 5), Data.STATIONS.Relay.trainX)
		local last = -1
		for i = 0, 100 do
			local share = Railway.travelled(east, ride * i / 100)
			expect.truthy(share >= last)
			last = share
		end
		-- slow at the ends, fast in the middle
		local step = ride / 100
		local startGain = Railway.travelled(east, step)
		local middleGain = Railway.travelled(east, ride / 2 + step) - Railway.travelled(east, ride / 2)
		expect.truthy(middleGain > startGain * 10)
		-- westbound runs the other way along the same line
		expect.truthy(Railway.trainX(west, ride / 2) < Data.STATIONS.Relay.trainX)
		expect.truthy(math.abs(Railway.trainX(west, ride / 2) - Railway.trainX(east, ride / 2)) < 0.01)
	end)

	t.test("skipping the rest costs the share still ahead", function()
		local ride = Railway.rideSeconds(east)
		local leaves = 300
		expect.equal(Railway.skipRestPrice(east, leaves, leaves - 10), east.skip)
		expect.equal(Railway.skipRestPrice(east, leaves, leaves), east.skip)
		expect.equal(Railway.skipRestPrice(east, leaves, leaves + ride / 2), math.ceil(east.skip / 2))
		expect.equal(Railway.skipRestPrice(east, leaves, leaves + ride - 0.01), Data.SKIP_REST_MIN)
		expect.equal(Railway.skipRestPrice(east, leaves, leaves + ride + 50), Data.SKIP_REST_MIN)
	end)

	t.test("the ticket window lists the station's departures", function()
		local view = Railway.view("Dustwater", 100, 40)
		expect.equal(view.station, "Dustwater")
		expect.equal(view.dollars, 40)
		expect.equal(#view.departures, 1)
		local row = view.departures[1]
		expect.equal(row.route, "DustwaterRelay")
		expect.equal(row.toName, "Relay Halt")
		expect.equal(row.leavesAt, Railway.leavesAt(100))
		expect.deepEqual(Railway.stops(east), { "Dustwater", "Relay" })
		expect.deepEqual(Railway.stops(west), { "Relay", "Dustwater" })
	end)
end
