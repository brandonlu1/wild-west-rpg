--!strict
--[[
	Equip: what is in the hands, the hotbar way Roblox anime RPGs do it
	(Blox Fruits, Type Soul). Every character spawns bare-handed with both
	pistols in their hip holsters and its long gun (if it carries one) on its
	back.
	  Key 1 (Equip, gamepad d-pad up)        draws the pistols; again holsters them
	  Key 2 (EquipLong, gamepad right stick)  draws the long gun; again puts it
	                                          back. Nothing carried: nothing happens
	Only one is ever out. Pressing the other key while one is out puts that
	one away with its own clip and then draws the other: the second draw is
	queued by giving it a start time in the future (the moment the first
	holster ends), so both run from the clock alone and a rollback replays
	them exactly. Nothing can aim or fire until a draw has finished.

	Runs inside the simulation on the server and the predicting client. State
	is in attributes on the character:
	  Armed      true while the pistols are out (nil or false: not). Unchanged
	             meaning: the pistols, never the long gun. During a queued
	             draw (the long gun still going onto the back) it is already
	             true while ArmedAt lies ahead, and the pistols stay holstered
	  ArmedAt    time() the last pistol draw or holster began (in the future
	             for a queued draw)
	  EquipHeld  was key 1 down last frame (to catch the press edge)
	  LongHeld   was key 2 down last frame
	  LongOut, LongAt   the long gun's own pair (Shared.Movement.LongGun)

	Clients read gunsInHands() to show each pistol in the hand or in its
	holster (the swap happens when the hands reach the grips, timed to the
	draw and holster clips by Config.Equip), and LongGun.inHands() for the
	long gun.
]]

local Config = require(script.Parent.Config)
local LongGun = require(script.Parent.LongGun)

local Equip = {}

function Equip.isArmed(character: Model): boolean
	return character:GetAttribute("Armed") == true
end

-- True while a draw or holster is still playing (or a draw is queued).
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

local function pressed(character: Model, action: InputAction?, attribute: string): boolean
	local held = action ~= nil and action:GetState() == true
	local wasHeld = character:GetAttribute(attribute) == true
	if held ~= wasHeld then
		character:SetAttribute(attribute, held)
	end
	return held and not wasHeld
end

-- `busy` is true while the hands are taken (a roll, a shot or signature
-- still playing, a Brand): a press then does nothing, and so does one during
-- a draw or holster of either. A reload doesn't count: the swap cuts it
-- short (Gun, LongGun).
function Equip.step(rig: any, now: number, busy: boolean)
	local character: Model = rig.character
	local one = pressed(character, rig.equipAction, "EquipHeld")
	local two = pressed(character, rig.equipLongAction, "LongHeld")
	if busy or Equip.isSwitching(character, now) or LongGun.isSwitching(character, now) then
		return
	end
	if one then
		local long = if LongGun.isOut(character) then LongGun.of(character) else nil
		if long then
			-- The long gun goes onto the back, then the pistol comes out.
			character:SetAttribute("LongOut", false)
			character:SetAttribute("LongAt", now)
			character:SetAttribute("Armed", true)
			character:SetAttribute("ArmedAt", now + long.holsterSeconds)
		else
			character:SetAttribute("Armed", not Equip.isArmed(character))
			character:SetAttribute("ArmedAt", now)
		end
	elseif two and LongGun.of(character) ~= nil then
		if character:GetAttribute("LongOut") == true then
			character:SetAttribute("LongOut", false)
			character:SetAttribute("LongAt", now)
		elseif Equip.isArmed(character) then
			-- The pistol goes into its holster, then the long gun comes off the back.
			character:SetAttribute("Armed", false)
			character:SetAttribute("ArmedAt", now)
			character:SetAttribute("LongOut", true)
			character:SetAttribute("LongAt", now + Config.Equip.holsterSeconds)
		else
			character:SetAttribute("LongOut", true)
			character:SetAttribute("LongAt", now)
		end
	end
end

return Equip
