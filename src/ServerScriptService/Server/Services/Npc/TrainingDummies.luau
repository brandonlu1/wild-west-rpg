--[[
	TrainingDummies (server)
	Three targets standing in front of the spawn, for testing shots and hit
	feedback (user, 2026-11-30). Not part of the architecture diagram: a
	development aid until real NPCs (NpcDirector, NpcRenderer) exist.

	  Training Dummy  1,000,000,000 health (Tables.NpcTypes.TrainingDummy):
	                  it never goes down, so numbers, flashes and knockback can
	                  be tested for as long as you like
	  Straw Bandit    500 health: enough shots empty its bar. Knocked out, it
	                  vanishes for a few seconds and comes back at full health
	  Bounty Target   300 health and the rank "elite", so knocking it out shows
	                  the impact frame, which ordinary enemies never get

	Each is a plain R15 rig built here (so nothing lives in Workspace in the
	place file), registered with Entities for health and hitboxes, playing the
	idle clip. A hit shoves it back a little (Entities knockback, applied by
	DamageChain); it then walks back to its mark.

	To take them out: set SPOTS to {}.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Movement = require(ReplicatedStorage.Shared.Movement)
local NpcTypes = require(ReplicatedStorage.Shared.Tables.NpcTypes)

local TrainingDummies = {}

TrainingDummies.Needs = { "Entities" }

-- Where each stands, from the SpawnLocation: studs to its right and in front.
local SPOTS = {
	{ type = "TrainingDummy", right = -6, ahead = 26, color = Color3.fromRGB(112, 84, 150), knockback = 12 },
	{ type = "StrawBandit", right = 6, ahead = 26, color = Color3.fromRGB(214, 178, 96), knockback = 12, respawn = 3 },
	{ type = "BountyTarget", right = 0, ahead = 34, color = Color3.fromRGB(176, 70, 58), knockback = 12, respawn = 4 },
}
-- A knocked-out target stays in view this long before it vanishes, so the
-- freeze, the flash and the impact frame have a body to play on.
local VANISH_AFTER = 0.25
local WALK_BACK_BEYOND = 0.6 -- studs off its mark before it walks back
local WALK_SPEED = 5

local services -- every other service, by name (set in init)

function TrainingDummies.init(registry)
	services = registry
end

local function spawnFrame(): CFrame
	local spawn = Workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	return if spawn then spawn.CFrame else CFrame.new()
end

-- The ground under a point (the top of whatever is there), or the point's own height.
local function groundAt(point: Vector3): number
	local result = Workspace:Raycast(point + Vector3.new(0, 50, 0), Vector3.new(0, -200, 0))
	return if result then result.Position.Y else point.Y
end

local function setShown(model: Model, original: { [Instance]: number }, shown: boolean)
	for item, transparency in original do
		(item :: any).Transparency = if shown then transparency else 1
	end
end

local function build(spot)
	local npcType = NpcTypes[spot.type]
	local description = Instance.new("HumanoidDescription")
	for _, part in { "HeadColor", "TorsoColor", "LeftArmColor", "RightArmColor", "LeftLegColor", "RightLegColor" } do
		(description :: any)[part] = spot.color
	end
	local model = Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	model.Name = npcType.name

	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None -- EffectsHud draws its own bar
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.BreakJointsOnDeath = false
	humanoid.WalkSpeed = WALK_SPEED

	-- On its mark, feet on the ground, facing the spawn.
	local from = spawnFrame()
	local mark = from:PointToWorldSpace(Vector3.new(spot.right, 0, -spot.ahead))
	local height = groundAt(mark) + humanoid.HipHeight + root.Size.Y / 2
	local home = Vector3.new(mark.X, height, mark.Z)
	local facing = Vector3.new(from.Position.X, height, from.Position.Z)

	local folder = Workspace:FindFirstChild("TestTargets")
	if folder == nil then
		folder = Instance.new("Folder")
		folder.Name = "TestTargets"
		folder.Parent = Workspace
	end
	model.Parent = folder
	model:PivotTo(CFrame.lookAt(home, facing))

	-- What each visible piece looked like, for vanishing and coming back.
	local original: { [Instance]: number } = {}
	for _, item in model:GetDescendants() do
		if (item:IsA("BasePart") or item:IsA("Decal")) and item ~= root then
			original[item] = (item :: any).Transparency
		end
	end

	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = humanoid
	local idle = Instance.new("Animation")
	idle.AnimationId = Movement.Config.Clips.idle
	local track = animator:LoadAnimation(idle)
	track.Priority = Enum.AnimationPriority.Idle
	track.Looped = true
	track:Play()

	local record
	record = services.Entities.add(model, {
		name = npcType.name,
		type = spot.type,
		level = npcType.level,
		rank = npcType.rank,
		maxHealth = npcType.health,
		knockback = spot.knockback,
		onDeath = function(dead)
			-- Knocked out: gone for a moment, then back on its mark at full health.
			services.Entities.setTargetable(dead, false)
			task.wait(VANISH_AFTER)
			setShown(model, original, false)
			task.wait(spot.respawn or 3)
			model:PivotTo(CFrame.lookAt(home, facing))
			root.AssemblyLinearVelocity = Vector3.zero
			services.Entities.restore(dead)
			services.Entities.setTargetable(dead, true)
			setShown(model, original, true)
		end,
	})
	if record == nil then
		model:Destroy()
		return
	end

	-- Shoved off its mark, it walks back.
	task.spawn(function()
		while model.Parent do
			task.wait(0.4)
			local away = (root.Position - home) * Vector3.new(1, 0, 1)
			if record.alive and away.Magnitude > WALK_BACK_BEYOND then
				humanoid:MoveTo(home)
			end
		end
	end)
end

function TrainingDummies.start()
	for _, spot in SPOTS do
		task.spawn(build, spot)
	end
end

return TrainingDummies
