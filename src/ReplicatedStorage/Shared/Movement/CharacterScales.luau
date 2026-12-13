--!strict
--[[
	CharacterScales: the per-character multipliers movement and aim obey, number
	attributes on the character. The server's Progression/PlayerBody is their one
	writer (through BodyStats.write, which sets all of them on every refresh), so
	a new source such as gear or a tonic belongs in BodyStats.compute. Read the
	same way on the server and the predicting device, so both sides agree.

	  RunScale       the run's speed (not the walk or the crouch)
	  EnergyScale    the most energy
	  RefillScale    share of the usual energy refill wait and refill time
	  CooldownScale  share of a dash's or roll's usual cooldown
	  SpreadScale    share of the usual shot spread (drawn on the shooter's
	                 device; the server's hip-spread check still bounds it)

	  CharacterScales.get(character, scale)       1 when the attribute is unset
	  CharacterScales.set(character, scale, value)  server only; stores nothing at 1
	  CharacterScales.cooldown(character, move)    move.cooldown scaled, never
	                                              below move.animSeconds, so a
	                                              move can't restart mid-clip
	  CharacterScales.spread(character, degrees)   degrees scaled (as is with no character)
]]

local RunService = game:GetService("RunService")

local CharacterScales = {}

export type Scale = "RunScale" | "EnergyScale" | "RefillScale" | "CooldownScale" | "SpreadScale"

CharacterScales.ALL = table.freeze({ "RunScale", "EnergyScale", "RefillScale", "CooldownScale", "SpreadScale" }) :: { Scale }

function CharacterScales.get(character: Model, scale: Scale): number
	local value = character:GetAttribute(scale)
	return if type(value) == "number" then value else 1
end

function CharacterScales.set(character: Model, scale: Scale, value: number)
	-- a device's own write never replicates, so its prediction would part from the server
	assert(RunService:IsServer(), "CharacterScales.set: server only")
	local stored = if value == 1 then nil else value -- 1 changes nothing
	if character:GetAttribute(scale) ~= stored then
		character:SetAttribute(scale, stored)
	end
end

function CharacterScales.cooldown(character: Model, move: { cooldown: number, animSeconds: number }): number
	return math.max(move.cooldown * CharacterScales.get(character, "CooldownScale"), move.animSeconds)
end

function CharacterScales.spread(character: Model?, degrees: number): number
	return if character then degrees * CharacterScales.get(character, "SpreadScale") else degrees
end

return CharacterScales
