--[[
	PlayerHitboxes (server)
	Fixed hitboxes on every player's character, so NPC bullets (Gunslingers)
	can hit players (user, 2026-11-30: NPCs that "shoot at me").

	Same boxes as Entities: "Body" (2.6 x 4.2 x 1.6) and "Head" (1.5 cubed),
	invisible, welded to the character's root, in Workspace.PlayerHitboxes.

	Only NPC bullets can hit them. The boxes are in the PlayerHitboxes.GROUP
	collision group, which is set not to collide with "Default", and every
	other raycast in the game (players' own shots, tracers, the camera's wall
	check) uses Default, so it passes straight through: no PvP, and nothing
	else notices them. NPC bullets raycast as PlayerHitboxes.BULLET_GROUP,
	which hits them and everything Default does.

	A hit goes through Projectiles (Projectiles.addHitboxOwner), with the same
	damage falloff and headshot rule as any bullet, and hurts the player
	through DamageChain.hurtPlayer (their armor turns part): Roblox's own
	health bar shows it, and at zero the character dies and respawns as usual.

	To build:
	  [ ] Players as Entities records (EffectsHud feedback, PvP zone rules), at
	      which point these boxes move there
	  [ ] A hurt flash on the victim's screen
]]

local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local PlayerHitboxes = {}

PlayerHitboxes.Needs = { "Projectiles", "DamageChain" }

PlayerHitboxes.GROUP = "PlayerHitbox"
PlayerHitboxes.BULLET_GROUP = "NpcBullet"

local SHAPES = {
	Body = { size = Vector3.new(2.6, 4.2, 1.6), offset = CFrame.new(0, -0.9, 0) },
	Head = { size = Vector3.new(1.5, 1.5, 1.5), offset = CFrame.new(0, 1.65, 0) },
}
local WAIT = 10 -- seconds to wait for a new character's parts

local services -- every other service, by name (set in init)
local folder: Folder
local owners: { [BasePart]: Player } = {}
local boxesOf: { [Model]: { BasePart } } = {}

local function register(name: string)
	if not PhysicsService:IsCollisionGroupRegistered(name) then
		PhysicsService:RegisterCollisionGroup(name)
	end
end

local function clear(character: Model)
	for _, part in boxesOf[character] or {} do
		owners[part] = nil
		part:Destroy()
	end
	boxesOf[character] = nil
end

local function build(player: Player, character: Model)
	local root = character:WaitForChild("HumanoidRootPart", WAIT)
	if root == nil or not root:IsA("BasePart") or player.Character ~= character then
		return
	end
	clear(character)
	local boxes = {}
	for name, shape in SHAPES do
		local part = Instance.new("Part")
		part.Name = name
		part.Size = shape.size
		part.CFrame = root.CFrame * shape.offset
		part.Transparency = 1
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = true
		part.Massless = true
		part.CollisionGroup = PlayerHitboxes.GROUP
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = root
		weld.Part1 = part
		weld.Parent = part
		part.Parent = folder
		owners[part] = player
		table.insert(boxes, part)
	end
	boxesOf[character] = boxes
end

-- The player a box belongs to (with its Humanoid, while alive), and which box.
function PlayerHitboxes.find(part: Instance): (any, string?)
	local player = owners[part :: BasePart]
	local character = player and player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil or humanoid.Health <= 0 then
		return nil, nil
	end
	return { player = player, humanoid = humanoid }, part.Name
end

local function hit(hit: { [string]: any })
	services.DamageChain.hurtPlayer(hit.target.player, hit.damage)
end

-- Every player's character: an NPC bullet flies through the body parts and
-- meets the hitboxes instead.
function PlayerHitboxes.characters(): { Instance }
	local list = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(list, player.Character)
		end
	end
	return list
end

function PlayerHitboxes.init(registry)
	services = registry
	register(PlayerHitboxes.GROUP)
	register(PlayerHitboxes.BULLET_GROUP)
	PhysicsService:CollisionGroupSetCollidable(PlayerHitboxes.GROUP, "Default", false)
	PhysicsService:CollisionGroupSetCollidable(PlayerHitboxes.GROUP, PlayerHitboxes.GROUP, false)
	PhysicsService:CollisionGroupSetCollidable(PlayerHitboxes.GROUP, PlayerHitboxes.BULLET_GROUP, true)
	folder = Instance.new("Folder")
	folder.Name = "PlayerHitboxes"
	folder.Parent = Workspace
end

function PlayerHitboxes.start()
	services.Projectiles.addHitboxOwner({ find = PlayerHitboxes.find, hit = hit })
	local function watch(player: Player)
		player.CharacterAdded:Connect(function(character)
			build(player, character)
		end)
		player.CharacterRemoving:Connect(clear)
		if player.Character then
			task.spawn(build, player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
end

return PlayerHitboxes
