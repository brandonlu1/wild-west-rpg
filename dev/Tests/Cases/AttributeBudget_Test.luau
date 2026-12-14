-- Tests for keeping a player character under the 64 attributes Roblox syncs
-- under server authority: the press edges packed into one number
-- (Shared.Movement.Presses), on/off flags cleared to nil instead of false,
-- the one count and its warning (Shared.Util.AttributeBudget), and a busy
-- life driven through the real movement modules staying under the warning
-- (eased aim weights and a finished knock leave nothing behind).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Movement = ReplicatedStorage.Shared.Movement
	local Animate = require(Movement.Animate)
	local Brand = require(Movement.Brand)
	local CharacterScales = require(Movement.CharacterScales)
	local Config = require(Movement.Config)
	local Crouch = require(Movement.Crouch)
	local Dash = require(Movement.Dash)
	local DoubleJump = require(Movement.DoubleJump)
	local Energy = require(Movement.Energy)
	local Equip = require(Movement.Equip)
	local Facing = require(Movement.Facing)
	local Gun = require(Movement.Gun)
	local Knock = require(Movement.Knock)
	local LongGun = require(Movement.LongGun)
	local Momentum = require(Movement.Momentum)
	local Presses = require(Movement.Presses)
	local Ride = require(Movement.Ride)
	local Roll = require(Movement.Roll)
	local Sprint = require(Movement.Sprint)
	local Stun = require(Movement.Stun)
	local Warp = require(Movement.Warp)
	local AttributeBudget = require(ReplicatedStorage.Shared.Util.AttributeBudget)
	local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
	local expect = t.expect

	local STEP = 1 / 60
	local RUNNING = Enum.HumanoidStateType.Running
	local JUMPING = Enum.HumanoidStateType.Jumping
	local FREEFALL = Enum.HumanoidStateType.Freefall
	local LANDED = Enum.HumanoidStateType.Landed
	local SEATED = Enum.HumanoidStateType.Seated
	local AHEAD = Vector3.new(0, 0, -1)
	local RIFLE = "TrailbossRepeater"
	local BRAND = "DustDevil"

	-- Every on/off flag the simulation writes on a character.
	local FLAGS = {
		"Sprinting",
		"Crouched",
		"Sliding",
		"SlideLock",
		"RollLock",
		"BrandLock",
		"AimLock",
		"Strafe",
		"Armed",
		"LongOut",
		"Aiming",
		"LongAiming",
		"Winded",
		"Coasting",
	}

	local function input()
		return {
			held = false,
			GetState = function(self)
				return self.held
			end,
		}
	end

	-- Plays nothing; enough of an Animator for Animate.step.
	local function animator()
		local tracks = {}
		return {
			GetTrackByAnimationId = function(_, id)
				return tracks[id]
			end,
			LoadAnimation = function(_, animation)
				local track = { IsPlaying = false, WeightTarget = 0, Speed = 1 }
				function track.Play(self, _fade, weight, speed)
					self.IsPlaying, self.WeightTarget, self.Speed = true, weight, speed
				end
				function track.Stop(self)
					self.IsPlaying = false
				end
				function track.AdjustWeight(self, weight)
					self.WeightTarget = weight
				end
				function track.AdjustSpeed(self, speed)
					self.Speed = speed
				end
				tracks[animation.AnimationId] = track
				return track
			end,
		}
	end

	-- A player's character on the ground, standing still, every input let go,
	-- both augments slotted.
	local function newRig()
		local enabled = {}
		local camera = { CFrame = CFrame.new() }
		return {
			player = {
				GetCameraState = function()
					return camera
				end,
			},
			character = Instance.new("Model"),
			humanoid = {
				state = RUNNING,
				MoveDirection = Vector3.zero,
				AutoRotate = true,
				WalkSpeed = 0,
				GetState = function(self)
					return self.state
				end,
				ChangeState = function(self, state)
					self.state = state
				end,
				GetStateEnabled = function(_, state)
					return enabled[state] ~= false
				end,
				SetStateEnabled = function(_, state, on)
					enabled[state] = on
				end,
			},
			root = { CFrame = CFrame.new(), AssemblyLinearVelocity = Vector3.zero },
			animator = animator(),
			jumpAction = input(),
			dodgeAction = input(),
			dodge = "Dash",
			fireAction = input(),
			aimAction = input(),
			sprintAction = input(),
			equipAction = input(),
			equipLongAction = input(),
			crouchAction = input(),
			reloadAction = input(),
			brandAction = input(),
			burstAction = input(),
			doubleJump = true,
			doubleRoll = true,
		}
	end

	local function count(character: Model): number
		return AttributeBudget.counter(character).count
	end

	-- Presses ----------------------------------------------------------------

	t.test("a press counts once, on the step it goes down", function()
		local character = Instance.new("Model")
		local dash = input()
		expect.falsy(Presses.edge(character, "Dodge", dash))
		dash.held = true
		local pressed, held = Presses.edge(character, "Dodge", dash)
		expect.truthy(pressed)
		expect.truthy(held)
		expect.falsy(Presses.edge(character, "Dodge", dash)) -- still down
		dash.held = false
		expect.falsy(Presses.edge(character, "Dodge", dash))
		dash.held = true
		expect.truthy(Presses.edge(character, "Dodge", dash))
	end)

	t.test("every input keeps its own bit: one key's press never counts for another", function()
		local character = Instance.new("Model")
		local fire = input()
		fire.held = true
		-- The pistols and the long gun read the same key, each with its own edge.
		expect.truthy(Presses.edge(character, "Fire", fire))
		expect.truthy(Presses.edge(character, "LongFire", fire))
		expect.falsy(Presses.edge(character, "Fire", fire))

		local inputs = { "Jump", "Dodge", "Crouch", "Brand", "Equip", "EquipLong", "Reload", "Burst", "LongReload", "LongSig" }
		local actions = {}
		for _, name in inputs do
			actions[name] = input()
			actions[name].held = true
			expect.truthy(Presses.edge(character, name, actions[name]))
		end
		actions.Dodge.held = false
		expect.falsy(Presses.edge(character, "Dodge", actions.Dodge))
		for _, name in inputs do
			if name ~= "Dodge" then
				local pressed, held = Presses.edge(character, name, actions[name])
				expect.falsy(pressed)
				expect.truthy(held)
			end
		end
		actions.Dodge.held = true
		expect.truthy(Presses.edge(character, "Dodge", actions.Dodge))
	end)

	t.test("all of them take one attribute, gone once nothing is held", function()
		local character = Instance.new("Model")
		local action = input()
		action.held = true
		for _, name in { "Jump", "Fire", "LongSig" } do
			Presses.edge(character, name, action)
		end
		expect.equal(count(character), 1)
		action.held = false
		for _, name in { "Jump", "Fire", "LongSig" } do
			Presses.edge(character, name, action)
		end
		expect.equal(character:GetAttribute(Presses.ATTRIBUTE), nil)
		expect.equal(count(character), 0)
		expect.falsy(Presses.edge(character, "Dodge", nil)) -- no action: never down, nothing written
		expect.equal(count(character), 0)
	end)

	t.test("an unknown input or a broken attribute fails loudly", function()
		expect.throws(function()
			Presses.edge(Instance.new("Model"), "Sprint" :: any, input())
		end)
		local character = Instance.new("Model")
		character:SetAttribute(Presses.ATTRIBUTE, true)
		expect.throws(function()
			Presses.edge(character, "Dodge", input())
		end)
	end)

	-- Off is nil -------------------------------------------------------------

	local function flagsLeft(character: Model): { string }
		local left = {}
		for _, name in FLAGS do
			if character:GetAttribute(name) ~= nil then
				table.insert(left, name)
			end
		end
		return left
	end

	t.test("sprint, crouch and slide clear their flags when they end", function()
		local r = newRig()
		local c = r.character
		r.sprintAction.held = true
		r.humanoid.MoveDirection = AHEAD
		Sprint.step(r)
		expect.equal(c:GetAttribute("Sprinting"), true)
		r.sprintAction.held = false
		Sprint.step(r)

		-- A slide from a run, held on into a crouch, then let go.
		local speed = Config.Slide.minSpeed + 1
		r.crouchAction.held = true
		Crouch.step(r, 10, false, false, speed, AHEAD)
		expect.truthy(Crouch.isSliding(c))
		expect.equal(c:GetAttribute("SlideLock"), true)
		Crouch.step(r, 10 + Config.Slide.duration, false, false, 0, nil)
		expect.truthy(Crouch.isCrouched(c))
		r.crouchAction.held = false
		Crouch.step(r, 11 + Config.Slide.duration, false, false, 0, nil)
		expect.deepEqual(flagsLeft(c), {})
		expect.equal(c:GetAttribute(Presses.ATTRIBUTE), nil)
	end)

	t.test("a roll, a Brand and facing the camera clear their locks when they end", function()
		local r = newRig()
		local c = r.character
		r.humanoid.MoveDirection = AHEAD
		Roll.step(r, 10, true, false, 0)
		expect.equal(c:GetAttribute("RollLock"), true)
		Roll.step(r, 10 + Config.Roll.duration + 0.01, false, false, 0)

		-- What Brand.start writes (it needs a raycast); the Brand long over.
		c:SetAttribute("Brand", BRAND)
		c:SetAttribute("BrandStart", 0)
		c:SetAttribute("BrandLock", true)
		Brand.step(r, 100, false)

		Facing.step(r, true)
		expect.equal(c:GetAttribute("Strafe"), true)
		Facing.step(r, false)
		expect.deepEqual(flagsLeft(c), {})
		expect.truthy(r.humanoid.AutoRotate)
	end)

	t.test("the pistols and the long gun clear their flags when put away", function()
		local r = newRig()
		local c = r.character
		c:SetAttribute("LongGun", RIFLE)
		local function tap(action, now: number)
			action.held = true
			Equip.step(r, now, false)
			action.held = false
			Equip.step(r, now + STEP, false)
		end
		tap(r.equipAction, 10)
		local drawn = 10 + Config.Equip.drawSeconds + 0.1
		r.aimAction.held = true
		Gun.step(r, drawn, false, true)
		expect.equal(c:GetAttribute("Aiming"), true)
		r.aimAction.held = false
		Gun.step(r, drawn, false, true)
		expect.equal(c:GetAttribute("Aiming"), nil)

		tap(r.equipLongAction, drawn) -- pistols away, then the long gun out
		expect.equal(c:GetAttribute("Armed"), nil)
		local long = LongGun.of(c)
		local ready = drawn + Config.Equip.holsterSeconds + (long :: any).drawSeconds + 0.1
		r.aimAction.held = true
		LongGun.step(r, ready, false, true)
		expect.equal(c:GetAttribute("LongAiming"), true)
		tap(r.equipLongAction, ready + 0.1) -- onto the back
		LongGun.step(r, ready + 0.2, false, false)
		expect.deepEqual(flagsLeft(c), {})
	end)

	t.test("winded and coasting clear when they end", function()
		local r = newRig()
		local c = r.character
		c:SetAttribute("Energy", 0.01)
		Energy.step(c, 10, 1, true)
		expect.equal(c:GetAttribute("Winded"), true)
		Energy.step(c, 10 + Config.Energy.delay + 60, 60, false)
		expect.equal(c:GetAttribute("Winded"), nil)

		-- Letting go at a run coasts, then stops.
		c:SetAttribute("Pace", Config.Speed.run)
		r.root.AssemblyLinearVelocity = AHEAD * Config.Speed.run
		Momentum.step(r, STEP, nil)
		expect.equal(c:GetAttribute("Coasting"), true)
		r.root.AssemblyLinearVelocity = Vector3.zero
		Momentum.step(r, STEP, nil)
		expect.deepEqual(flagsLeft(c), {})
	end)

	-- The count --------------------------------------------------------------

	t.test("the count follows attributes coming and going, not their values", function()
		local model = Instance.new("Model")
		model:SetAttribute("A", 1)
		local counter = AttributeBudget.counter(model)
		expect.equal(counter.count, 1)
		model:SetAttribute("B", true)
		AttributeBudget.changed(counter, model, "B")
		expect.equal(counter.count, 2)
		model:SetAttribute("B", false) -- still there
		AttributeBudget.changed(counter, model, "B")
		AttributeBudget.changed(counter, model, "B") -- a repeated signal changes nothing
		expect.equal(counter.count, 2)
		model:SetAttribute("A", nil)
		AttributeBudget.changed(counter, model, "A")
		expect.equal(counter.count, 1)
		-- A signal arriving after the attribute came and went again counts what is there now.
		model:SetAttribute("C", 1)
		model:SetAttribute("C", nil)
		AttributeBudget.changed(counter, model, "C")
		expect.equal(counter.count, 1)
	end)

	t.test("it reports once near the limit and once past it, per instance", function()
		local model = Instance.new("Model")
		local counter = AttributeBudget.counter(model)
		local reports = {}
		local function add(name: string)
			model:SetAttribute(name, 1)
			local crossing = AttributeBudget.changed(counter, model, name)
			if crossing then
				table.insert(reports, crossing)
			end
		end
		for i = 1, AttributeBudget.WARN_AT - 1 do
			add(`N{i}`)
		end
		expect.deepEqual(reports, {})
		add("Near")
		expect.deepEqual(reports, { "near" })
		model:SetAttribute("Near", nil)
		AttributeBudget.changed(counter, model, "Near")
		add("Near")
		for i = AttributeBudget.WARN_AT + 1, AttributeBudget.LIMIT do
			add(`M{i}`)
		end
		expect.deepEqual(reports, { "near" }) -- 64 still all sync
		add("Over")
		add("MoreOver")
		expect.deepEqual(reports, { "near", "over" })
	end)

	t.test("an instance already past the limit reports that, not just near it", function()
		local model = Instance.new("Model")
		for i = 1, AttributeBudget.LIMIT do
			model:SetAttribute(`N{i}`, 1)
		end
		local counter = AttributeBudget.counter(model)
		model:SetAttribute("Over", 1)
		expect.equal(AttributeBudget.changed(counter, model, "Over"), "over")
		model:SetAttribute("Again", 1)
		expect.equal(AttributeBudget.changed(counter, model, "Again"), nil)
	end)

	-- A busy life ------------------------------------------------------------

	-- One simulation step, as Movement's per-rig step in init writes it (the
	-- push aside, which is no attribute).
	-- TODO: call a shared Movement.step once init's loop body is pulled out
	-- into one; not done here because that re-indents the whole step, which
	-- other tasks edit.
	local function stepAll(r, now: number)
		local c = r.character
		Warp.step(r)
		local stunned = Stun.step(r)
		if r.mount and Ride.isRiding(r) then
			Ride.step(r, STEP)
			Energy.step(c, now, STEP, false)
			DoubleJump.step(r, now, true)
			local firedAt = Gun.firedAt(c)
			local shooting = firedAt ~= nil and now - firedAt < Config.Gun.fireSeconds
			Equip.step(r, now, shooting or Gun.isBursting(c, now) or LongGun.isBusy(c, now) or stunned)
			local ready = Equip.isReady(c, now)
			Gun.step(r, now, not ready, ready)
			local longReady = LongGun.isReady(c, now)
			LongGun.step(r, now, not longReady, longReady)
			Facing.step(r, false)
			Animate.step(r, now, STEP)
			return
		end
		Sprint.step(r)
		local branding = Brand.isActive(c, now)
		local knockVelocity = Knock.step(r, now)
		local knocked = knockVelocity ~= nil
		DoubleJump.step(r, now, branding or knocked or stunned)
		local speed, heading = Momentum.travel(r)
		local busy = Roll.isActive(c, now) or Dash.isActive(c, now) or branding or knocked or stunned
		local slide = Crouch.step(r, now, Sprint.wantsRun(r), busy, speed, heading)
		local sliding = Crouch.isSliding(c)
		local dodged = Presses.edge(c, "Dodge", r.dodgeAction)
		local roll = Roll.step(
			r,
			now,
			dodged and r.dodge == "Roll",
			sliding or Dash.isActive(c, now) or branding or knocked or stunned,
			Momentum.wishSpeed(c)
		)
		local dash = Dash.step(r, now, dodged and r.dodge == "Dash", sliding or Roll.isActive(c, now) or branding or knocked or stunned)
		local brandVelocity = Brand.step(
			r,
			now,
			Roll.isActive(c, now)
				or Dash.isActive(c, now)
				or Gun.isBursting(c, now)
				or LongGun.isSignature(c, now)
				or knocked
		)
		branding = brandVelocity ~= nil
		local carried = brandVelocity or knockVelocity or roll or dash or slide
		local paceFrom = if brandVelocity or knocked then carried * Vector3.new(1, 0, 1) else carried
		Momentum.step(r, STEP, paceFrom)
		local rolling = Roll.isActive(c, now)
		local running = Sprint.isRunning(r)
		local draining = running
			and speed > 4
			and not rolling
			and not Dash.isActive(c, now)
			and not branding
			and not knocked
		Energy.step(c, now, STEP, draining)
		local firedAt = Gun.firedAt(c)
		local shooting = firedAt ~= nil and now - firedAt < Config.Gun.fireSeconds
		Equip.step(r, now, rolling or shooting or Gun.isBursting(c, now) or LongGun.isBusy(c, now) or branding or stunned)
		local ready = Equip.isReady(c, now)
		Gun.step(r, now, rolling or running or branding or not ready, ready and not rolling and not branding)
		local longReady = LongGun.isReady(c, now)
		LongGun.step(r, now, rolling or running or branding or not longReady, longReady and not rolling and not branding)
		Facing.step(
			r,
			(Equip.isArmed(c) or LongGun.isOut(c))
				and not rolling
				and not running
				and not branding
				and (not sliding or Gun.isRaised(c, now) or LongGun.isRaised(c, now))
		)
		local planar = r.root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)
		local strolling = planar.Magnitude > Config.Locomotion.idleBelow
			and Equip.isReady(c, now)
			and not running
			and not rolling
			and not branding
			and not Crouch.isCrouched(c)
			and carried == nil
			and not Gun.isRaised(c, now)
			and not Gun.isReloading(c, now)
			and not Gun.isBursting(c, now)
		Gun.flourish(r, now, strolling)
		Animate.step(r, now, STEP)
	end

	-- Both guns, the Brand and every move in one life, with every Body stat
	-- ranked, a boss's warp and knock, then a stun and a slow on a busy
	-- character with attacks pressed into it, on foot or `mounted` on a
	-- horse. Returns the rig and the most attributes it held at once.
	local function busyLife(mounted: boolean)
		local r = newRig()
		local c = r.character
		local h = r.humanoid
		local now = 10
		local peak = 0
		local function run(seconds: number)
			for _ = 1, math.max(1, math.round(seconds / STEP)) do
				now += STEP
				stepAll(r, now)
				peak = math.max(peak, count(c))
			end
		end
		local function tap(action)
			action.held = true
			run(STEP)
			action.held = false
			run(STEP)
		end
		local function move(direction: Vector3, speed: number)
			h.MoveDirection = direction
			r.root.AssemblyLinearVelocity = direction * speed
		end

		-- What the server writes on spawn.
		Gun.carry(c, Gun.STARTER, nil)
		LongGun.carry(c, RIFLE, nil)
		c:SetAttribute("Brand", BRAND)
		c:SetAttribute("Armor", 5)
		-- A tool in the hands (Services/World/Tools), counted all life long though a drawn gun puts it away.
		c:SetAttribute("Tool", "FieldTonic")
		c:SetAttribute("ToolAt", 0)
		for _, scale in CharacterScales.ALL do
			c:SetAttribute(scale, 0.9)
		end
		run(0.2)

		-- On foot: walk, sprint, roll twice (Double Roll), swap to the dash, slide, crouch, jump twice.
		move(AHEAD, Config.Speed.walk)
		run(0.5)
		r.sprintAction.held = true
		move(AHEAD, Config.Speed.run)
		run(1)
		r.dodge = "Roll"
		tap(r.dodgeAction)
		run(Config.Roll.animSeconds + 0.05)
		tap(r.dodgeAction)
		run(Config.Roll.duration)
		r.dodge = "Dash"
		tap(r.dodgeAction)
		run(Config.Dash.duration + 0.1)
		tap(r.crouchAction)
		run(Config.Slide.duration + 0.1)
		r.sprintAction.held = false
		r.crouchAction.held = true
		run(0.3)
		r.crouchAction.held = false
		h.state = JUMPING
		run(STEP)
		h.state = FREEFALL
		run(0.2)
		tap(r.jumpAction)
		run(0.3)
		h.state = LANDED
		run(STEP)
		h.state = RUNNING

		-- The pistols: draw, aim standing then strafing, fire, Burst Fire, reload, a stroll's gun spin.
		move(Vector3.zero, 0)
		tap(r.equipAction)
		run(Config.Equip.drawSeconds + 0.1)
		r.aimAction.held = true
		run(0.5)
		move(Vector3.new(1, 0, 0), Config.Speed.walk)
		run(0.5)
		tap(r.fireAction)
		run(1)
		r.aimAction.held = false
		run(0.5)
		tap(r.burstAction)
		run(Config.BurstFire.seconds + 0.1)
		tap(r.reloadAction)
		run(Gun.of(c).reloadSeconds + 0.1)
		move(AHEAD, Config.Speed.walk)
		run(Config.Flourish.maxGap + Config.Flourish.seconds)

		-- The long gun: swap, aim, fire, its signature, reload.
		move(Vector3.zero, 0)
		tap(r.equipLongAction)
		local long = LongGun.of(c) :: any
		run(Config.Equip.holsterSeconds + long.drawSeconds + 0.1)
		r.aimAction.held = true
		run(0.5)
		tap(r.fireAction)
		run(long.fireSeconds + 0.1)
		r.aimAction.held = false
		run(0.3)
		tap(r.burstAction)
		run(long.signatureSeconds + 0.1)
		tap(r.reloadAction)
		run(long.reloadSeconds + 0.1)

		-- The Brand, as Brand.start writes it (it needs a raycast), run to its
		-- end, with the charge the server keeps for it (BrandService).
		c:SetAttribute("BrandEarned", 12)
		c:SetAttribute("BrandStart", now)
		c:SetAttribute("BrandSpentAt", 12)
		c:SetAttribute("BrandFloor", 0)
		c:SetAttribute("BrandYaw", 0)
		c:SetAttribute("BrandLock", true)
		run(Brands.seconds(Brands.get(BRAND) :: any) + 0.1)

		-- A boss moves everyone into its hall, then throws them (Knock.give needs time()).
		Warp.give(c, CFrame.new(100, 0, 0))
		run(0.1)
		c:SetAttribute("KnockVel", Vector3.new(30, 0, 0))
		c:SetAttribute("KnockAt", now)
		run(Config.Knock.duration + 0.1)

		-- Pistols out and aiming, running, stunned and slowed, with attacks pressed into the stun.
		tap(r.equipLongAction)
		run(long.holsterSeconds + 0.1)
		tap(r.equipAction)
		run(Config.Equip.drawSeconds + 0.1)
		if mounted then
			-- What the Horses service writes as the rider sits; the dodge key asks for a rear.
			c:SetAttribute("Riding", "Bay Horse")
			c:SetAttribute("RideStamina", 100)
			h.state = SEATED
			r.mount = {
				model = Instance.new("Model"),
				hull = { CFrame = CFrame.new(), AssemblyLinearVelocity = Vector3.zero },
				push = { VectorVelocity = Vector3.zero, Enabled = false },
			}
			tap(r.dodgeAction)
		end
		r.aimAction.held = true
		r.sprintAction.held = true
		move(AHEAD, Config.Speed.run)
		run(0.3)
		c:SetAttribute("Stunned", true)
		c:SetAttribute("SpeedScale", 0.5)
		r.fireAction.held = true
		r.burstAction.held = true
		r.brandAction.held = true
		run(0.5)
		return r, peak
	end

	t.test("the busiest life, stunned at the end on foot or in the saddle, stays under the warning", function()
		for _, mounted in { false, true } do
			local r, peak = busyLife(mounted)
			expect.truthy(peak < AttributeBudget.WARN_AT)
			-- The aim weights have eased back to rest and the knock is long over.
			for _, name in { "Raise", "Stance", "LongRaise", "LongStance", "KnockAt", "KnockVel" } do
				expect.equal(r.character:GetAttribute(name), nil)
			end
		end
	end)
end
