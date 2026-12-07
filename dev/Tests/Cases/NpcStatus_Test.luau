-- Tests for Shared.Util.NpcStatus, how creature AIs obey a stun or slow:
-- the stun's first frame is told apart (to interrupt the move), a stunned
-- creature is held still, the walk speed the AI asks for is scaled without
-- compounding and comes back after, and attack cooldowns stretch.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local NpcStatus = require(ReplicatedStorage.Shared.Util.NpcStatus)
	local expect = t.expect

	-- A Humanoid stand-in that stores WalkSpeed as a float, as Roblox does.
	local function humanoid(walkSpeed: number)
		local stored = 0
		local h = setmetatable({}, {
			__index = function(_, key)
				return if key == "WalkSpeed" then stored else nil
			end,
			__newindex = function(_, key, value)
				assert(key == "WalkSpeed", key)
				stored = (string.unpack("f", string.pack("f", value)))
			end,
		})
		h.WalkSpeed = walkSpeed
		return h :: any
	end

	local function creature()
		return Instance.new("Model"), NpcStatus.new()
	end

	t.test("the stun's first frame is told apart from the rest", function()
		local model, status = creature()
		expect.deepEqual({ NpcStatus.step(status, model, nil, nil) }, { false, false })
		model:SetAttribute("Stunned", true)
		expect.deepEqual({ NpcStatus.step(status, model, nil, nil) }, { true, true })
		expect.deepEqual({ NpcStatus.step(status, model, nil, nil) }, { true, false })
		model:SetAttribute("Stunned", nil)
		expect.deepEqual({ NpcStatus.step(status, model, nil, nil) }, { false, false })
		model:SetAttribute("Stunned", true)
		expect.deepEqual({ NpcStatus.step(status, model, nil, nil) }, { true, true })
	end)

	t.test("a stunned creature is held still: push off, no sideways speed", function()
		local model, status = creature()
		model:SetAttribute("Stunned", true)
		local root = { Anchored = false, AssemblyLinearVelocity = Vector3.new(12, -3, 5) }
		local push = { Enabled = true }
		NpcStatus.step(status, model, root :: any, push :: any)
		expect.falsy(push.Enabled)
		expect.equal(root.AssemblyLinearVelocity, Vector3.new(0, -3, 0))
	end)

	t.test("the walk the AI asks for is scaled, never compounded, and comes back", function()
		local model, status = creature()
		local h = humanoid(16)
		NpcStatus.scaleWalk(status, model, h)
		expect.equal(h.WalkSpeed, 16)

		model:SetAttribute("SpeedScale", 0.6)
		for _ = 1, 5 do
			NpcStatus.scaleWalk(status, model, h) -- frames where the AI writes nothing
		end
		expect.near(h.WalkSpeed, 9.6, 1e-4)

		h.WalkSpeed = 20 -- the AI asks for more
		NpcStatus.scaleWalk(status, model, h)
		expect.near(h.WalkSpeed, 12, 1e-4)

		model:SetAttribute("SpeedScale", 0) -- stunned
		NpcStatus.scaleWalk(status, model, h)
		expect.equal(h.WalkSpeed, 0)

		model:SetAttribute("SpeedScale", nil)
		NpcStatus.scaleWalk(status, model, h)
		expect.equal(h.WalkSpeed, 20)
	end)

	t.test("attack cooldowns stretch while slowed", function()
		local model = creature()
		expect.equal(NpcStatus.cooldown(model, 2), 2)
		model:SetAttribute("SpeedScale", 0.5)
		expect.equal(NpcStatus.cooldown(model, 2), 4)
		model:SetAttribute("SpeedScale", 0) -- a stun stops attacks itself; no division by zero
		expect.equal(NpcStatus.cooldown(model, 2), 2)
	end)
end
