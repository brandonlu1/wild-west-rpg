--!strict
--[[
	NpcHull: the invisible body the server moves for a creature or boss. Devices
	draw the real look on top of it (each renderer finds it by its tag).

	  NpcHull.build(spec) -> { model, root, head, humanoid }
	    spec.name       the model's name
	    spec.size       the root's size (the creature's hull)
	    spec.barHeight  studs above the root for the Head, which the health bar
	                    and the damage numbers anchor to
	    spec.hipHeight  the Humanoid's hip height
	    spec.walkSpeed  its first walk speed

	The root collides and isn't anchored. The caller sets attributes, changes the
	root if it must (anchored, no collision) and parents the model.
]]

local NpcHull = {}

export type Spec = {
	name: string,
	size: Vector3,
	barHeight: number,
	hipHeight: number,
	walkSpeed: number,
}

export type Hull = {
	model: Model,
	root: Part,
	head: Part,
	humanoid: Humanoid,
}

local HEAD_SIZE = Vector3.new(0.5, 0.5, 0.5)

function NpcHull.build(spec: Spec): Hull
	local model = Instance.new("Model")
	model.Name = spec.name

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = spec.size
	root.Transparency = 1
	root.CanCollide = true
	root.CanQuery = false
	root.CanTouch = false
	root.Parent = model
	model.PrimaryPart = root

	-- Feel.HealthBars and the damage numbers look for a part named "Head".
	local head = Instance.new("Part")
	head.Name = "Head"
	head.Size = HEAD_SIZE
	head.Transparency = 1
	head.CanCollide = false
	head.CanQuery = false
	head.CanTouch = false
	head.Massless = true
	head.CFrame = root.CFrame * CFrame.new(0, spec.barHeight, 0)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = head
	weld.Parent = head
	head.Parent = model

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.HipHeight = spec.hipHeight
	humanoid.AutoRotate = false
	humanoid.RequiresNeck = false
	humanoid.BreakJointsOnDeath = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.WalkSpeed = spec.walkSpeed
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Swimming, false)
	humanoid.Parent = model

	return { model = model, root = root, head = head, humanoid = humanoid }
end

return NpcHull
