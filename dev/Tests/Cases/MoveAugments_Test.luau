-- Tests for the Quick column's movement augments (Shared.Movement): Double Jump
-- (DoubleJump, a second jump in the air, once per time in the air) and Double
-- Roll (Roll, a second roll within Config.Roll.chainWindow of a roll's clip
-- ending, at the usual cost, then the usual cooldown). Both only while slotted.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Movement = ReplicatedStorage.Shared.Movement
	local Config = require(Movement.Config)
	local DoubleJump = require(Movement.DoubleJump)
	local Energy = require(Movement.Energy)
	local Roll = require(Movement.Roll)
	local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)
	local expect = t.expect

	local JUMPING = Enum.HumanoidStateType.Jumping
	local FREEFALL = Enum.HumanoidStateType.Freefall
	local RUNNING = Enum.HumanoidStateType.Running
	local STEP = 1 / 60

	local function input()
		return {
			held = false,
			GetState = function(self)
				return self.held
			end,
		}
	end

	-- A character standing on the ground, facing ahead. `slotted`: the augments it has.
	local function rig(slotted: { doubleJump: boolean?, doubleRoll: boolean? })
		local humanoid = {
			state = RUNNING,
			jumps = 0, -- ChangeState(Jumping) calls: the air jumps the Humanoid was asked for
			MoveDirection = Vector3.new(0, 0, -1),
			AutoRotate = true,
			GetState = function(self)
				return self.state
			end,
			ChangeState = function(self, state)
				if state == JUMPING then
					self.jumps += 1
				end
				self.state = state
			end,
		}
		return {
			character = Instance.new("Model"),
			humanoid = humanoid,
			root = { CFrame = CFrame.new() },
			jumpAction = input(),
			rollAction = input(),
			doubleJump = slotted.doubleJump == true,
			doubleRoll = slotted.doubleRoll == true,
		}
	end

	-- Steps DoubleJump once at `now` with the jump input `held` and the Humanoid in `state`.
	local function jumpStep(r, now: number, state: EnumItem, held: boolean, blocked: boolean?)
		r.humanoid.state = state
		r.jumpAction.held = held
		DoubleJump.step(r, now, blocked == true)
	end

	-- A jump from the ground: pressed while standing, the Humanoid takes off, let go.
	local function takeOff(r, now: number)
		jumpStep(r, now, RUNNING, true)
		jumpStep(r, now + STEP, JUMPING, true)
		jumpStep(r, now + 2 * STEP, FREEFALL, false)
	end

	t.test("both augment ids are augments in the skill table", function()
		expect.equal(SkillTrees.nodes[DoubleJump.ID].kind, "augment")
		expect.equal(SkillTrees.nodes[Roll.DOUBLE_ROLL_ID].kind, "augment")
	end)

	t.test("the Jump input reuses Roblox's jump keys, no new button", function()
		local jump = Config.Input.actions.Jump
		expect.equal(jump.keyboard, Enum.KeyCode.Space)
		expect.equal(jump.gamepad, Enum.KeyCode.ButtonA)
		expect.equal(jump.buttons, nil)
	end)

	t.test("with Double Jump, a fresh press in the air jumps again", function()
		local r = rig({ doubleJump = true })
		takeOff(r, 1)
		expect.equal(r.humanoid.jumps, 0) -- the takeoff press is the ordinary jump
		jumpStep(r, 1.3, FREEFALL, true)
		expect.equal(r.humanoid.jumps, 1)
		expect.equal(DoubleJump.jumpedAt(r.character), 1.3)
	end)

	t.test("the press that left the ground never counts, whichever step the Humanoid takes off on", function()
		local r = rig({ doubleJump = true })
		jumpStep(r, 1, JUMPING, true) -- the Humanoid already jumped on the press's own step
		jumpStep(r, 1 + STEP, FREEFALL, true) -- still held
		expect.equal(r.humanoid.jumps, 0)
		jumpStep(r, 1.2, FREEFALL, false)
		jumpStep(r, 1.3, FREEFALL, true)
		expect.equal(r.humanoid.jumps, 1)
	end)

	t.test("only once per time in the air, and again after landing", function()
		local r = rig({ doubleJump = true })
		takeOff(r, 1)
		jumpStep(r, 1.3, FREEFALL, true)
		jumpStep(r, 1.4, FREEFALL, false)
		jumpStep(r, 1.5, FREEFALL, true)
		expect.equal(r.humanoid.jumps, 1)

		jumpStep(r, 2, RUNNING, false) -- landed
		takeOff(r, 3)
		jumpStep(r, 3.3, FREEFALL, true)
		expect.equal(r.humanoid.jumps, 2)
	end)

	t.test("holding the button doesn't jump again", function()
		local r = rig({ doubleJump = true })
		takeOff(r, 1)
		for i = 0, 30 do
			jumpStep(r, 1.3 + i * STEP, FREEFALL, true)
		end
		expect.equal(r.humanoid.jumps, 1)
	end)

	t.test("walking off a ledge still gets its one air jump", function()
		local r = rig({ doubleJump = true })
		jumpStep(r, 1, RUNNING, false)
		jumpStep(r, 1.1, FREEFALL, false)
		jumpStep(r, 1.2, FREEFALL, true)
		expect.equal(r.humanoid.jumps, 1)
	end)

	t.test("a stun, knock or Brand blocks it, and a press once free still works", function()
		local r = rig({ doubleJump = true })
		takeOff(r, 1)
		jumpStep(r, 1.3, FREEFALL, true, true)
		expect.equal(r.humanoid.jumps, 0)
		expect.equal(DoubleJump.jumpedAt(r.character), nil)
		jumpStep(r, 1.4, FREEFALL, false)
		jumpStep(r, 1.5, FREEFALL, true)
		expect.equal(r.humanoid.jumps, 1)
	end)

	t.test("a landing between two steps (holding jump bunny-hops) still gives the next hop its air jump", function()
		local r = rig({ doubleJump = true })
		takeOff(r, 1)
		jumpStep(r, 1.3, FREEFALL, true)
		jumpStep(r, 1.3 + STEP, JUMPING, true) -- the air jump's own rise
		jumpStep(r, 1.4, FREEFALL, true)
		jumpStep(r, 2, JUMPING, true) -- held through a landing no step saw
		jumpStep(r, 2.1, FREEFALL, false)
		jumpStep(r, 2.2, FREEFALL, true)
		expect.equal(r.humanoid.jumps, 2)
	end)

	t.test("the air jump's own rise doesn't count as a new takeoff", function()
		local r = rig({ doubleJump = true })
		takeOff(r, 1)
		jumpStep(r, 1.3, FREEFALL, true)
		for i = 1, 6 do
			jumpStep(r, 1.3 + i * STEP, JUMPING, i % 2 == 0) -- presses while it still rises
		end
		expect.equal(r.humanoid.jumps, 1)
	end)

	t.test("a tumble in mid-air doesn't hand out another air jump", function()
		local r = rig({ doubleJump = true })
		takeOff(r, 1)
		jumpStep(r, 1.3, FREEFALL, true)
		jumpStep(r, 1.4, Enum.HumanoidStateType.FallingDown, false)
		jumpStep(r, 1.5, FREEFALL, false)
		jumpStep(r, 1.6, FREEFALL, true)
		expect.equal(r.humanoid.jumps, 1)
	end)

	t.test("in the saddle nothing jumps, and jumping off isn't taken for the air jump", function()
		local r = rig({ doubleJump = true })
		takeOff(r, 1) -- mounted from the air: ready
		jumpStep(r, 1.5, Enum.HumanoidStateType.Seated, false, true)
		jumpStep(r, 5, Enum.HumanoidStateType.Seated, true, true) -- the press that jumps off
		jumpStep(r, 5 + STEP, JUMPING, true)
		expect.equal(r.humanoid.jumps, 0)
		jumpStep(r, 5.2, FREEFALL, false)
		jumpStep(r, 5.3, FREEFALL, true)
		expect.equal(r.humanoid.jumps, 1)
	end)

	t.test("without the augment, nothing happens and nothing is written", function()
		local r = rig({})
		takeOff(r, 1)
		jumpStep(r, 1.3, FREEFALL, true)
		expect.equal(r.humanoid.jumps, 0)
		expect.equal(next(r.character:GetAttributes()), nil)
	end)

	-- Presses roll at `now` (let go, then down) and returns whether a roll started then.
	local function rollAt(r, now: number): boolean
		r.rollAction.held = false
		Roll.step(r, now, false, 0)
		r.rollAction.held = true
		Roll.step(r, now, false, 0)
		return Roll.startedAt(r.character) == now
	end

	local R = Config.Roll
	local EPS = 0.01 -- presses land this far past a boundary (sums of times aren't exact)
	local clipEnd = R.animSeconds + EPS -- just after a roll's clip ends

	t.test("with Double Roll, a second roll starts as the first's clip ends, cooldown or not", function()
		local r = rig({ doubleRoll = true })
		expect.truthy(rollAt(r, 10))
		expect.truthy(clipEnd < Roll.cooldown(r.character)) -- still cooling down
		expect.truthy(rollAt(r, 10 + clipEnd))
	end)

	t.test("it costs the usual energy, and doesn't start without it", function()
		local r = rig({ doubleRoll = true })
		rollAt(r, 10)
		rollAt(r, 10 + clipEnd)
		expect.equal(Energy.get(r.character), Config.Energy.max - 2 * Config.Energy.roll)

		local tired = rig({ doubleRoll = true })
		rollAt(tired, 10)
		tired.character:SetAttribute("Energy", Config.Energy.roll - 1)
		expect.falsy(rollAt(tired, 10 + clipEnd))
	end)

	t.test("not while the first roll's clip still plays", function()
		local r = rig({ doubleRoll = true })
		rollAt(r, 10)
		expect.falsy(rollAt(r, 10 + R.animSeconds - 0.05))
	end)

	t.test("not after the window, while the cooldown still runs", function()
		local r = rig({ doubleRoll = true })
		r.character:SetAttribute("CooldownScale", 2) -- a cooldown longer than the window
		rollAt(r, 10)
		expect.falsy(rollAt(r, 10 + R.animSeconds + R.chainWindow + 0.05))
	end)

	t.test("only one: the cooldown runs from the second roll's start", function()
		local r = rig({ doubleRoll = true })
		rollAt(r, 10)
		rollAt(r, 10 + clipEnd)
		local second = 10 + clipEnd
		expect.falsy(rollAt(r, second + clipEnd))
		expect.truthy(rollAt(r, second + Roll.cooldown(r.character) + EPS))
	end)

	t.test("a roll the cooldown allows is an ordinary one and can be chained", function()
		local r = rig({ doubleRoll = true })
		rollAt(r, 10)
		rollAt(r, 10 + clipEnd) -- the second
		local third = 10 + clipEnd + Roll.cooldown(r.character) + EPS
		expect.truthy(rollAt(r, third))
		expect.truthy(rollAt(r, third + clipEnd))
	end)

	t.test("without the augment, the cooldown rules as before", function()
		local r = rig({})
		rollAt(r, 10)
		expect.falsy(rollAt(r, 10 + clipEnd))
		expect.truthy(rollAt(r, 10 + Roll.cooldown(r.character) + EPS))
	end)

	t.test("the second roll needs the ground like any roll", function()
		local r = rig({ doubleRoll = true })
		rollAt(r, 10)
		r.humanoid.state = FREEFALL
		expect.falsy(rollAt(r, 10 + clipEnd))
	end)
end
