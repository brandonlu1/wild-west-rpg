--!strict
--[[
	Energy: the stamina that running, rolls and dashes spend (the HUD's ENERGY
	bar; Config.Energy holds the numbers).

	Runs inside the simulation on the server and the predicting client, like
	Sprint and the horse's RideStamina, so the server decides and a client
	can't claim more. State is attributes on the character:

	  Energy    0..Energy.max(character) (nil = full, as on a fresh character)
	  Winded    true from empty until it is back to Config.Energy.recover
	            (nil after); Sprint won't run while it is set
	  EnergyAt  time() it was last spent; it refills Config.Energy.delay later

	Per character (Movement/CharacterScales): EnergyScale raises the most energy,
	RefillScale shortens the wait and the refill.

	Energy.step(character, now, dt, running) runs once a step (in the saddle
	too, where it only refills). Roll and Dash call canSpend and spend as
	they start.
]]

local CharacterScales = require(script.Parent.CharacterScales)
local Config = require(script.Parent.Config)

local Energy = {}

-- The most energy this character holds (Config.Energy.max times its EnergyScale).
function Energy.max(character: Model): number
	return Config.Energy.max * CharacterScales.get(character, "EnergyScale")
end

function Energy.get(character: Model): number
	local value = character:GetAttribute("Energy")
	return if type(value) == "number" then value else Energy.max(character)
end

function Energy.isWinded(character: Model): boolean
	return character:GetAttribute("Winded") == true
end

function Energy.canSpend(character: Model, cost: number): boolean
	return Energy.get(character) >= cost
end

function Energy.spend(character: Model, cost: number, now: number)
	local left = math.max(0, Energy.get(character) - cost)
	character:SetAttribute("Energy", left)
	character:SetAttribute("EnergyAt", now)
	if left <= 0 and not Energy.isWinded(character) then
		character:SetAttribute("Winded", true)
	end
end

function Energy.step(character: Model, now: number, dt: number, running: boolean)
	local e = Config.Energy
	local max = Energy.max(character)
	local stored = character:GetAttribute("Energy")
	local energy = if type(stored) == "number" then stored else max
	local after = math.min(energy, max) -- the most can drop (a respec)
	if running then
		after = math.max(0, after - e.runDrain * dt)
		character:SetAttribute("EnergyAt", now)
	elseif after < max then
		local refill = CharacterScales.get(character, "RefillScale") -- the wait and the refill both shorten
		local at = character:GetAttribute("EnergyAt")
		if type(at) ~= "number" or now - at >= e.delay * refill then
			after = math.min(max, after + e.regain / refill * dt)
		end
	end
	if after ~= energy then
		character:SetAttribute("Energy", after)
	end

	local winded = Energy.isWinded(character)
	if after <= 0 then
		winded = true
	elseif winded and after >= e.recover then
		winded = false
	end
	if winded ~= Energy.isWinded(character) then
		character:SetAttribute("Winded", winded or nil)
	end
end

return Energy
