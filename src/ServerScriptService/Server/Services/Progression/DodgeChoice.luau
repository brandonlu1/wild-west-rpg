--!strict
--[[
	DodgeChoice (server)
	Which move each player's Dodge input does, dash or roll (Movement/Dodge).

	Architecture: progression (server side).
	Flow: UiBridge (Skills.SetDodge) -> DodgeChoice -> Saves; the Player
	attribute Dodge.ATTRIBUTE -> Movement and the HUD
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Dodge = require(ReplicatedStorage.Shared.Movement.Dodge)

local DodgeChoice = {}

DodgeChoice.Needs = { "Saves", "UiBridge" }

local SECTION = "dodge"

local services

-- false, why: not a move, or the save isn't in.
function DodgeChoice.set(player: Player, kind: unknown): (boolean, string?)
	if not Dodge.isKind(kind) then
		return false, "no such move"
	end
	local save = services.Saves.get(player)
	if save == nil then
		return false, "not loaded"
	end
	if save[SECTION].kind ~= kind then
		save[SECTION].kind = kind
		services.Saves.dirty(player)
	end
	player:SetAttribute(Dodge.ATTRIBUTE, kind)
	return true
end

function DodgeChoice.init(registry)
	services = registry
	services.Saves.section(SECTION, function()
		return { kind = Dodge.DEFAULT }
	end)
	services.Saves.onLoaded(function(player, save)
		local kind = save[SECTION].kind
		if not Dodge.isKind(kind) then
			warn(`[DodgeChoice] {player.UserId}'s dodge was {tostring(kind)}; set to {Dodge.DEFAULT}`)
			kind = Dodge.DEFAULT
			save[SECTION].kind = kind
			services.Saves.dirty(player)
		end
		player:SetAttribute(Dodge.ATTRIBUTE, kind)
	end)
	services.UiBridge.on("Skills.SetDodge", function(player, payload)
		return DodgeChoice.set(player, payload.kind)
	end)
end

return DodgeChoice
