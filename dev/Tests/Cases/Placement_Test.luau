-- Tests for the placed tools (T46): Shared.Tools.Placement against the camp
-- kit's and bear trap's clips, the trap's numbers against Tables.NpcTypes,
-- and the town boundary camps must stay out of.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local NpcTypes = require(ReplicatedStorage.Shared.Tables.NpcTypes)
	local Placement = require(ReplicatedStorage.Shared.Tools.Placement)
	local Rules = require(ReplicatedStorage.Shared.Tools.Rules)
	local TestKit = require(ReplicatedStorage.Shared.Tables.TestKit)
	local ToolTable = require(ReplicatedStorage.Shared.Tables.Tools)
	local TownGrid = require(ReplicatedStorage.Shared.Tables.TownGrid)
	local WorldMap = require(ReplicatedStorage.Shared.Tables.WorldMap)
	local expect = t.expect

	local UP = Vector3.new(0, 1, 0)

	-- Flat ground at height `y`: met by any ray that goes down through it.
	local function flat(y: number, normal: Vector3?, firm: boolean?)
		return function(from: Vector3, reach: Vector3)
			if from.Y < y or from.Y + reach.Y > y then
				return nil
			end
			return { position = Vector3.new(from.X, y, from.Z), normal = normal or UP, firm = firm ~= false }
		end
	end

	local function near(actual: Vector3, wanted: Vector3)
		expect.near((actual - wanted).Magnitude, 0, 1e-4)
	end

	local function clipOf(key: string)
		return (TestKit.clips :: any)[ToolTable[key].useClip]
	end

	t.test("each clip leaves its pieces on the ground, in order, ahead and within reach", function()
		local wanted = { CampKit = { "bedroll_open", "campfire" }, BearTrap = { "beartrap" } }
		for key, props in wanted do
			local pieces = Placement.pieces(clipOf(key))
			local names = {}
			local last = 0
			for i, piece in pieces do
				names[i] = piece.prop
				expect.truthy(TestKit.props[piece.prop])
				expect.truthy(piece.at > last and piece.at < Rules.useSeconds(key))
				expect.truthy(piece.z < 0) -- ahead of the player
				expect.truthy(Vector3.new(piece.x, 0, piece.z).Magnitude < Placement.REACH)
				expect.truthy(piece.lift >= -0.01 and piece.lift < 0.5) -- on the ground, not in or over it
				last = piece.at
			end
			expect.deepEqual(names, props)
		end
	end)

	t.test("the spot is the ground under the player, facing where they face", function()
		local anchor = Placement.anchor(flat(2), Vector3.new(10, 5, -4), Vector3.new(1, 0.4, 0), 3)
		near(anchor.Position, Vector3.new(10, 2, -4))
		near(anchor.LookVector, Vector3.new(1, 0, 0))
		near(Placement.anchor(flat(2), Vector3.new(0, 5, 0), UP, 3).LookVector, Vector3.new(0, 0, -1))
	end)

	t.test("no spot in the air, on a slope, on water or on something loose", function()
		local root = Vector3.new(0, 5, 0)
		local look = Vector3.new(0, 0, -1)
		expect.equal(Placement.anchor(flat(-20), root, look, 3), nil) -- jumping or falling
		expect.equal(Placement.anchor(flat(2, Vector3.new(1, 1, 0).Unit), root, look, 3), nil)
		expect.equal(Placement.anchor(flat(2, UP, false), root, look, 3), nil)
	end)

	t.test("each piece goes where the clip puts it, on its own patch of ground", function()
		local anchor = CFrame.lookAt(Vector3.new(100, 2, 50), Vector3.new(101, 2, 50)) -- facing +X
		local pieces = Placement.pieces(clipOf("CampKit"))
		local frames = Placement.frames(flat(2), anchor, pieces)
		for i, piece in pieces do
			-- facing +X, the player's right is +Z
			near(frames[i].Position, Vector3.new(100 - piece.z, 2 + piece.lift, 50 + piece.x))
		end
		local function gapAhead(from: Vector3, reach: Vector3)
			return if from.X > 101 then nil else flat(2)(from, reach)
		end
		expect.equal(Placement.frames(gapAhead, anchor, pieces), nil)
	end)

	t.test("nothing is set down in or beyond a wall", function()
		local anchor = CFrame.lookAt(Vector3.new(0, 2, 0), Vector3.new(1, 2, 0)) -- facing +X
		local pieces = Placement.pieces(clipOf("CampKit"))
		-- A wall across the way at `x`, met by level rays only: a ground ray starts inside it.
		local function walled(x: number)
			return function(from: Vector3, reach: Vector3)
				if reach.Y == 0 and from.X < x and from.X + reach.X >= x then
					return { position = Vector3.new(x, from.Y, from.Z), normal = Vector3.new(-1, 0, 0), firm = true }
				end
				return flat(2)(from, reach)
			end
		end
		expect.equal(Placement.frames(walled(1), anchor, pieces), nil) -- between
		expect.equal(Placement.frames(walled(4), anchor, pieces), nil) -- through the bedroll's far half
		expect.truthy(Placement.frames(walled(8), anchor, pieces))
	end)

	t.test("the player must still be at the spot to finish setting down", function()
		local anchor = CFrame.new(0, 0, 0)
		expect.truthy(Placement.inReach(anchor, Vector3.new(Placement.REACH - 0.1, 30, 0)))
		expect.falsy(Placement.inReach(anchor, Vector3.new(0, 3, Placement.REACH + 0.1)))
	end)

	t.test("a creature steps in when its footprint is over the trap", function()
		local trap = Vector3.new(0, 0, 0)
		local size = Vector3.new(2, 2, 4) -- a coyote-sized root
		local hip = 1
		local standing = size.Y / 2 + hip
		local radius = 1.5
		local function steps(x: number, y: number): boolean
			return Placement.steppedIn(trap, radius, Vector3.new(x, y, 0), size, hip)
		end
		expect.truthy(steps(0, standing))
		expect.truthy(steps(radius + 0.9, standing)) -- its edge is over the plate
		expect.falsy(steps(radius + 1.1, standing))
		expect.falsy(steps(0, standing + 4)) -- leaping over
		expect.falsy(steps(0, standing - 6)) -- under the floor the trap is on
	end)

	t.test("every creature rank has a catch, and a boss is only slowed", function()
		local trap = ToolTable.BearTrap.trap
		expect.truthy(trap.limit >= 1 and trap.radius > 0)
		for _, row in NpcTypes do
			local catch = trap.catch[row.rank]
			expect.truthy(catch and catch.slow > 0)
		end
		expect.truthy(trap.catch.mob.hold > trap.catch.elite.hold)
		expect.equal(trap.catch.boss.hold, nil)
	end)

	t.test("the spawn is in town; no monster home is", function()
		expect.truthy(TownGrid.inTown(Vector3.new(0, 0, 0)))
		for _, home in WorldMap.Homes do
			expect.falsy(TownGrid.inTown(Vector3.new(home.x, 0, home.z)))
		end
	end)
end
