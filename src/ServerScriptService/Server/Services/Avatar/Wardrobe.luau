--!strict
--[[
	Wardrobe (server)
	Shows each player's worn gear on their own avatar: whatever is in the Hat,
	Top, Pants and Boots slots (a cosmetic over the gear in its slot) that has
	a look (Tables.Items `look` -> Tables.Looks). Shared.Avatar.Dress does the
	fitting and hides the avatar's own hats, hair or shoes under the gear.

	Flow: Inventory -> Wardrobe -> Dress (welded MeshParts in the character)

	When it dresses:
	  - after the avatar's appearance has loaded (which replaces body parts,
	    so anything welded earlier would be lost)
	  - after every inventory change (Dress only rebuilds slots that changed)
	  - when a body part is swapped later (a HumanoidDescription applied
	    mid-life): everything is welded again
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Dress = require(ReplicatedStorage.Shared.Avatar.Dress)

local Wardrobe = {}

Wardrobe.Needs = { "Inventory" }

local services

-- Body parts gear rides on: a new one means the welds went with the old.
local BODY = {
	Head = true,
	LeftFoot = true,
	RightFoot = true,
	LeftLowerLeg = true,
	RightLowerLeg = true,
	LowerTorso = true,
}

local function dress(player: Player, rebuild: boolean?)
	local character = player.Character
	if character == nil then
		return
	end
	Dress.wear(character, services.Inventory.appearance(player), rebuild)
end

local function watchCharacter(player: Player, character: Model)
	local queued: boolean? = nil -- nil: nothing queued; false: hide check; true: weld again
	character.ChildAdded:Connect(function(child)
		local swapped = child:IsA("BasePart") and BODY[child.Name] == true
		-- A new accessory may need hiding under the gear.
		if not swapped and not child:IsA("Accessory") then
			return
		end
		-- Several arrive together: dress once, after they all have.
		local first = queued == nil
		queued = queued == true or swapped
		if first then
			task.defer(function()
				local rebuild = queued == true
				queued = nil
				if player.Character == character then
					dress(player, rebuild)
				end
			end)
		end
	end)
end

local function watchPlayer(player: Player)
	player.CharacterAppearanceLoaded:Connect(function(character)
		if player.Character == character then
			dress(player, true)
		end
	end)
	player.CharacterAdded:Connect(function(character)
		watchCharacter(player, character)
	end)
	if player.Character then
		watchCharacter(player, player.Character)
		dress(player, true)
	end
end

function Wardrobe.init(registry)
	services = registry
end

function Wardrobe.start()
	services.Inventory.onChanged(function(player)
		dress(player)
	end)
	Players.PlayerAdded:Connect(watchPlayer)
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
end

return Wardrobe
