--!strict
--[[
	Gun: when the pistol is raised and when it fires. Animation only for now:
	nothing is hit and no ammo is counted. Real shots will go through
	WeaponController -> FireRequest -> WeaponService (see the architecture).

	  Aim   held: the gun arm comes up and stays up
	  Fire  per press, no faster than Config.Gun.shotInterval; a shot from the
	        hip raises the gun by itself and keeps it up for a moment

	Runs inside the simulation on the server and the predicting client. State
	that must survive a rollback is in attributes on the character:
	  Aiming    true while the aim input is held
	  FireHeld  was the fire input down last frame (to catch the press edge)
	  FireAt    time() of the last shot
	  SpinAt    time() the last gun spin began
	  SpinNext  time() the next gun spin is due (nil while not strolling)
]]

local Config = require(script.Parent.Config)

local Gun = {}

-- The time of the last shot, or nil if this character never fired.
function Gun.firedAt(character: Model): number?
	return character:GetAttribute("FireAt") :: number?
end

-- True while the gun arm should be up: aiming, or just after a shot. Never
-- with bare hands (the pistols holstered).
function Gun.isRaised(character: Model, now: number): boolean
	if character:GetAttribute("Armed") ~= true then
		return false
	end
	if character:GetAttribute("Aiming") == true then
		return true
	end
	local firedAt = Gun.firedAt(character)
	return firedAt ~= nil and now - firedAt < Config.Gun.holdAfterShot
end

-- `blocked` is true while the gun can't come up: bare hands or mid-draw, during
-- a roll, and while running (sprint held and moving). No aiming and no firing
-- then; a shot would raise the gun arm, which is the same picture as aiming.
-- `canAim` false: shots from the hip only (the anime free camera style has
-- no aim mode).
function Gun.step(rig: any, now: number, blocked: boolean, canAim: boolean)
	local character: Model = rig.character

	local aiming = not blocked and canAim and rig.aimAction ~= nil and rig.aimAction:GetState() == true
	if aiming ~= (character:GetAttribute("Aiming") == true) then
		character:SetAttribute("Aiming", aiming)
	end

	local held = rig.fireAction ~= nil and rig.fireAction:GetState() == true
	local wasHeld = character:GetAttribute("FireHeld") == true
	if held ~= wasHeld then
		character:SetAttribute("FireHeld", held)
	end
	if held and not wasHeld and not blocked then
		local firedAt = Gun.firedAt(character)
		if firedAt == nil or now - firedAt >= Config.Gun.shotInterval then
			character:SetAttribute("FireAt", now)
		end
	end
end

-- A wait between `minGap` and `maxGap` seconds that looks random but comes
-- only from the simulation clock, so the server and the predicting client
-- pick the same one (math.random would not).
local function gapAfter(now: number): number
	local scrambled = math.sin(now * 12.9898) * 43758.5453
	local fraction = scrambled - math.floor(scrambled)
	return Config.Flourish.minGap + fraction * (Config.Flourish.maxGap - Config.Flourish.minGap)
end

-- The gun spin. While `strolling` (walking, guns down, nothing else going
-- on) a spin starts every so often: SpinAt is when the last one began and
-- SpinNext is when the next is due. Anything else resets the wait, so a spin
-- never fires the moment the character starts walking again.
function Gun.flourish(rig: any, now: number, strolling: boolean)
	local character: Model = rig.character
	local due = character:GetAttribute("SpinNext") :: number?
	if not strolling then
		if due ~= nil then
			character:SetAttribute("SpinNext", nil)
		end
	elseif due == nil then
		character:SetAttribute("SpinNext", now + gapAfter(now))
	elseif now >= due then
		character:SetAttribute("SpinAt", now)
		character:SetAttribute("SpinNext", now + Config.Flourish.seconds + gapAfter(now))
	end
end

return Gun
