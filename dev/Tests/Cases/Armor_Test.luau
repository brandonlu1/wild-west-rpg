-- Tests for ReplicatedStorage.Shared.Combat.Armor: armor points turn a
-- share of each blow, HALF points halve it, and it never reaches immunity.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Armor = require(ReplicatedStorage.Shared.Combat.Armor)
	local expect = t.expect

	t.test("no armor lets the whole blow through", function()
		expect.equal(Armor.share(0), 1)
		expect.equal(Armor.taken(25, 0), 25)
	end)

	t.test("HALF points halve a blow", function()
		expect.near(Armor.share(Armor.HALF), 0.5)
		expect.equal(Armor.taken(40, Armor.HALF), 20)
	end)

	t.test("starter gear (3) and starter plus Trail Duster (6) match the table, rounded", function()
		expect.equal(math.round(Armor.taken(100, 3)), 87)
		expect.equal(math.round(Armor.taken(100, 6)), 77)
		expect.equal(math.round(Armor.taken(100, 10)), 67)
	end)

	t.test("more armor always turns more, never all of it", function()
		local last = 1
		for armor = 1, 200 do
			local share = Armor.share(armor)
			expect.truthy(share < last)
			expect.truthy(share > 0)
			last = share
		end
	end)

	t.test("a blow keeps its fractions and armor never takes it to nothing", function()
		expect.equal(Armor.taken(0.4, 0), 0.4)
		expect.near(Armor.taken(7.4, 0), 7.4)
		local tiny = Armor.taken(1, 500)
		expect.truthy(tiny > 0 and tiny < 1)
	end)

	t.test("armor turns blows, not venom or fire", function()
		expect.equal(Armor.taken(40, Armor.HALF, "blow"), 20)
		expect.equal(Armor.taken(40, Armor.HALF), 20)
		expect.equal(Armor.taken(40, Armor.HALF, "venom"), 40)
		expect.equal(Armor.taken(40, Armor.HALF, "fire"), 40)
		expect.throws(function()
			Armor.taken(40, Armor.HALF, "acid" :: any)
		end)
	end)

	t.test("no damage, negative damage, NaN and bad armor are safe", function()
		expect.equal(Armor.taken(0, 5), 0)
		expect.equal(Armor.taken(-10, 5), 0)
		expect.equal(Armor.taken(0 / 0, 5), 0)
		expect.equal(Armor.taken(10, -5), 10)
		expect.equal(Armor.taken(10, 0 / 0), 10)
	end)
end
