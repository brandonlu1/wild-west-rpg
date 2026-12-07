--[[
	PlayerBody (server)
	A player's own body from their level, gear and Body tree
	(Shared/Progression/BodyStats): Humanoid.MaxHealth (health keeps its
	share), the jump's height, and the Body* attributes on the character that
	Shared/Movement and the player's device read for run speed, energy, dash
	and roll cooldowns and shot spread.

	Worked out again on every spawn and save load, and whenever the level,
	the Body ranks (a rank, an undo, a respec) or the gear change. It is the
	only writer of a player's MaxHealth.

	Architecture: Underneath everything (players), beside Inventory and Skills.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterPlayer = game:GetService("StarterPlayer")

local BodyStats = require(ReplicatedStorage.Shared.Progression.BodyStats)

local PlayerBody = {}

PlayerBody.Needs = { "Saves", "Experience", "Skills", "Inventory" }

local HUMANOID_WAIT = 10 -- seconds a fresh character gets to build its Humanoid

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
-- JumpPower gets the power that reaches that height (height grows with power squared).
local function setJump(humanoid: Humanoid, jumpScale: number)
	if humanoid.UseJumpPower then
		local power = StarterPlayer.CharacterJumpPower * math.sqrt(jumpScale)
		if humanoid.JumpPower ~= power then
			humanoid.JumpPower = power
		end
	else
		local height = StarterPlayer.CharacterJumpHeight * jumpScale
		if humanoid.JumpHeight ~= height then
			humanoid.JumpHeight = height
		end
	end
end

local function refresh(player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if character == nil or humanoid == nil then
		return
	end
	local stats = BodyStats.compute(
		services.Experience.level(player) or 1, -- before the save is in: a fresh level 1
		services.Inventory.stats(player).maxHealth,
		function(stat: string): number
			return services.Skills.statBonus(player, stat)
		end
	)
	BodyStats.write(character, stats)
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
	services.Saves.onLoaded(function(player)
		refresh(player)
	end)
	services.Experience.onLevelChanged(function(player)
		refresh(player)
	end)
	services.Skills.onChanged(refresh)
	services.Inventory.onChanged(refresh)
end

function PlayerBody.start()
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
end

return PlayerBody
