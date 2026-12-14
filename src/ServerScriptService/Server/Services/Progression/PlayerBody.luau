--[[
	PlayerBody (server)
	What a player's level, worn gear and Body stats (the Skills tab's stats) do to their character
	(Shared/Progression/BodyStats):
	  Humanoid.MaxHealth  base + gear + level + Toughness (health keeps its share)
	  jump height         the place's StarterPlayer jump times the Jump ranks
	  Armor attribute     the gear's armor; the DamageChain armor step reads it
	  the movement and aim scales (Shared/Movement/CharacterScales) that
	  movement and the player's device read

	Worked out again on every spawn and save load, and whenever the level, the
	Body ranks (a rank, an undo, a respec) or the worn gear change. It is the
	only writer of a player's MaxHealth and Armor.

	Architecture: Underneath everything (players), beside Inventory and Skills.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterPlayer = game:GetService("StarterPlayer")

local BodyStats = require(ReplicatedStorage.Shared.Progression.BodyStats)
local Levels = require(ReplicatedStorage.Shared.Progression.Levels)

local PlayerBody = {}

PlayerBody.Needs = { "Saves", "Experience", "Skills", "Inventory" }

local HUMANOID_WAIT = 10 -- seconds a fresh character gets to build its Humanoid
local START_LEVEL = Levels.fresh().level -- a player whose save isn't in yet

local services

local function setMaxHealth(humanoid: Humanoid, maxHealth: number)
	if humanoid.MaxHealth == maxHealth then
		return
	end
	local share = if humanoid.MaxHealth > 0 then humanoid.Health / humanoid.MaxHealth else 1
	humanoid.MaxHealth = maxHealth
	if humanoid.Health > 0 then
		humanoid.Health = math.clamp(share * maxHealth, 1, maxHealth)
	end
end

-- Jump ranks raise the jump's height from the place's own setting; a place on
-- JumpPower gets the power that reaches it (height grows with power squared).
local function setJump(humanoid: Humanoid, jumpScale: number)
	if humanoid.UseJumpPower then
		humanoid.JumpPower = StarterPlayer.CharacterJumpPower * math.sqrt(jumpScale)
	else
		humanoid.JumpHeight = StarterPlayer.CharacterJumpHeight * jumpScale
	end
end

local function refresh(player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if character == nil or humanoid == nil then
		return
	end
	local gear = services.Inventory.stats(player)
	local stats = BodyStats.compute(services.Experience.level(player) or START_LEVEL, gear.maxHealth, function(stat: string): number
		return services.Skills.statBonus(player, stat)
	end)
	BodyStats.write(character, stats)
	character:SetAttribute("Armor", gear.armor)
	setMaxHealth(humanoid, stats.maxHealth)
	setJump(humanoid, stats.jumpScale)
end

local function watch(player: Player)
	player.CharacterAdded:Connect(function(character)
		if character:WaitForChild("Humanoid", HUMANOID_WAIT) == nil then
			warn(`[PlayerBody] {player.Name}'s character has no Humanoid after {HUMANOID_WAIT} s; body not applied`)
			return
		end
		refresh(player)
	end)
	if player.Character then
		task.spawn(refresh, player)
	end
end

function PlayerBody.init(registry)
	services = registry
	-- After Experience's and Skills' load hooks (both register in init, before this one).
	-- Inventory registers its hook in start, so the gear arrives through Inventory.onChanged.
	services.Saves.onLoaded(refresh)
	services.Experience.onLevelChanged(refresh)
	services.Skills.onChanged(refresh)
	services.Inventory.onChanged(function(player: Player, gear: boolean)
		if gear then -- only worn gear changes the body; bag moves don't
			refresh(player)
		end
	end)
end

function PlayerBody.start()
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
end

return PlayerBody
