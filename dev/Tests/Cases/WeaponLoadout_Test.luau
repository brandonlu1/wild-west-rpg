-- Tests for the guns a player may fire (WeaponService's Loadout and
-- Cadence): you fire the pistol and long gun you wear, an empty Sidearm
-- slot carries the starter, the rack's long guns are marked loaners, a slot
-- with no gun can't fire, a swap puts the gun away and each gun keeps its
-- own rounds (no skipping a reload), and shots keep each gun's timing.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local ServerScriptService = game:GetService("ServerScriptService")
	local WeaponService = ServerScriptService.Server.Services.Combat.WeaponService
	local Cadence = require(WeaponService.Cadence)
	local Ledger = require(WeaponService.Ledger)
	local Loadout = require(WeaponService.Loadout)
	local Config = require(ReplicatedStorage.Shared.Movement.Config)
	local Gun = require(ReplicatedStorage.Shared.Movement.Gun)
	local LongGun = require(ReplicatedStorage.Shared.Movement.LongGun)
	local Guns = require(ReplicatedStorage.Shared.Tables.Guns)
	local Items = require(ReplicatedStorage.Shared.Tables.Items)
	local expect = t.expect

	local STARTER = Gun.STARTER
	local RIFLE, SHOTGUN = "TrailbossRepeater", "MessengerGun"
	local TEST_GUN, TEST_ITEM = "TestSidearm", "TestSidearmItem"
	local WIDE = 10 -- seconds: far enough apart that no timing rule applies

	-- Runs `fn` with a second pistol in Tables.Guns and an item that fires
	-- it, then takes both out.
	local function withTestPistol(fn: () -> ())
		local gun = table.clone(Guns[STARTER])
		gun.name = "Test Sidearm"
		gun.holds = 4
		gun.reloadSeconds = 2
		;(Guns :: any)[TEST_GUN] = gun
		;(Items :: any)[TEST_ITEM] = {
			name = "Test Sidearm",
			kind = "Gun",
			slot = "Sidearm",
			rarity = "Common",
			gun = TEST_GUN,
			tradeable = false,
		}
		local ok, err = pcall(fn)
		;(Guns :: any)[TEST_GUN] = nil
		;(Items :: any)[TEST_ITEM] = nil
		if not ok then
			error(err, 0)
		end
	end

	local function loadout(sidearm: string, long: string?, loaner: boolean?): Loadout.Loadout
		return { sidearm = sidearm, long = long, loaner = loaner == true }
	end

	-- A character and its book with `sidearm` and `long` put on.
	local function armed(sidearm: string, long: string?)
		local character = Instance.new("Model")
		local book = Loadout.newBook()
		Loadout.apply(character, book, loadout(sidearm, long), 0)
		return character, book
	end

	-- Fires `count` normal shots from `slot`, WIDE apart from `from`; returns how many were taken.
	local function fire(book, slot, count: number, from: number): number
		local taken = 0
		for i = 1, count do
			local now = from + i * WIDE
			if Loadout.take(book, slot, 1, false, now, now) then
				taken += 1
			end
		end
		return taken
	end

	-- Ownership --------------------------------------------------------------

	t.test("every gun item fires a gun its slot can carry", function()
		for key, item in Items do
			if item.kind == "Gun" then
				if item.slot == "Sidearm" then
					assert(Gun.spec(item.gun), `{key}: its gun {item.gun} isn't a pistol in Tables.Guns`)
				elseif item.slot == "LongGun" then
					assert(LongGun.spec(item.gun), `{key}: its gun {item.gun} isn't a long gun in Tables.Guns`)
				else
					error(`{key}: a gun in slot {item.slot}`)
				end
			end
		end
	end)

	t.test("you fire the pistol you wear; an empty slot carries the starter", function()
		withTestPistol(function()
			expect.equal(Loadout.resolve(TEST_ITEM, nil, nil).sidearm, TEST_GUN)
		end)
		expect.equal(Loadout.resolve("Peacekeeper", nil, nil).sidearm, "Peacekeeper")
		for _, worn in { nil, "DrifterHat", RIFLE, "NoSuchItem" } do
			expect.equal(Loadout.resolve(worn, nil, nil).sidearm, STARTER)
		end
	end)

	t.test("you fire the long gun you wear, or none", function()
		local worn = Loadout.resolve(nil, RIFLE, nil)
		expect.equal(worn.long, RIFLE)
		expect.falsy(worn.loaner)
		for _, item in { nil, "Peacekeeper", "DrifterHat", "NoSuchItem" } do
			expect.equal(Loadout.resolve(nil, item, nil).long, nil)
		end
	end)

	t.test("the rack's long gun wins over the worn one and is marked a loaner", function()
		local lent = Loadout.resolve(nil, RIFLE, SHOTGUN)
		expect.equal(lent.long, SHOTGUN)
		expect.truthy(lent.loaner)
		for _, rack in { "Peacekeeper", "NoSuchGun", 7 } do
			local worn = Loadout.resolve(nil, RIFLE, rack)
			expect.equal(worn.long, RIFLE)
			expect.falsy(worn.loaner)
		end

		local character = Instance.new("Model")
		local book = Loadout.newBook()
		Loadout.apply(character, book, lent, 0)
		expect.equal(character:GetAttribute("LongLoaner"), true)
		Loadout.apply(character, book, loadout(STARTER, SHOTGUN), 1)
		expect.equal(character:GetAttribute("LongLoaner"), nil)
	end)

	t.test("a slot with no gun can't fire; the worn ones can", function()
		local character, book = armed(STARTER, nil)
		expect.equal(character:GetAttribute("Sidearm"), STARTER)
		expect.equal(character:GetAttribute("LongGun"), nil)
		expect.falsy(Loadout.take(book, book.long, 1, false, 1, 1))
		expect.falsy(Loadout.take(book, book.long, 1, true, 2, 2))
		expect.truthy(Loadout.take(book, book.pistol, 1, false, 3, 3))
	end)

	-- Swaps ------------------------------------------------------------------

	t.test("a pistol swap puts the pistols away and cuts their reload short", function()
		withTestPistol(function()
			local character, book = armed(STARTER, nil)
			local holds = Guns[STARTER].holds
			expect.equal(fire(book, book.pistol, 2, 0), 2)
			character:SetAttribute("Armed", true)
			character:SetAttribute("ArmedAt", 1)
			character:SetAttribute("Aiming", true)
			character:SetAttribute("ReloadAt", 50)
			local old = Loadout.magazine(book.pistol) :: Ledger.Mag
			Ledger.reloadStarted(old, 50)

			Loadout.apply(character, book, loadout(TEST_GUN, nil), 50.5)
			expect.equal(character:GetAttribute("Sidearm"), TEST_GUN)
			expect.equal(character:GetAttribute("Armed"), false)
			expect.equal(character:GetAttribute("ArmedAt"), nil)
			expect.equal(character:GetAttribute("Aiming"), false)
			expect.equal(character:GetAttribute("ReloadAt"), nil)
			expect.equal(character:GetAttribute("Loaded"), nil) -- new this life: full
			expect.equal(old.rounds, holds - 2) -- cut short: nothing loaded
			expect.equal(old.reloadStart, nil)
		end)
	end)

	t.test("a reload the simulation ended in the swap's frame still fills the old gun", function()
		withTestPistol(function()
			local character, book = armed(STARTER, nil)
			local holds = Guns[STARTER].holds
			expect.equal(fire(book, book.pistol, holds, 0), holds)
			local old = Loadout.magazine(book.pistol) :: Ledger.Mag
			Ledger.reloadStarted(old, 100)
			-- The simulation has already cleared ReloadAt; its deferred follow hasn't run.
			Loadout.apply(character, book, loadout(TEST_GUN, nil), 100 + Guns[STARTER].reloadSeconds)
			expect.equal(old.rounds, holds)
			expect.equal(old.reloadStart, nil)
		end)
	end)

	t.test("each gun keeps its own rounds this life: swapping never skips a reload", function()
		withTestPistol(function()
			local character, book = armed(STARTER, nil)
			local holds = Guns[STARTER].holds
			expect.equal(fire(book, book.pistol, holds, 0), holds)
			expect.equal(fire(book, book.pistol, 1, 100), 0) -- empty

			Loadout.apply(character, book, loadout(TEST_GUN, nil), 200)
			expect.equal(fire(book, book.pistol, 1, 200), 1)
			Loadout.apply(character, book, loadout(STARTER, nil), 300)
			expect.equal(character:GetAttribute("Loaded"), 0)
			expect.equal(fire(book, book.pistol, 1, 300), 0) -- still empty

			Loadout.apply(character, book, loadout(TEST_GUN, nil), 400)
			expect.equal(character:GetAttribute("Loaded"), Guns[TEST_GUN].holds - 1)

			-- A new life (a new book) starts every gun full.
			local _, fresh = armed(STARTER, nil)
			expect.equal(fire(fresh, fresh.pistol, 1, 0), 1)
		end)
	end)

	t.test("a long-gun swap puts it on the back and keeps each gun's shells", function()
		local character, book = armed(STARTER, RIFLE)
		expect.equal(character:GetAttribute("LongGun"), RIFLE)
		expect.equal(fire(book, book.long, 1, 0), 1)
		character:SetAttribute("LongOut", true)
		character:SetAttribute("LongAt", 1)
		character:SetAttribute("LongAiming", true)

		Loadout.apply(character, book, loadout(STARTER, SHOTGUN), 100)
		expect.equal(character:GetAttribute("LongGun"), SHOTGUN)
		expect.equal(character:GetAttribute("LongOut"), false)
		expect.equal(character:GetAttribute("LongAt"), nil)
		expect.equal(character:GetAttribute("LongAiming"), false)
		expect.equal(character:GetAttribute("LongLoaded"), nil)

		Loadout.apply(character, book, loadout(STARTER, RIFLE), 200)
		expect.equal(character:GetAttribute("LongLoaded"), Guns[RIFLE].holds - 1)

		Loadout.apply(character, book, loadout(STARTER, nil), 300)
		expect.equal(character:GetAttribute("LongGun"), nil)
		expect.falsy(Loadout.take(book, book.long, 1, false, 400, 400))
	end)

	t.test("the same guns again change nothing mid-fight", function()
		local character, book = armed(STARTER, RIFLE)
		character:SetAttribute("Armed", true)
		character:SetAttribute("Loaded", 3)
		character:SetAttribute("ReloadAt", 5)
		character:SetAttribute("LongLoaded", 1)
		Loadout.apply(character, book, loadout(STARTER, RIFLE), 5.1)
		expect.equal(character:GetAttribute("Armed"), true)
		expect.equal(character:GetAttribute("Loaded"), 3)
		expect.equal(character:GetAttribute("ReloadAt"), 5)
		expect.equal(character:GetAttribute("LongLoaded"), 1)
	end)

	-- Timing -----------------------------------------------------------------

	t.test("a normal shot waits out its gun's gap, and any shot the player's MIN_GAP", function()
		local _, book = armed(STARTER, RIFLE)
		local gap = Loadout.rules(STARTER).gap
		expect.truthy(gap >= Loadout.MIN_GAP)
		expect.truthy(Loadout.take(book, book.pistol, 1, false, 1, 1))
		expect.falsy(Loadout.take(book, book.pistol, 1, false, 1 + gap - 0.01, 1 + gap - 0.01))
		expect.truthy(Loadout.take(book, book.pistol, 1, false, 1 + gap, 1 + gap))
		-- The other slot too: never two shots closer than MIN_GAP.
		local now = 1 + gap + Loadout.MIN_GAP / 2
		expect.falsy(Loadout.take(book, book.long, 1, false, now, now))
	end)

	t.test("Burst Fire: its shots fit its window, as many as it fires, then the cooldown", function()
		local _, book = armed(STARTER, nil)
		local burst = Config.BurstFire
		local start = 10
		for _, at in burst.shotsAt do
			expect.truthy(Loadout.take(book, book.pistol, 1, true, start + at, start + at))
		end
		local last = start + burst.shotsAt[#burst.shotsAt]
		expect.falsy(Loadout.take(book, book.pistol, 1, true, last + 0.2, last + 0.2)) -- spent
		local after = start + burst.shotsAt[1] + burst.seconds + Cadence.LATE + 0.1
		expect.truthy(after < start + burst.cooldown - Cadence.LATE)
		expect.falsy(Loadout.take(book, book.pistol, 1, true, after, after)) -- cooling down
		local ready = start + burst.shotsAt[1] + burst.cooldown
		expect.truthy(Loadout.take(book, book.pistol, 1, true, ready, ready))
	end)

	t.test("a long gun's signature takes its own clip's shots and cooldown", function()
		local spec = LongGun.spec(RIFLE)
		assert(spec, "the rifle is a long gun")
		local rules = Loadout.rules(RIFLE)
		expect.equal(rules.shots, #spec.signatureShots)
		expect.equal(rules.cooldown, spec.signatureCooldown)
		expect.equal(rules.gap, Guns[RIFLE].minGap)
	end)

	t.test("a refused shot changes nothing", function()
		local _, book = armed(STARTER, nil)
		local mag = Loadout.magazine(book.pistol) :: Ledger.Mag
		mag.rounds = 0
		expect.falsy(Loadout.take(book, book.pistol, 1, true, 1, 1)) -- empty
		expect.equal(book.pistol.cadence.signatureStarted, nil)
		expect.equal(book.lastShot, nil)
		mag.rounds = 1
		expect.truthy(Loadout.take(book, book.pistol, 1, true, 1.2, 1.2))
	end)

	t.test("a shelf keeps each gun's magazine by key", function()
		local shelf: Ledger.Shelf = {}
		local a = Ledger.forGun(shelf, "A", 6, 1)
		a.rounds = 2
		expect.equal(Ledger.forGun(shelf, "A", 6, 1), a)
		expect.equal(Ledger.forGun(shelf, "B", 2, 1).rounds, 2)
	end)
end
