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
	  ReloadHeld  was the reload input down last frame
	  ReloadAt    time() the last reload began

	  BurstHeld  was the burst input down last frame
	  BurstAt    time() the last Burst Fire began

	  Reload  per press (R): the reload clip plays (Config.Reload) and the gun
	          can't aim or fire until it ends. There is no ammo yet, so
	          nothing forces one.
	  Burst   per press (Z), no sooner than Config.BurstFire.cooldown after
	          the last: three shots fanned from the hip. The clip plays and
	          the gun can't aim, fire or reload until it ends; the client
	          sends each shot as the clip fires it (WeaponController).
]]

local Config = require(script.Parent.Config)

local Gun = {}

-- The time of the last shot, or nil if this character never fired.
function Gun.firedAt(character: Model): number?
	return character:GetAttribute("FireAt") :: number?
end

-- True while a reload is playing.
function Gun.isReloading(character: Model, now: number): boolean
	local at = character:GetAttribute("ReloadAt") :: number?
	return at ~= nil and now - at < Config.Reload.seconds
end

-- The time the last Burst Fire began, or nil if this character never used one.
function Gun.burstAt(character: Model): number?
	return character:GetAttribute("BurstAt") :: number?
end

-- True while a Burst Fire is playing.
function Gun.isBursting(character: Model, now: number): boolean
	local at = Gun.burstAt(character)
	return at ~= nil and now - at < Config.BurstFire.seconds
end

-- True while the gun arm should be up: aiming, or just after a shot. Never
-- with bare hands (the pistols holstered), and not during a reload or a
-- Burst Fire (which holds the gun at the hip).
function Gun.isRaised(character: Model, now: number): boolean
	if
		character:GetAttribute("Armed") ~= true
		or Gun.isReloading(character, now)
		or Gun.isBursting(character, now)
	then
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
-- `canReload`: the pistol is out and the hands are free (not mid-draw, not
-- mid-roll). Running doesn't stop a reload.
function Gun.step(rig: any, now: number, blocked: boolean, canReload: boolean)
	local character: Model = rig.character

	-- Reload: on the press, unless one is already playing, a shot still is,
	-- or this set has no reload clip.
	local reloadHeld = rig.reloadAction ~= nil and rig.reloadAction:GetState() == true
	local reloadWasHeld = character:GetAttribute("ReloadHeld") == true
	if reloadHeld ~= reloadWasHeld then
		character:SetAttribute("ReloadHeld", reloadHeld)
	end
	if
		reloadHeld
		and not reloadWasHeld
		and canReload
		and Config.Clips.reload ~= nil
		and not Gun.isReloading(character, now)
		and not Gun.isBursting(character, now)
	then
		local lastShot = Gun.firedAt(character)
		if lastShot == nil or now - lastShot >= Config.Gun.fireSeconds then
			character:SetAttribute("ReloadAt", now)
		end
	end
	blocked = blocked or Gun.isReloading(character, now)

	-- Burst Fire: on the press, like a shot (not while blocked), once the
	-- cooldown has run and any shot still playing has finished.
	local burstHeld = rig.burstAction ~= nil and rig.burstAction:GetState() == true
	local burstWasHeld = character:GetAttribute("BurstHeld") == true
	if burstHeld ~= burstWasHeld then
		character:SetAttribute("BurstHeld", burstHeld)
	end
	if burstHeld and not burstWasHeld and not blocked and Config.Clips.burst ~= nil then
		local lastBurst = Gun.burstAt(character)
		local lastShot = Gun.firedAt(character)
		if
			(lastBurst == nil or now - lastBurst >= Config.BurstFire.cooldown)
			and (lastShot == nil or now - lastShot >= Config.Gun.fireSeconds)
		then
			character:SetAttribute("BurstAt", now)
		end
	end
	blocked = blocked or Gun.isBursting(character, now)

	local aiming = not blocked and rig.aimAction ~= nil and rig.aimAction:GetState() == true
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
