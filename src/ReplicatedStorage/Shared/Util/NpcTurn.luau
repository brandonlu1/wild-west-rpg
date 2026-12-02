--!strict
--[[
	NpcTurn: turns a Humanoid NPC about its vertical axis with an
	AlignOrientation on its root, at a capped rate (radians per second).

	Why not write root.CFrame: under workspace.AuthorityMode = Server, a
	Humanoid whose root CFrame is written stops walking. Measured in play on
	2026-12-02: a coyote walking at 5.5 studs/s went to 0.0 while its root was
	turned 0.002 radians every step, and walked again once that stopped. Every
	monster that turned toward a player each frame stood frozen while its
	legs kept stepping (user 2026-12-02: "the wolves will sometimes run in
	place"). A constraint turns the body through physics instead, so the walk
	carries on.

	Humanoid.MoveDirection reads zero on the server for a MoveTo walk in this
	mode (same test: zero on every sample, walking or not), so `heading` works
	out the way it is going from its walk target and its velocity.

	  NpcTurn.toward(root, want, rate, dt)  turn toward `want` (flat) this frame;
	                                        nil or zero holds the heading
	  NpcTurn.snap(root)                    after a PivotTo or a one-off facing:
	                                        hold the heading it has now
	  NpcTurn.release(root)                 let go (Humanoid.AutoRotate turns it)
	  NpcTurn.heading(humanoid, root)       the flat way it is walking, or zero
]]

local NpcTurn = {}

local RESYNC = 0.6 -- radians: the held heading this far off the body's means it was moved: start from the body

local aligns: { [BasePart]: AlignOrientation } = setmetatable({}, { __mode = "k" }) :: any

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function yawOf(v: Vector3): number
	return math.atan2(-v.X, -v.Z)
end

local function wrap(a: number): number
	return (a + math.pi) % (2 * math.pi) - math.pi
end

local function alignOf(root: BasePart): AlignOrientation
	local align = aligns[root]
	if align and align.Parent == root then
		return align
	end
	local attachment = Instance.new("Attachment")
	attachment.Name = "TurnAttachment"
	attachment.Parent = root
	local made = Instance.new("AlignOrientation")
	made.Name = "Turn"
	made.Mode = Enum.OrientationAlignmentMode.OneAttachment
	made.Attachment0 = attachment
	made.RigidityEnabled = false
	made.MaxTorque = math.huge
	made.MaxAngularVelocity = math.huge
	made.Responsiveness = 200
	made.CFrame = CFrame.Angles(0, yawOf(root.CFrame.LookVector), 0)
	made.Parent = root
	aligns[root] = made
	return made
end

function NpcTurn.toward(root: BasePart, want: Vector3?, rate: number, dt: number)
	local align = alignOf(root)
	local look = flat(root.CFrame.LookVector)
	if look.Magnitude < 1e-3 then
		return
	end
	local actual = yawOf(look)
	local held = yawOf(align.CFrame.LookVector)
	-- Step from the heading it was told last (the body lags it by a frame);
	-- if the body is far from that, or it was let go, start from the body.
	local current = if align.Enabled and math.abs(wrap(held - actual)) < RESYNC then held else actual
	align.Enabled = true
	local target = current
	local w = if want then flat(want) else Vector3.zero
	if w.Magnitude > 1e-3 then
		local diff = wrap(yawOf(w) - current)
		target = current + math.clamp(diff, -rate * dt, rate * dt)
	end
	align.CFrame = CFrame.Angles(0, target, 0)
end

function NpcTurn.snap(root: BasePart)
	local align = alignOf(root)
	align.CFrame = CFrame.Angles(0, yawOf(root.CFrame.LookVector), 0)
end

function NpcTurn.release(root: BasePart)
	local align = aligns[root]
	if align then
		align.Enabled = false
	end
end

function NpcTurn.heading(humanoid: Humanoid, root: BasePart): Vector3
	local toGoal = flat(humanoid.WalkToPoint - root.Position)
	if toGoal.Magnitude > 1.5 then
		return toGoal.Unit
	end
	local velocity = flat(root.AssemblyLinearVelocity)
	if velocity.Magnitude > 1 then
		return velocity.Unit
	end
	return Vector3.zero
end

return NpcTurn
