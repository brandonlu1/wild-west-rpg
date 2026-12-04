--!strict
--[[
	Energy: the stamina that running, rolls and dashes spend (the HUD's ENERGY
	bar; Config.Energy holds the numbers).

	Runs inside the simulation on the server and the predicting client, like
	Sprint and the horse's RideStamina, so the server decides and a client
	can't claim more. State is attributes on the character:

	  Energy    0..Config.Energy.max (nil = full, as on a fresh character)
	  Winded    true from empty until it is back to Config.Energy.recover;
	            Sprint won't run while it is set
	  EnergyAt  time() it was last spent; it refills Config.Energy.delay later

	Energy.step(character, now, dt, running) runs once a step (in the saddle
	too, where it only refills). Roll and Dash call canSpend and spend as
	they start.
]]

local Config = require(script.Parent.Config)

local Energy = {}

function Energy.get(character: Model): number
	local value = character:GetAttribute("Energy")
	return if type(value) == "number" then value else Config.Energy.max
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
	local energy = Energy.get(character)
	local after = energy
	if running then
		after = math.max(0, energy - e.runDrain * dt)
		character:SetAttribute("EnergyAt", now)
	elseif energy < e.max then
		local at = character:GetAttribute("EnergyAt")
		if type(at) ~= "number" or now - at >= e.delay then
			after = math.min(e.max, energy + e.regain * dt)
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
		character:SetAttribute("Winded", winded)
	end
end

return Energy
