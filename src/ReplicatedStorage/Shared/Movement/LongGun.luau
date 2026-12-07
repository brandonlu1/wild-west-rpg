--!strict
--[[
	LongGun: the second hotbar slot (key 2), the rifle or the shotgun the
	character carries on its back (2026-12-02). The pistols stay on key 1
	(Equip, Gun); only one of the two is ever out.

	Which long gun: the character's "LongGun" attribute, a key in Tables.Guns,
	set by the server (WeaponService/Loadout: the test rack's loaner, else
	the Inventory's worn LongGun, read through Inventory.worn). No
	attribute: nothing is carried, and key 2 does nothing.

	Every gun is data (Tables.Guns `clips`, `prop`, stats). Its timings come
	from the clips' own rows in Tables.TestKit (generated from the clip
	generator): the draw, holster, reload, shot and signature lengths, the
	moment the gun leaves the back in the draw and reaches it in the holster,
	and the shot moments of the signature. spec() reads them once per gun.

	What a long gun does, like the pistol (Gun) but with its own numbers:
	  Aim        held (RMB): the aim clip pair, upper body on the move and
	             whole body standing (Animate)
	  Fire       per press (LMB), no faster than spec.shotInterval, a round
	             each; a shot from the hip raises the gun by itself for a moment
	  Reload     per press (R) with rounds missing, or by itself once the
	             magazine is empty: its clip plays, stretched to the gun's
	             reloadSeconds, no aiming or firing until it ends, when the
	             magazine is full. Putting the gun away (a swap) or a stun
	             cuts it short with nothing loaded
	  Signature  per press (Z, the Burst input), its own cooldown: the
	             rifle's Lever Rush (four shots), the shotgun's Both Barrels
	             (one blast of both barrels). Each shot spends the gun's
	             `signature.rounds`; it fires as many as are loaded. No
	             aiming, firing, reloading, swapping or Brand until it ends

	Runs inside the simulation on the server and the predicting client. State
	is in attributes on the character:
	  LongGun        the carried gun's key (server, outside the simulation)
	  LongOut        true while the long gun is out, or queued to come out
	  LongAt         time() its last draw or holster began. May be in the
	                 future: a draw queued behind the pistols' holster (2
	                 pressed with the pistols out) starts then. Equip sets it
	  LongAiming     true while the aim input is held with the gun up
	  LongFireAt     time() of the last shot
	  LongReloadAt   time() the reload under way began (nil when none)
	  LongLoaded     rounds in the magazine (nil: full; WeaponService clears
	                 it when the carried gun changes)
	  LongSigAt      time() the last signature began
	  LongSigShots   how many of its shots the magazine paid for
	  Stunned        (server, StatusEffects) no aiming, firing or reloading;
	                 a shot or the signature pressed meanwhile goes off as it
	                 ends (Stun; LongFireBuffered, LongSigBuffered keep it)
	  LongFireHeld, LongReloadHeld, LongSigHeld
	                 the inputs last frame (press edges); the pistols keep
	                 their own (FireHeld, ...), so the two never mix
	  LongRaise, LongStance
	                 Animate's eased aim weights (as Raise and Stance are the
	                 pistol's)

	"Armed" still means the pistols, exactly as before: nothing here sets it
	except through Equip's swap, and nothing keyed off it sees the long gun.
]]

local Config = require(script.Parent.Config)
local Magazine = require(script.Parent.Magazine)
local Stun = require(script.Parent.Stun)
local Guns = require(script.Parent.Parent.Tables.Guns)
local TestKit = require(script.Parent.Parent.Tables.TestKit)

local LongGun = {}

-- One clip's row in Tables.TestKit: length (s), props ({ prop, {{t, where}} }), events.
export type ClipRow = { key: string, length: number, loop: boolean, props: { any }, events: { any } }

export type Spec = {
	key: string,
	gun: Guns.Gun,
	prop: string, -- Tables.TestKit.props shape
	slots: { [string]: string }, -- role -> Config.Clips slot (Config.LongGunSlots)
	rows: { [string]: ClipRow }, -- role -> its TestKit row (for the props' timelines)
	drawSeconds: number,
	drawSwapAt: number, -- the gun leaves the back for the hand
	holsterSeconds: number,
	holsterSwapAt: number, -- the gun is back on the back
	holds: number, -- rounds in a full magazine
	reloadSeconds: number, -- how long a reload takes (Tables.Guns)
	reloadClipSpeed: number, -- the reload clip plays at this speed so it lasts reloadSeconds
	fireSeconds: number, -- the shot clips' length
	shotAt: number, -- the bullet leaves, seconds into the shot clip
	shotInterval: number, -- the least time between two shots
	signatureSeconds: number,
	signatureShots: { number }, -- each shot of the signature, seconds into it
	signatureCooldown: number, -- from one signature's start to the next
	signatureRounds: number, -- what each of the signature's shots spends
	pellets: number,
	signaturePellets: number,
}

local rowsByKey: { [string]: ClipRow } = {}
for _, row in (TestKit :: any).clips do
	rowsByKey[row.key] = row
end

local specs: { [string]: Spec | false } = {}

local function warnMissing(gunKey: string, what: string)
	warn(`[LongGun] {gunKey}: {what} not in Tables.TestKit; using Config.LongGun.fallback`)
end

-- The time the prop `prop` first reaches `where` in a clip's timeline after its start.
local function propTime(row: ClipRow?, prop: string, where: string): number?
	if row == nil then
		return nil
	end
	for _, entry in row.props do
		if entry[1] == prop then
			for _, key in entry[2] do
				if key[2] == where and key[1] > 0 then
					return key[1]
				end
			end
		end
	end
	return nil
end

-- Each distinct "shot" moment of a clip, in order.
local function shotTimes(row: ClipRow?): { number }
	local out = {}
	if row then
		for _, event in row.events do
			if event[2] == "shot" and not table.find(out, event[1]) then
				table.insert(out, event[1])
			end
		end
		table.sort(out)
	end
	return out
end

-- The gun's numbers, read once. nil for a key that isn't a long gun.
function LongGun.spec(key: any): Spec?
	if type(key) ~= "string" then
		return nil
	end
	local cached = specs[key]
	if cached ~= nil then
		return if cached then cached else nil
	end
	local gun = Guns[key]
	if gun == nil or gun.clips == nil or gun.prop == nil then
		specs[key] = false
		return nil
	end
	local clips = gun.clips :: { [string]: string }
	local F = Config.LongGun.fallback
	local rows: { [string]: ClipRow } = {}
	for role, name in clips do
		local row = rowsByKey[name]
		if row then
			rows[role] = row
		end
	end
	local function length(role: string, default: number): number
		local row = rows[role]
		if row then
			return row.length
		end
		if role ~= "carry" and role ~= "idle" then
			warnMissing(key, clips[role] or role)
		end
		return default
	end
	local prop = gun.prop :: string
	local fireSeconds = math.max(length("fire", F.seconds), if rows.fireStand then rows.fireStand.length else 0)
	local signatureShots = shotTimes(rows.signature)
	local shots = shotTimes(rows.fire)
	local spec: Spec = {
		key = key,
		gun = gun,
		prop = prop,
		slots = Config.LongGunSlots[key] or {},
		rows = rows,
		drawSeconds = length("draw", F.drawSeconds),
		drawSwapAt = propTime(rows.draw, prop, "R") or F.drawSwapAt,
		holsterSeconds = length("holster", F.holsterSeconds),
		holsterSwapAt = propTime(rows.holster, prop, "stow") or F.holsterSwapAt,
		holds = gun.holds,
		reloadSeconds = gun.reloadSeconds,
		reloadClipSpeed = length("reload", F.seconds) / gun.reloadSeconds,
		fireSeconds = fireSeconds,
		shotAt = shots[1] or 0,
		-- The design's rate, but never faster than the shot clip: a shot that
		-- came while the last one's clip still played would not restart it.
		shotInterval = math.max(1 / gun.shotsPerSecond, fireSeconds),
		signatureSeconds = length("signature", F.seconds),
		signatureShots = signatureShots,
		signatureCooldown = gun.signature.cooldown,
		signatureRounds = gun.signature.rounds or 1,
		pellets = gun.pellets or 1,
		signaturePellets = gun.signature.pellets or gun.pellets or 1,
	}
	specs[key] = spec
	return spec
end

-- The server swaps the long gun (nil: none), outside the simulation: one that
-- is out goes away at once (no clip: it is a swap), a reload is cut short,
-- and the new one holds `loaded` rounds (nil: full). The signature's
-- cooldown carries over.
function LongGun.carry(character: Model, key: string?, loaded: number?)
	if character:GetAttribute("LongOut") == true then
		character:SetAttribute("LongOut", false)
		character:SetAttribute("LongAt", nil)
		character:SetAttribute("LongAiming", false)
	end
	character:SetAttribute(Magazine.LONG.reloadAt, nil)
	character:SetAttribute(Magazine.LONG.loaded, loaded)
	character:SetAttribute("LongGun", key)
end

-- The long gun this character carries, or nil.
function LongGun.of(character: Model): Spec?
	return LongGun.spec(character:GetAttribute("LongGun"))
end

-- Out (or queued to come out), and carried.
function LongGun.isOut(character: Model): boolean
	return character:GetAttribute("LongOut") == true and LongGun.of(character) ~= nil
end

-- When the last draw or holster began (may be in the future: a queued draw).
function LongGun.switchedAt(character: Model): number?
	return character:GetAttribute("LongAt") :: number?
end

-- Out, and its draw has begun (not still waiting behind the pistols' holster).
function LongGun.isDrawn(character: Model, now: number): boolean
	if not LongGun.isOut(character) then
		return false
	end
	local at = LongGun.switchedAt(character)
	return at == nil or now >= at
end

-- True while a draw or holster is playing, or a draw is queued.
function LongGun.isSwitching(character: Model, now: number): boolean
	local at = LongGun.switchedAt(character)
	local spec = LongGun.of(character)
	if at == nil or spec == nil then
		return false
	end
	local seconds = if character:GetAttribute("LongOut") == true then spec.drawSeconds else spec.holsterSeconds
	return now - at < seconds
end

-- Out and fully drawn: it may aim and fire.
function LongGun.isReady(character: Model, now: number): boolean
	return LongGun.isOut(character) and not LongGun.isSwitching(character, now)
end

-- Where the gun is right now: in the right hand (true) or on the back.
function LongGun.inHands(character: Model, now: number): boolean
	local spec = LongGun.of(character)
	if spec == nil then
		return false
	end
	local out = character:GetAttribute("LongOut") == true
	local at = LongGun.switchedAt(character)
	if at == nil then
		return out
	end
	if out then
		return now - at >= spec.drawSwapAt
	end
	return now - at >= 0 and now - at < spec.holsterSwapAt
end

function LongGun.firedAt(character: Model): number?
	return character:GetAttribute("LongFireAt") :: number?
end

function LongGun.signatureAt(character: Model): number?
	return character:GetAttribute("LongSigAt") :: number?
end

-- Rounds in the carried gun's magazine (0 with none carried).
function LongGun.loaded(character: Model): number
	local spec = LongGun.of(character)
	return if spec then Magazine.loaded(character, Magazine.LONG, spec.holds) else 0
end

-- How many of the last signature's shots the magazine paid for.
function LongGun.signatureShotsPaid(character: Model): number
	local spec = LongGun.of(character)
	return if spec then Magazine.shotsPaid(character, "LongSigShots", #spec.signatureShots) else 0
end

function LongGun.isReloading(character: Model, now: number): boolean
	local spec = LongGun.of(character)
	local at = character:GetAttribute("LongReloadAt") :: number?
	return spec ~= nil and at ~= nil and now - at >= 0 and now - at < spec.reloadSeconds
end

function LongGun.isSignature(character: Model, now: number): boolean
	local spec = LongGun.of(character)
	local at = LongGun.signatureAt(character)
	return spec ~= nil and at ~= nil and now - at >= 0 and now - at < spec.signatureSeconds
end

function LongGun.isShooting(character: Model, now: number): boolean
	local spec = LongGun.of(character)
	local at = LongGun.firedAt(character)
	return spec ~= nil and at ~= nil and now - at >= 0 and now - at < spec.fireSeconds
end

-- Seconds until the signature can be used again (0: ready).
function LongGun.signatureLeft(character: Model, now: number): number
	local spec = LongGun.of(character)
	local at = LongGun.signatureAt(character)
	if spec == nil or at == nil then
		return 0
	end
	return math.max(0, at + spec.signatureCooldown - now)
end

-- The hands are taken: a shot or the signature is playing. No swapping or
-- holstering until it ends (a swap cuts a reload short instead).
function LongGun.isBusy(character: Model, now: number): boolean
	return LongGun.isShooting(character, now) or LongGun.isSignature(character, now)
end

-- True while the gun should be up: aiming, or just after a shot. Never while
-- it is down, reloading or in its signature.
function LongGun.isRaised(character: Model, now: number): boolean
	if not LongGun.isOut(character) or LongGun.isReloading(character, now) or LongGun.isSignature(character, now) then
		return false
	end
	if character:GetAttribute("LongAiming") == true then
		return true
	end
	local at = LongGun.firedAt(character)
	return at ~= nil and now - at >= 0 and now - at < Config.LongGun.holdAfterShot
end

-- The one-shot clip the gun is in right now, for the props: "draw",
-- "holster", "reload" or "signature", and the seconds into it. nil otherwise.
function LongGun.action(character: Model, now: number): (string?, number)
	local spec = LongGun.of(character)
	if spec == nil then
		return nil, 0
	end
	local at = LongGun.switchedAt(character)
	if at and now >= at then
		local out = character:GetAttribute("LongOut") == true
		if out and now - at < spec.drawSeconds then
			return "draw", now - at
		elseif not out and now - at < spec.holsterSeconds then
			return "holster", now - at
		end
	end
	if LongGun.isReloading(character, now) then
		-- In the clip's own time, so the props keep up with a stretched clip.
		local elapsed = now - (character:GetAttribute("LongReloadAt") :: number)
		return "reload", elapsed * spec.reloadClipSpeed
	end
	if LongGun.isSignature(character, now) then
		return "signature", now - (LongGun.signatureAt(character) :: number)
	end
	return nil, 0
end

local function edge(character: Model, action: InputAction?, attribute: string): boolean
	local held = action ~= nil and action:GetState() == true
	local was = character:GetAttribute(attribute) == true
	if held ~= was then
		character:SetAttribute(attribute, held)
	end
	return held and not was
end

-- Aim, fire, reload and the signature. `blocked`: the gun can't come up
-- (not ready, rolling, running, a Brand). `canReload`: out and the hands
-- free (not mid-draw, not mid-roll, no Brand); running doesn't stop it.
-- The press edges are always tracked, so a press held through a draw
-- doesn't fire the moment the draw ends.
function LongGun.step(rig: any, now: number, blocked: boolean, canReload: boolean)
	local character: Model = rig.character
	local spec = LongGun.of(character)

	local reloadPressed = edge(character, rig.reloadAction, "LongReloadHeld")
	local sigPressed = edge(character, rig.burstAction, "LongSigHeld")
	local firePressed = edge(character, rig.fireAction, "LongFireHeld")

	-- No gun carried: WeaponService already cleared its magazine when it changed.
	if spec == nil then
		return
	end
	local out = character:GetAttribute("LongOut") == true
	local stunned = out and character:GetAttribute("Stunned") == true -- on the back, nothing to stop
	sigPressed = Stun.press(character, "LongSigBuffered", sigPressed, stunned)
	firePressed = Stun.press(character, "LongFireBuffered", firePressed, stunned)

	-- A reload under way: once it has run, the magazine is full; the gun
	-- going away or a stun cut it short with nothing loaded.
	local reloadAt = Magazine.settleReload(character, Magazine.LONG, now, spec.reloadSeconds, spec.holds, out and not stunned)

	if not out then
		if character:GetAttribute("LongAiming") == true then
			character:SetAttribute("LongAiming", false)
		end
		return
	end
	blocked = blocked or stunned
	canReload = canReload and not stunned

	local lastShot = LongGun.firedAt(character)
	local shotPlaying = lastShot ~= nil and now - lastShot < spec.fireSeconds
	local loaded = Magazine.loaded(character, Magazine.LONG, spec.holds)

	-- Reload: on the press with rounds missing, or by itself when empty; not
	-- while one is playing, a shot still is, or the signature.
	if
		Magazine.wantsReload(reloadPressed, loaded, spec.holds)
		and canReload
		and not shotPlaying
		and reloadAt == nil
		and not LongGun.isSignature(character, now)
	then
		character:SetAttribute("LongReloadAt", now)
		reloadAt = now
	end
	blocked = blocked or reloadAt ~= nil

	-- The signature: like a shot (not while blocked), once its cooldown has
	-- run, firing as many of its shots as the magazine pays for.
	if
		sigPressed
		and not blocked
		and spec.slots.signature ~= nil
		and not shotPlaying
		and not LongGun.isSignature(character, now)
		and LongGun.signatureLeft(character, now) <= 0
	then
		local shots = Magazine.paidShots(loaded, #spec.signatureShots, spec.signatureRounds)
		if shots > 0 then
			character:SetAttribute("LongSigAt", now)
			character:SetAttribute("LongSigShots", shots)
			Magazine.set(character, Magazine.LONG, loaded - shots * spec.signatureRounds)
		end
	end
	blocked = blocked or LongGun.isSignature(character, now)

	local aiming = not blocked and rig.aimAction ~= nil and rig.aimAction:GetState() == true
	if aiming ~= (character:GetAttribute("LongAiming") == true) then
		character:SetAttribute("LongAiming", aiming)
	end

	if firePressed and not blocked and loaded > 0 and (lastShot == nil or now - lastShot >= spec.shotInterval) then
		character:SetAttribute("LongFireAt", now)
		Magazine.set(character, Magazine.LONG, loaded - 1)
	end
end

return LongGun
