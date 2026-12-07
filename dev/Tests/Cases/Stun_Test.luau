-- Tests for a stun on the player's own moves (Shared.Movement Stun, and the
-- moves it blocks): jumping locks while stunned and frees after, the legs
-- stop at once with no coast, and no slide, roll or dash starts. A slow
-- keeps its share of the walk.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Movement = ReplicatedStorage.Shared.Movement
	local Config = require(Movement.Config)
	local Crouch = require(Movement.Crouch)
	local Dash = require(Movement.Dash)
	local Momentum = require(Movement.Momentum)
	local Roll = require(Movement.Roll)
	local Stun = require(Movement.Stun)
	local expect = t.expect

	local JUMPING = Enum.HumanoidStateType.Jumping
	local RUNNING = Enum.HumanoidStateType.Running

	local function input(held: boolean)
		return {
			held = held,
			GetState = function(self)
				return self.held
			end,
		}
	end

	-- A character on the ground, holding forward, moving at `speed`.
	local function rigAt(speed: number)
		local enabled = { [JUMPING] = true }
		local humanoid = {
			MoveDirection = Vector3.new(0, 0, -1),
			WalkSpeed = 16,
			AutoRotate = true,
			GetState = function()
				return RUNNING
			end,
			GetStateEnabled = function(_, state)
				return enabled[state] ~= false
			end,
			SetStateEnabled = function(_, state, on)
				enabled[state] = on
			end,
		}
		local root = {
			AssemblyLinearVelocity = Vector3.new(0, 0, -speed),
			CFrame = CFrame.new(),
		}
		local character = Instance.new("Model")
		character:SetAttribute("Pace", speed)
		return {
			character = character,
			humanoid = humanoid,
			root = root,
			dashAction = input(false),
			rollAction = input(false),
			crouchAction = input(false),
		}
	end

	local function press(rig, name: string)
		rig[name].held = false
		rig[name].held = true
	end

	t.test("a stun locks jumping, and it frees again after", function()
		local rig = rigAt(0)
		expect.falsy(Stun.step(rig))
		expect.truthy(rig.humanoid:GetStateEnabled(JUMPING))
		rig.character:SetAttribute("Stunned", true)
		expect.truthy(Stun.step(rig))
		expect.falsy(rig.humanoid:GetStateEnabled(JUMPING))
		rig.character:SetAttribute("Stunned", nil)
		expect.falsy(Stun.step(rig))
		expect.truthy(rig.humanoid:GetStateEnabled(JUMPING))
	end)

	t.test("a stun stops the legs at once, with no coast", function()
		local held = rigAt(Config.Speed.run)
		held.character:SetAttribute("Stunned", true)
		held.character:SetAttribute("SpeedScale", 0)
		expect.equal(Momentum.step(held, 1 / 60, nil), nil)
		expect.equal(held.character:GetAttribute("Pace"), 0)
		expect.equal(held.humanoid.WalkSpeed, 0)

		local letGo = rigAt(Config.Speed.run)
		letGo.humanoid.MoveDirection = Vector3.zero
		letGo.character:SetAttribute("Stunned", true)
		expect.equal(Momentum.step(letGo, 1 / 60, nil), nil) -- no coast push
		expect.equal(letGo.character:GetAttribute("Coasting"), nil)
	end)

	t.test("a knock still carries a stunned character", function()
		local rig = rigAt(0)
		rig.character:SetAttribute("Stunned", true)
		Momentum.step(rig, 1 / 60, Vector3.new(30, 0, 0))
		expect.truthy((rig.character:GetAttribute("Pace") :: number) > 0)
	end)

	t.test("a slow keeps its share of the walk; a stun keeps none", function()
		local rig = rigAt(0)
		rig.character:SetAttribute("SpeedScale", 0.6)
		expect.near(Momentum.wishSpeed(rig.character), Config.Speed.walk * 0.6)
		rig.character:SetAttribute("SpeedScale", 0)
		expect.equal(Momentum.wishSpeed(rig.character), 0)
	end)

	t.test("no dash, roll or slide starts while stunned", function()
		local rig = rigAt(Config.Speed.run)
		rig.character:SetAttribute("Stunned", true)
		local stunned = Stun.isOn(rig.character)
		press(rig, "dashAction")
		expect.equal(Dash.step(rig, 10, stunned), nil)
		expect.equal(Dash.startedAt(rig.character), nil)
		press(rig, "rollAction")
		expect.equal(Roll.step(rig, 10, stunned, 0), nil)
		expect.equal(Roll.startedAt(rig.character), nil)
		press(rig, "crouchAction")
		local speed, heading = Momentum.travel(rig)
		expect.equal(Crouch.step(rig, 10, false, stunned, speed, heading), nil)
		expect.falsy(Crouch.isSliding(rig.character))
		expect.falsy(Crouch.isCrouched(rig.character))

		-- The same presses without the stun do start them.
		local free = rigAt(Config.Speed.run)
		press(free, "dashAction")
		expect.truthy(Dash.step(free, 10, Stun.isOn(free.character)) ~= nil)
		local roller = rigAt(Config.Speed.run)
		press(roller, "rollAction")
		expect.truthy(Roll.step(roller, 10, Stun.isOn(roller.character), 0) ~= nil)
	end)

	t.test("a stun ends a slide under way", function()
		local rig = rigAt(Config.Speed.run)
		press(rig, "crouchAction")
		local speed, heading = Momentum.travel(rig)
		expect.truthy(Crouch.step(rig, 10, false, false, speed, heading) ~= nil)
		expect.truthy(Crouch.isSliding(rig.character))
		rig.character:SetAttribute("Stunned", true)
		expect.equal(Crouch.step(rig, 10.1, false, Stun.isOn(rig.character), speed, heading), nil)
		expect.falsy(Crouch.isSliding(rig.character))
	end)
end
