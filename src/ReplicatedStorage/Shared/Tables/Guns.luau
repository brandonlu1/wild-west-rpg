--!strict
--[[
	Guns: stats once per gun ("Shared tables" in the architecture). Players own
	copies by serial (Inventory); the numbers live here once.

	Columns follow the Tools and weapons page. Range is where damage falls to
	half. Damage a second counts reloads. Special editions point at the same
	stats.

	Bullets are real projectiles (Shared.Combat.Ballistics): bulletSpeed is
	studs a second, bulletDrop how fast they fall (studs a second, each
	second), headshot what a hit on the head hitbox multiplies the damage by.
	First-draft numbers to tune in playtests. `weight` is how heavy a normal
	shot from this gun feels (a row of Shared.Tables.FeelTuning.weights).

	Pistols (key 1): a row without `clips`. Every pistol plays the shared
	pistol clips (Config.Clips) and its signature is Burst Fire
	(Config.BurstFire); its row gives the bullet, damage, magazine, reload and
	rate (shotsPerSecond can only slow the clip's Config.Gun.shotInterval,
	Movement.Gun.shotInterval). `minGap` and `muzzle` work as for long guns.
	A player fires the pistol and long gun they wear (Items `gun`; WeaponService).

	Long guns (2026-12-02: the rifle and the shotgun, key 2 on the hotbar).
	A long gun is data only: its row lists its clips and stats and
	Shared.Movement.LongGun, Animate, LongGunProp, WeaponController,
	WeaponService and AimController do the rest. To add one, add a row with:
	  clips       Config.Library names by role: idle, draw, holster, aim (upper
	              body, over the walk), aimStand (whole body, standing), fire,
	              fireStand, reload, signature (Z), carry (upper body, gun
	              down over the walk; may name a clip whose id is still
	              pending, Animate then lays the aim on lightly instead).
	              Every length, swap time and shot moment is read from the
	              clip's row in Tables.TestKit (generated from the clip
	              generator), never typed here
	  prop        the shape in Tables.TestKit.props, in the hand and on the
	              back (its `stow`)
	  icon        the hotbar slot's icon (Ui.Icons)
	  pellets     bullets per shot (1 unless a shotgun); `damage` is per pellet
	  hipSpread, aimSpread  degrees from the crosshair's centre a bullet (or
	              each pellet) may land, from the hip and aimed; the crosshair
	              draws them. The server refuses pellets outside hipSpread
	  aimZoom     degrees of field of view taken off while aiming (the pistols
	              take Config.Aim.zoom, 10)
	  aimScale    how close the camera comes while aiming, as a share of the
	              player's zoom (the pistols: Config.Aim.aimScale, 0.75)
	  muzzle      where the server starts the bullet, in the shooter's root
	              space (right, up, -Z ahead): the prop's tip in the aim clip
	  minGap      the least time between two shots the server takes (its
	              signature's quickest beat with some slack for the network)
	  signature   name, cooldown, text; `pellets` (bullets each of its shots
	              carries, default the gun's), `weight` (its hits' weight)
	              and `rounds` (what each of its shots spends, default 1)

	Stats are the design's (Tools and weapons page, 28 November 2026):
	Trailboss Repeater (Winchester 1873) and Messenger Gun (Wells Fargo
	messenger's double-barrel). Bullet speeds and drops, the spreads, the
	zooms and the muzzles are first drafts, not from the design.

	Ammo (Shared.Movement.Gun and LongGun predict it, WeaponService checks it):
	  holds          rounds in a full magazine (shells for a shotgun). A shot
	                 costs one; each of the signature's shots costs
	                 `signature.rounds` (default 1). Reserve ammo never runs
	                 out (design p5), so an empty gun just reloads.
	  reloadSeconds  how long a reload takes. Its clip plays at whatever speed
	                 fits, so these are the clips' own lengths (the design's
	                 2.4, 3.2 and 1.8 s would play them at about half speed).
]]

export type Gun = {
	name: string,
	class: "Pistol" | "Rifle" | "Shotgun" | "Legendary",
	damage: number,
	shotsPerSecond: number,
	holds: number,
	reloadSeconds: number,
	range: number,
	bulletSpeed: number,
	bulletDrop: number,
	headshot: number,
	weight: string,
	damagePerSecond: number,
	signature: { name: string, cooldown: number, text: string, pellets: number?, weight: string?, rounds: number? },
	-- Long guns only (see the header).
	clips: { [string]: string }?,
	prop: string?,
	icon: string?,
	pellets: number?,
	hipSpread: number?,
	aimSpread: number?,
	aimZoom: number?,
	aimScale: number?,
	muzzle: Vector3?,
	minGap: number?,
}

local Guns: { [string]: Gun } = {
	Peacekeeper = {
		name = "Peacekeeper",
		class = "Pistol",
		damage = 22,
		shotsPerSecond = 2.5,
		holds = 6,
		reloadSeconds = 1.15,
		range = 60,
		bulletSpeed = 200, -- 60 studs in 0.3 s: quick, but you can see it go
		bulletDrop = 20,
		headshot = 2,
		weight = "Gunshot",
		damagePerSecond = 27.5,
		signature = { name = "Fan the Hammer", cooldown = 10, text = "Empty the cylinder in one fast burst." },
		minGap = 0.25, -- presses fire every 0.45 s at most; Burst Fire's quicker shots are checked as the signature
	},

	-- The lever-action rifle. 2.2 shots a second in the design; the shot clip
	-- (kick and lever) is 0.5 s, so it fires at most every 0.5 s (2.0).
	TrailbossRepeater = {
		name = "Trailboss Repeater",
		class = "Rifle",
		damage = 260, -- TEST BOOST x10 (user 2026-12-02, "make our rifle do 1000% dmg"); the design's is 26
		shotsPerSecond = 2.2,
		holds = 12,
		reloadSeconds = 1.62,
		range = 120,
		bulletSpeed = 320, -- faster than the pistol: 120 studs in under 0.4 s
		bulletDrop = 12,
		headshot = 2,
		weight = "Gunshot",
		damagePerSecond = 361, -- x10 with the test boost (design 36.1)
		signature = { name = "Lever Rush", cooldown = 10, text = "Four quick shots." },
		clips = {
			idle = "rifleIdle",
			draw = "rifleDraw",
			holster = "rifleHolster",
			aim = "rifleAim",
			aimStand = "rifleAimStand",
			fire = "rifleShot",
			fireStand = "rifleShotStand",
			reload = "rifleReload",
			signature = "leverRush",
			carry = "rifleCarry",
		},
		prop = "rifle",
		icon = "rifle",
		pellets = 1,
		hipSpread = 2.5, -- a long gun from the hip is wilder than the pistol's 1.75
		aimSpread = 0.25, -- and tighter aimed than its 0.5
		aimZoom = 20, -- the pistols take off 10
		aimScale = 0.65,
		muzzle = Vector3.new(0.36, 1.08, -3.6), -- RIFLE_GRIP plus the rifle's tip, longguns.py
		minGap = 0.24, -- Lever Rush fires every 0.3 s
	},

	-- The side-by-side double. Damage is per pellet (9 x 8 in the design). 3.0
	-- shots a second in the design; the shot clip (the big kick) is 0.6 s.
	MessengerGun = {
		name = "Messenger Gun",
		class = "Shotgun",
		damage = 9,
		shotsPerSecond = 3.0,
		holds = 2,
		reloadSeconds = 1.35,
		range = 22,
		bulletSpeed = 170,
		bulletDrop = 30,
		headshot = 1.5,
		weight = "Gunshot",
		damagePerSecond = 58.4,
		signature = {
			name = "Both Barrels",
			cooldown = 8,
			text = "Fire both barrels at once: a close blast that knocks enemies back.",
			pellets = 16, -- both barrels
			rounds = 2, -- both shells
			weight = "Heavy", -- the knockback (FeelTuning.weights.Heavy: 4 studs)
		},
		clips = {
			idle = "shotgunIdle",
			draw = "shotgunDraw",
			holster = "shotgunHolster",
			aim = "shotgunAim",
			aimStand = "shotgunAimStand",
			fire = "shotgunShot",
			fireStand = "shotgunShotStand",
			reload = "shotgunReload",
			signature = "bothBarrels",
			carry = "shotgunCarry",
		},
		prop = "shotgun",
		icon = "shotgun",
		pellets = 8,
		hipSpread = 7, -- the pellets' cone from the hip
		aimSpread = 4.5, -- and aimed
		aimZoom = 6, -- looser than the pistols' 10
		aimScale = 0.85,
		muzzle = Vector3.new(0.4, 0.82, -3.0), -- SG_GRIP plus the shotgun's tip, longguns.py
		minGap = 0.45, -- the shot clip is 0.6 s
	},
}

return Guns
