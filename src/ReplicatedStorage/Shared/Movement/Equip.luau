--!strict
--[[
	Equip: bare hands or pistols, the hotbar way Roblox anime RPGs do it
	(Blox Fruits, Type Soul): every character spawns bare-handed with both
	pistols in their hip holsters; the Equip input (1, gamepad d-pad up, or the
	on-screen slot) draws them, and pressing it again holsters them. The guns
	can't aim or fire until the draw has finished.

	Runs inside the simulation on the server and the predicting client. State
	is in attributes on the character:
	  Armed      true while the pistols are out (nil or false: bare hands)
	  ArmedAt    time() of the last draw or holster
	  EquipHeld  was the equip input down last frame (to catch the press edge)

	Clients read gunsInHands() to show each pistol in the hand or in its
	holster (the swap happens when the hands reach the grips, timed to the
	DrawGuns and HolsterGuns clips by Config.Equip).
]]

local Config = require(script.Parent.Config)

local Equip = {}

function Equip.isArmed(character: Model): boolean
	return character:GetAttribute("Armed") == true
end

-- True while a draw or holster is still playing.
function Equip.isSwitching(character: Model, now: number): boolean
	local at = character:GetAttribute("ArmedAt") :: number?
	if at == nil then
		return false
	end
	local seconds = if Equip.isArmed(character) then Config.Equip.drawSeconds else Config.Equip.holsterSeconds
	return now - at < seconds
end

-- Pistols out and fully drawn: the guns may aim and fire.
function Equip.isReady(character: Model, now: number): boolean
	return Equip.isArmed(character) and not Equip.isSwitching(character, now)
end

-- Where the pistols are drawn right now: in the hands (true) or the holsters.
function Equip.gunsInHands(character: Model, now: number): boolean
	local armed = Equip.isArmed(character)
	local at = character:GetAttribute("ArmedAt") :: number?
	if at == nil then
		return armed
	end
	if armed then
		return now - at >= Config.Equip.drawSwapAt
	end
	return now - at < Config.Equip.holsterSwapAt
end

-- `busy` is true while the hands are taken (a roll, or a shot still playing):
-- a press then does nothing, and so does one during a draw or holster.
function Equip.step(rig: any, now: number, busy: boolean)
	local character: Model = rig.character
	local held = rig.equipAction ~= nil and rig.equipAction:GetState() == true
	local wasHeld = character:GetAttribute("EquipHeld") == true
	if held ~= wasHeld then
		character:SetAttribute("EquipHeld", held)
	end
	if held and not wasHeld and not busy and not Equip.isSwitching(character, now) then
		character:SetAttribute("Armed", not Equip.isArmed(character))
		character:SetAttribute("ArmedAt", now)
	end
end

return Equip
