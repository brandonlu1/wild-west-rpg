--!strict
--[[
	Canine: the shape, timings and hit points of the coyotes and wolves (user,
	2026-12-01: "make another one for coyotes and wolves please. coyotes will
	only have one variant but wolves will have two"). How they fight was left
	open; my choice, as two packs:

	  Coyote    small, quick and weak, in a pack. They circle a player and
	            take turns darting in for a snap bite, then run back out; a
	            badly hurt one runs away
	  Wolf      big; stalks in, bites up close and pounces from further out
	            (crouches, leaps, lands on where you were)
	  DireWolf  the boss: a huge hunched desert monster wolf with a mane,
	            ribs showing and bone spikes. Bites and
	            pounces like a wolf, and now and then howls: every wolf near
	            it is rallied for a while (faster, harder bites)

	Shared by the server (Server Npc/Canines) and devices (Client
	CanineRenderer); one body at scale 1, scaled per kind. Positions are in
	the BASE frame (ground under the root, -Z ahead), like the other monsters.

	States (`State`; `StateAt` = workspace:GetServerTimeNow() when it began):
	  roam    trotting about, circling, stalking, darting, running away
	  bite    the melee: draws back, snaps forward, jaws shut on BITE point
	  pounce  crouches (a red circle on the ground where it will land:
	          the `PounceTo` attribute), leaps, lands and bites. It aims
	          PAST the player, so the player is in its path (user
	          2026-12-02: "the lunge should be longer, and should be aiming
	          behind the player, with the player in the way of the path");
	          its jaws meeting a player in flight is a latch
	  latch   clamped on a player's leg (`LatchOn` = the player's UserId,
	          `LatchSide` = which side of them it hangs off, in the player's
	          own frame): bites every LATCH.tick and drags them down to
	          LATCH.slow of their speed (the character's `SpeedScale`
	          attribute, read by Shared.Movement.Momentum) until LATCH.hold
	          runs out or the player dashes or rolls free
	  howl    (Dire Wolf) rears its head up and howls; rallies the pack
	  down / gone   knocked out / hidden until it comes back
	Other attributes: Variant, Mood ("calm", "stalk", "flee"), Rally (a
	server time until which it is rallied).
]]

local Canine = {}

Canine.TAG = "Canine"

-- The dens (Server Canines): each one's home in WorldMap.Homes, the circle
-- its pack wanders and its floor's colour. A chase gives up LEASH_BEYOND past
-- the den's edge, and nobody further than `leash` from its centre is noticed.
Canine.LEASH_BEYOND = 28
export type Den = { home: string, radius: number, leash: number, color: Color3 }
local function den(home: string, radius: number, color: Color3): Den
	return { home = home, radius = radius, leash = radius + Canine.LEASH_BEYOND, color = color }
end
Canine.DENS = {
	coyote = den("Coyotes", 30, Color3.fromRGB(214, 180, 128)),
	wolf = den("Wolves", 32, Color3.fromRGB(176, 160, 132)),
	direWolf = den("DireWolf", 32, Color3.fromRGB(176, 160, 132)),
}

Canine.HULL = Vector3.new(2.0, 2.4, 5.2)
Canine.HIP_HEIGHT = 1.4
Canine.HITBOXES = { -- root space
	{ name = "Body", size = Vector3.new(2.6, 2.6, 5.4), offset = CFrame.new(0, 0.4, 0.2) },
	{ name = "Head", size = Vector3.new(1.5, 1.6, 2.4), offset = CFrame.new(0, 1.5, -3.8) },
	{ name = "Body", size = Vector3.new(2.4, 2.2, 4.6), offset = CFrame.new(0, -1.5, 0) }, -- the legs
}
Canine.BAR_HEIGHT = 3.2

Canine.BITE = { turnUntil = 0.2, snap = 0.22, hit = 0.32, done = 0.7, point = Vector3.new(0, 1.4, -4.9), radius = 2.2 }
-- past: studs (scale 1) beyond where the player will be when it lands (the
-- player is in its way; user 2026-12-02: "aiming for a few feet behind the
-- player"); it re-aims through the crouch until turnUntil. A miss: it skids
-- on for `slide` seconds keeping `keep` of its flight speed (easing to a
-- stop), swinging round to face them (user: "slide a little and turn their
-- body").
Canine.POUNCE = { turnUntil = 0.45, launch = 0.55, flight = 0.55, done = 1.6, radius = 3.0, min = 9, max = 30, past = 6, slide = 0.5, keep = 0.4 }
-- hold: seconds it hangs on at most; tick: seconds between bites; slow: the
-- share of their speed a player keeps (two or more on them: slow * 0.7).
Canine.LATCH = { hold = 2.6, tick = 0.5, slow = 0.4 }
Canine.HOWL = { rally = 0.7, done = 1.8, radius = 45, lasts = 6, speed = 1.4, damage = 1.25 }

export type Variant = {
	npcType: string,
	scale: number,
	tempo: number,
	style: string, -- "coyote" (circle, dart in, run out) or "wolf" (stalk, bite, pounce)
	body: string, -- which Blender body (Tables.CanineMesh): "coyote", "wolf" or "dire"
	biteDamage: number,
	pounceDamage: number?,
	latchDamage: number?, -- per LATCH.tick while it hangs on a leg
	howls: boolean,
	spikes: boolean,
	speed: number,
	wander: number,
	aggro: number,
	respawn: number,
	eyeGlow: Color3,
	colors: { [string]: Color3 }, -- coat (the fur's base, under the fur texture), pale (jaw), tooth, bone, claw, tip (the coyote's tail tip), pupil
}

Canine.VARIANTS = {
	Coyote = {
		npcType = "Coyote",
		scale = 0.7,
		tempo = 1.3,
		style = "coyote",
		body = "coyote",
		biteDamage = 8,
		howls = false,
		spikes = false,
		speed = 17,
		wander = 6,
		aggro = 40,
		respawn = 10,
		eyeGlow = Color3.fromRGB(255, 176, 40),
		colors = {
			coat = Color3.fromRGB(178, 136, 88),
			pale = Color3.fromRGB(170, 136, 100),
			tooth = Color3.fromRGB(240, 236, 224),
			bone = Color3.fromRGB(214, 200, 172),
			claw = Color3.fromRGB(44, 38, 34),
			pupil = Color3.fromRGB(12, 10, 10), -- the Pupils piece (wolf.py v4); the iris is the glowing Eyes piece
			tip = Color3.fromRGB(38, 32, 28),
		},
	} :: Variant,
	Wolf = {
		npcType = "Wolf",
		scale = 1,
		tempo = 1,
		style = "wolf",
		body = "wolf",
		biteDamage = 14,
		pounceDamage = 20,
		latchDamage = 5,
		howls = false,
		spikes = false,
		speed = 16,
		wander = 6,
		aggro = 45,
		respawn = 14,
		eyeGlow = Color3.fromRGB(255, 214, 60),
		colors = {
			coat = Color3.fromRGB(122, 120, 118),
			pale = Color3.fromRGB(112, 108, 104),
			tooth = Color3.fromRGB(240, 236, 224),
			bone = Color3.fromRGB(214, 200, 172),
			claw = Color3.fromRGB(44, 38, 34),
			pupil = Color3.fromRGB(12, 10, 10), -- the Pupils piece (wolf.py v4); the iris is the glowing Eyes piece
			tip = Color3.fromRGB(38, 32, 28),
		},
	} :: Variant,
	DireWolf = {
		npcType = "DireWolf",
		scale = 1.6,
		tempo = 0.9,
		style = "wolf",
		body = "dire",
		biteDamage = 26,
		pounceDamage = 38,
		latchDamage = 9,
		howls = true,
		spikes = true,
		speed = 17,
		wander = 6,
		aggro = 55,
		respawn = 25,
		eyeGlow = Color3.fromRGB(255, 40, 24),
		colors = {
			coat = Color3.fromRGB(124, 92, 62),
			pale = Color3.fromRGB(86, 66, 50),
			tooth = Color3.fromRGB(240, 236, 224),
			bone = Color3.fromRGB(214, 200, 172),
			claw = Color3.fromRGB(44, 38, 34),
			pupil = Color3.fromRGB(12, 10, 10), -- the Pupils piece (wolf.py v4); the iris is the glowing Eyes piece
			tip = Color3.fromRGB(38, 32, 28),
		},
	} :: Variant,
}

export type Kind = Variant & {
	name: string,
	hull: Vector3,
	hipHeight: number,
	rootY: number,
	barHeight: number,
	hitboxes: { { name: string, size: Vector3, offset: CFrame } },
	biteReach: number,
	bite: { turnUntil: number, snap: number, hit: number, done: number, point: Vector3, radius: number },
	pounce: { turnUntil: number, launch: number, flight: number, land: number, done: number, radius: number, min: number, max: number, past: number, slide: number, keep: number },
	latch: { hold: number, tick: number, slow: number },
	howl: { rally: number, done: number },
}

local kinds: { [string]: Kind } = {}

function Canine.kind(name: string?): Kind
	local key = if name and Canine.VARIANTS[name] then name else "Wolf"
	local cached = kinds[key]
	if cached then
		return cached
	end
	local v = Canine.VARIANTS[key]
	local s, pace = v.scale, 1 / v.tempo
	local hitboxes = {}
	for _, box in Canine.HITBOXES do
		table.insert(hitboxes, { name = box.name, size = box.size * s, offset = CFrame.new(box.offset.Position * s) })
	end
	local kind = table.clone(v) :: any
	kind.name = key
	kind.hull = Canine.HULL * s
	kind.hipHeight = Canine.HIP_HEIGHT * s
	kind.rootY = (Canine.HIP_HEIGHT + Canine.HULL.Y / 2) * s
	kind.barHeight = Canine.BAR_HEIGHT * s
	kind.hitboxes = hitboxes
	kind.biteReach = 5.6 * s
	local b, p, h = Canine.BITE, Canine.POUNCE, Canine.HOWL
	kind.bite = {
		turnUntil = b.turnUntil * pace,
		snap = b.snap * pace,
		hit = b.hit * pace,
		done = b.done * pace,
		point = b.point * s,
		radius = math.max(b.radius * s, 1.8),
	}
	kind.pounce = {
		turnUntil = p.turnUntil * pace,
		launch = p.launch * pace,
		flight = p.flight,
		land = p.launch * pace + p.flight,
		done = p.done * pace + p.flight - 0.5 + p.slide * 0.6, -- (a beat after the skid, facing them)
		radius = math.max(p.radius * s, 2.6),
		min = p.min * s,
		max = p.max * s,
		past = p.past * s,
		slide = p.slide,
		keep = p.keep,
	}
	kind.latch = table.clone(Canine.LATCH)
	kind.howl = { rally = h.rally * pace, done = h.done * pace }
	kinds[key] = kind
	return kind
end

function Canine.base(rootCFrame: CFrame, kind: Kind): CFrame
	return rootCFrame * CFrame.new(0, -kind.rootY, 0)
end

function Canine.bitePoint(rootCFrame: CFrame, kind: Kind): Vector3
	return Canine.base(rootCFrame, kind):PointToWorldSpace(kind.bite.point)
end

-- Latched: the base frame that puts its jaws on the player's near leg, hanging
-- off `side` of them (a flat direction in the player's root frame, from the
-- player toward the wolf). `groundY`: the ground under the player.
function Canine.latchBase(playerRoot: CFrame, side: Vector3, kind: Kind, groundY: number): CFrame
	local out = playerRoot:VectorToWorldSpace(side)
	out = Vector3.new(out.X, 0, out.Z)
	out = if out.Magnitude > 1e-3 then out.Unit else -playerRoot.LookVector
	local at = Vector3.new(playerRoot.Position.X, groundY, playerRoot.Position.Z)
		+ out * (0.55 - kind.bite.point.Z)
	return CFrame.lookAt(at, at - out)
end

return Canine
