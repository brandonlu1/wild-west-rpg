--!strict
--[[
	TrainRide.RiderHiding: a player riding the train (Movement.Talk riding,
	set by the server's World/Railway) is on board, not on the platform their
	character waits on: every device stops drawing that character
	(LocalTransparencyModifier) and its name and health, until the ride ends.
	Pieces put on meanwhile hide as they come.

	  RiderHiding.start()   watches every player's characters
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Movement = require(ReplicatedStorage.Shared.Movement)

local RiderHiding = {}

local RIDING = "Riding" -- Movement.Talk's attribute

local function drawn(instance: Instance): boolean
	return instance:IsA("BasePart") or instance:IsA("Decal")
end

local function setHidden(instance: Instance, hidden: boolean)
	(instance :: any).LocalTransparencyModifier = if hidden then 1 else 0
end

local function watchCharacter(character: Model)
	local added: RBXScriptConnection? = nil
	local function apply()
		local hidden = Movement.Talk.isRiding(character)
		for _, d in character:GetDescendants() do
			if drawn(d) then
				setHidden(d, hidden)
			end
		end
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.DisplayDistanceType = if hidden then Enum.HumanoidDisplayDistanceType.None else Enum.HumanoidDisplayDistanceType.Viewer
		end
		if hidden and added == nil then
			added = character.DescendantAdded:Connect(function(d)
				if drawn(d) then
					setHidden(d, true)
				end
			end)
		elseif not hidden and added then
			added:Disconnect()
			added = nil
		end
	end
	character:GetAttributeChangedSignal(RIDING):Connect(apply)
	if Movement.Talk.isRiding(character) then
		apply()
	end
end

local function watchPlayer(player: Player)
	player.CharacterAdded:Connect(watchCharacter)
	if player.Character then
		watchCharacter(player.Character)
	end
end

function RiderHiding.start()
	Players.PlayerAdded:Connect(watchPlayer)
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
end

return RiderHiding
