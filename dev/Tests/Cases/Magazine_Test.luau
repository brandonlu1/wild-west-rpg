-- Tests for the magazines in ReplicatedStorage.Shared.Movement (Gun for the
-- pistols, LongGun for key 2): shots spend rounds, an empty gun reloads by
-- itself, R reloads only with rounds missing, a finished reload fills the
-- magazine, a swap or a stun cuts a reload short, signatures fire as many
-- shots as are loaded, and a character's pistol is its Sidearm's. Numbers
-- come from Tables.Guns and the clips, so tuning them doesn't break these.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Gun = require(ReplicatedStorage.Shared.Movement.Gun)
	local LongGun = require(ReplicatedStorage.Shared.Movement.LongGun)
	local Config = require(ReplicatedStorage.Shared.Movement.Config)
	local Guns = require(ReplicatedStorage.Shared.Tables.Guns)
	local expect = t.expect

	local P = Guns[Gun.STARTER] -- a character the server hasn't named a pistol for carries the starter
	local SHOT = math.max(Gun.shotInterval(P), Config.Gun.fireSeconds) + 0.01 -- a safe gap between two shots

	-- Runs `fn` with a slower, smaller pistol "TestSlowPistol" in Tables.Guns, then takes it out.
	local SLOW = "TestSlowPistol"
	local function withSlowPistol(fn: (any) -> ())
		local gun = table.clone(P)
		gun.name = "Test Slow Pistol"
		gun.holds = P.holds - 2
		gun.reloadSeconds = P.reloadSeconds * 2
		gun.shotsPerSecond = 1 / (Gun.shotInterval(P) * 2)
		;(Guns :: any)[SLOW] = gun
		local ok, err = pcall(fn, gun)
		;(Guns :: any)[SLOW] = nil
		if not ok then
			error(err, 0)
		end
	end

	local function input()
		return {
			held = false,
			GetState = function(self)
				return self.held
			end,
		}
	end

	local function rigWith(character: Model)
		return {
			character = character,
			fireAction = input(),
			aimAction = input(),
			reloadAction = input(),
			burstAction = input(),
		}
	end

	-- A character with the pistols out and drawn.
	local function pistolRig()
		local character = Instance.new("Model")
		character:SetAttribute("Armed", true)
		return rigWith(character)
	end

	-- A character with `key` out and drawn on key 2.
	local function longRig(key: string)
		local character = Instance.new("Model")
		character:SetAttribute("LongGun", key)
		character:SetAttribute("LongOut", true)
		return rigWith(character)
	end

	-- Presses and lets go of an input at `now`, stepping the gun each time.
	local function tap(rig, inputName: string, now: number, step)
		rig[inputName].held = true
		step(rig, now, false, true)
		rig[inputName].held = false
		step(rig, now, false, true)
	end

	local pistolStep = Gun.step
	local longStep = LongGun.step

	-- Pistols ----------------------------------------------------------------

	t.test("a fresh pistol is full and each shot spends its rounds", function()
		local rig = pistolRig()
		expect.equal(Gun.loaded(rig.character), P.holds)
		tap(rig, "fireAction", 1, pistolStep)
		expect.equal(Gun.firedAt(rig.character), 1)
		expect.equal(Gun.loaded(rig.character), P.holds - Gun.bulletsPerShot())
	end)

	t.test("an empty pistol fires nothing, reloads by itself, then is full", function()
		local rig = pistolRig()
		local now = 1
		for _ = 1, P.holds // Gun.bulletsPerShot() do
			tap(rig, "fireAction", now, pistolStep)
			now += SHOT
		end
		expect.equal(Gun.loaded(rig.character), 0)
		local lastShot = Gun.firedAt(rig.character)
		pistolStep(rig, now, false, true) -- the last shot's clip is done: the reload starts
		expect.truthy(Gun.isReloading(rig.character, now))
		tap(rig, "fireAction", now + 0.1, pistolStep)
		expect.equal(Gun.firedAt(rig.character), lastShot) -- nothing while reloading

		pistolStep(rig, now + P.reloadSeconds, false, true)
		expect.equal(Gun.loaded(rig.character), P.holds)
		expect.falsy(Gun.isReloading(rig.character, now + P.reloadSeconds))
		tap(rig, "fireAction", now + P.reloadSeconds + 0.01, pistolStep)
		expect.equal(Gun.loaded(rig.character), P.holds - Gun.bulletsPerShot())
	end)

	t.test("R reloads only with rounds missing", function()
		local rig = pistolRig()
		tap(rig, "reloadAction", 1, pistolStep)
		expect.falsy(Gun.isReloading(rig.character, 1))
		tap(rig, "fireAction", 2, pistolStep)
		tap(rig, "reloadAction", 2 + SHOT, pistolStep)
		expect.truthy(Gun.isReloading(rig.character, 2 + SHOT))
	end)

	t.test("holstering cuts a reload short with nothing loaded", function()
		local rig = pistolRig()
		tap(rig, "fireAction", 1, pistolStep)
		tap(rig, "reloadAction", 1 + SHOT, pistolStep)
		rig.character:SetAttribute("Armed", false)
		pistolStep(rig, 1 + SHOT + 0.2, true, false)
		expect.equal(rig.character:GetAttribute("ReloadAt"), nil)
		rig.character:SetAttribute("Armed", true)
		pistolStep(rig, 1 + SHOT + P.reloadSeconds + 1, false, true)
		expect.equal(Gun.loaded(rig.character), P.holds - Gun.bulletsPerShot())
	end)

	t.test("a stun blocks firing and reloading and stops a reload under way", function()
		local rig = pistolRig()
		tap(rig, "fireAction", 1, pistolStep)
		tap(rig, "reloadAction", 1 + SHOT, pistolStep)
		rig.character:SetAttribute("Stunned", true)
		pistolStep(rig, 1 + SHOT + 0.1, false, true)
		expect.falsy(Gun.isReloading(rig.character, 1 + SHOT + 0.1))
		local loaded = Gun.loaded(rig.character)
		tap(rig, "fireAction", 1 + 2 * SHOT, pistolStep)
		tap(rig, "reloadAction", 1 + 3 * SHOT, pistolStep)
		expect.equal(Gun.firedAt(rig.character), 1)
		expect.falsy(Gun.isReloading(rig.character, 1 + 3 * SHOT))
		expect.equal(Gun.loaded(rig.character), loaded)

		rig.character:SetAttribute("Stunned", nil)
		tap(rig, "fireAction", 1 + 4 * SHOT, pistolStep)
		expect.equal(Gun.firedAt(rig.character), 1 + 4 * SHOT)
	end)

	t.test("Burst Fire spends a round a shot, as many as are loaded", function()
		local rig = pistolRig()
		local shots = #Config.BurstFire.shotsAt
		rig.character:SetAttribute("Loaded", shots - 1)
		tap(rig, "burstAction", 1, pistolStep)
		expect.equal(Gun.burstAt(rig.character), 1)
		expect.equal(Gun.burstShots(rig.character), shots - 1)
		expect.equal(Gun.loaded(rig.character), 0)

		local empty = pistolRig()
		empty.character:SetAttribute("Loaded", 0)
		empty.character:SetAttribute("Armed", true)
		tap(empty, "burstAction", 1, function(r, now)
			pistolStep(r, now, false, false) -- can't reload either, so it stays empty
		end)
		expect.equal(Gun.burstAt(empty.character), nil)
	end)

	t.test("a character's pistol is its Sidearm's: magazine, reload and rate", function()
		withSlowPistol(function(slow)
			local rig = pistolRig()
			rig.character:SetAttribute("Sidearm", SLOW)
			expect.equal(Gun.of(rig.character), slow)
			expect.equal(Gun.loaded(rig.character), slow.holds)
			expect.near(Gun.reloadClipSpeed(rig.character), Config.Reload.seconds / slow.reloadSeconds)
			expect.near(Gun.shotInterval(slow), 1 / slow.shotsPerSecond)

			tap(rig, "fireAction", 1, pistolStep)
			tap(rig, "fireAction", 1 + SHOT, pistolStep) -- quick enough for the starter, not for this one
			expect.equal(Gun.firedAt(rig.character), 1)
			tap(rig, "fireAction", 1 + Gun.shotInterval(slow), pistolStep)
			expect.equal(Gun.firedAt(rig.character), 1 + Gun.shotInterval(slow))

			rig.character:SetAttribute("Loaded", 0)
			local now = 10
			pistolStep(rig, now, false, true)
			expect.truthy(Gun.isReloading(rig.character, now + P.reloadSeconds)) -- still: this one is slower
			pistolStep(rig, now + slow.reloadSeconds, false, true)
			expect.equal(Gun.loaded(rig.character), slow.holds)
		end)
	end)

	t.test("a Sidearm that isn't a pistol falls back to the starter", function()
		local rig = pistolRig()
		for _, key in { "TrailbossRepeater", "NoSuchGun", 5 } do
			rig.character:SetAttribute("Sidearm", key)
			expect.equal(Gun.of(rig.character), P)
		end
		expect.equal(Gun.spec("MessengerGun"), nil)
		expect.equal(Gun.spec(Gun.STARTER), P)
	end)

	-- Long guns --------------------------------------------------------------

	t.test("a long gun shot spends a round; it reloads by itself when empty", function()
		local rig = longRig("MessengerGun")
		local spec = LongGun.of(rig.character)
		assert(spec, "MessengerGun is a long gun")
		local gap = math.max(spec.shotInterval, spec.fireSeconds) + 0.01
		local now = 1
		for _ = 1, spec.holds do
			tap(rig, "fireAction", now, longStep)
			now += gap
		end
		expect.equal(LongGun.loaded(rig.character), 0)
		longStep(rig, now, false, true)
		expect.truthy(LongGun.isReloading(rig.character, now))
		longStep(rig, now + spec.reloadSeconds, false, true)
		expect.equal(LongGun.loaded(rig.character), spec.holds)
	end)

	t.test("Both Barrels spends both shells, and needs both", function()
		local rig = longRig("MessengerGun")
		local spec = LongGun.of(rig.character)
		assert(spec, "MessengerGun is a long gun")
		tap(rig, "burstAction", 1, longStep)
		expect.equal(LongGun.signatureAt(rig.character), 1)
		expect.equal(LongGun.signatureShotsPaid(rig.character), 1)
		expect.equal(LongGun.loaded(rig.character), spec.holds - spec.signatureRounds)

		local one = longRig("MessengerGun")
		one.character:SetAttribute("LongLoaded", spec.signatureRounds - 1)
		tap(one, "burstAction", 1, function(r, now)
			longStep(r, now, false, false)
		end)
		expect.equal(LongGun.signatureAt(one.character), nil)
	end)

	t.test("Lever Rush fires as many of its shots as are loaded", function()
		local rig = longRig("TrailbossRepeater")
		local spec = LongGun.of(rig.character)
		assert(spec and #spec.signatureShots > 2, "Lever Rush has several shots")
		rig.character:SetAttribute("LongLoaded", 2)
		tap(rig, "burstAction", 1, longStep)
		expect.equal(LongGun.signatureShotsPaid(rig.character), 2)
		expect.equal(LongGun.loaded(rig.character), 0)
	end)

	t.test("putting the long gun away or a stun cuts its reload short", function()
		local rig = longRig("TrailbossRepeater")
		local spec = LongGun.of(rig.character)
		assert(spec, "TrailbossRepeater is a long gun")
		tap(rig, "fireAction", 1, longStep)
		local after = 1 + spec.fireSeconds + 0.01
		tap(rig, "reloadAction", after, longStep)
		expect.truthy(LongGun.isReloading(rig.character, after))
		rig.character:SetAttribute("LongOut", false)
		longStep(rig, after + 0.1, true, false)
		expect.equal(rig.character:GetAttribute("LongReloadAt"), nil)
		expect.equal(LongGun.loaded(rig.character), spec.holds - 1)

		local stunned = longRig("TrailbossRepeater")
		tap(stunned, "fireAction", 1, longStep)
		tap(stunned, "reloadAction", after, longStep)
		stunned.character:SetAttribute("Stunned", true)
		longStep(stunned, after + 0.1, false, true)
		expect.falsy(LongGun.isReloading(stunned.character, after + 0.1))
		tap(stunned, "fireAction", after + 1, longStep)
		expect.equal(LongGun.firedAt(stunned.character), 1)
	end)

	t.test("the reload clip's props run in the clip's own time", function()
		local rig = longRig("TrailbossRepeater")
		local spec = LongGun.of(rig.character)
		assert(spec, "TrailbossRepeater is a long gun")
		rig.character:SetAttribute("LongLoaded", 0)
		longStep(rig, 1, false, true)
		local action, seconds = LongGun.action(rig.character, 1 + spec.reloadSeconds / 2)
		expect.equal(action, "reload")
		expect.near(seconds, spec.reloadSeconds / 2 * spec.reloadClipSpeed)
	end)
end
