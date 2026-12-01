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
	  DireWolf  the boss: a huge black wolf with bone spikes. Bites and
	            pounces like a wolf, and now and then howls: every wolf near
	            it is rallied for a while (faster, harder bites)

	Shared by the server (Server Npc/Canines) and devices (Client
	CanineRenderer); one body at scale 1, scaled per kind. Positions are in
	the BASE frame (ground under the root, -Z ahead), like the other monsters.

	States (`State`; `StateAt` = workspace:GetServerTimeNow() when it began):
	  roam    trotting about, circling, stalking, darting, running away
	  bite    the melee: draws back, snaps forward, jaws shut on BITE point
	  pounce  crouches (a red circle on the ground where it will land:
	          the `PounceTo` attribute), leaps, lands and bites
	  howl    (Dire Wolf) rears its head up and howls; rallies the pack
	  down / gone   knocked out / hidden until it comes back
	Other attributes: Variant, Mood ("calm", "stalk", "flee"), Rally (a
	server time until which it is rallied).
]]

local Canine = {}

Canine.TAG = "Canine"

-- The skeleton (scale 1): must match tools/monsters/canine.py.
Canine.NECK_ROOT = Vector3.new(0, 3.55, -2.0)
Canine.HEAD_REST = Vector3.new(0, 4.25, -2.75)
Canine.SHOULDER = Vector3.new(0.62, 3.05, -1.55) -- right; the left mirrors x
Canine.HIP = Vector3.new(0.62, 3.05, 1.65)
Canine.TAIL_ROOT = Vector3.new(0, 3.45, 2.35)
Canine.FRONT = { 1.55, 1.45 }
Canine.HIND = { 1.5, 1.45 }
Canine.HOCK = 1.0
Canine.PAW_H = 0.22
Canine.TAIL = { 1.3, 1.5 }
Canine.FEET = { front = Vector3.new(0.68, 0, -1.75), hind = Vector3.new(0.7, 0, 1.85) } -- right side

Canine.HULL = Vector3.new(2.0, 2.4, 5.2)
Canine.HIP_HEIGHT = 1.4
Canine.HITBOXES = { -- root space
	{ name = "Body", size = Vector3.new(2.6, 2.6, 5.4), offset = CFrame.new(0, 0.4, 0.2) },
	{ name = "Head", size = Vector3.new(1.5, 1.6, 2.4), offset = CFrame.new(0, 1.5, -3.8) },
	{ name = "Body", size = Vector3.new(2.4, 2.2, 4.6), offset = CFrame.new(0, -1.5, 0) }, -- the legs
}
Canine.BAR_HEIGHT = 3.2

Canine.BITE = { turnUntil = 0.2, snap = 0.22, hit = 0.32, done = 0.7, point = Vector3.new(0, 1.4, -4.9), radius = 2.2 }
Canine.POUNCE = { turnUntil = 0.45, launch = 0.55, flight = 0.5, done = 1.6, radius = 3.0, min = 7, max = 16 }
Canine.HOWL = { rally = 0.7, done = 1.8, radius = 45, lasts = 6, speed = 1.4, damage = 1.25 }

export type Variant = {
	npcType: string,
	scale: number,
	tempo: number,
	style: string, -- "coyote" (circle, dart in, run out) or "wolf" (stalk, bite, pounce)
	biteDamage: number,
	pounceDamage: number?,
	howls: boolean,
	spikes: boolean,
	speed: number,
	wander: number,
	aggro: number,
	respawn: number,
	eyeGlow: Color3,
	colors: { [string]: Color3 }, -- coat, dark, pale, tooth, bone
}

Canine.VARIANTS = {
	Coyote = {
		npcType = "Coyote",
		scale = 0.7,
		tempo = 1.3,
		style = "coyote",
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
			dark = Color3.fromRGB(118, 86, 56),
			pale = Color3.fromRGB(226, 206, 170),
			tooth = Color3.fromRGB(240, 236, 224),
			bone = Color3.fromRGB(214, 200, 172),
		},
	} :: Variant,
	Wolf = {
		npcType = "Wolf",
		scale = 1,
		tempo = 1,
		style = "wolf",
		biteDamage = 14,
		pounceDamage = 20,
		howls = false,
		spikes = false,
		speed = 16,
		wander = 6,
		aggro = 45,
		respawn = 14,
		eyeGlow = Color3.fromRGB(255, 214, 60),
		colors = {
			coat = Color3.fromRGB(122, 120, 118),
			dark = Color3.fromRGB(78, 76, 78),
			pale = Color3.fromRGB(196, 192, 184),
			tooth = Color3.fromRGB(240, 236, 224),
			bone = Color3.fromRGB(214, 200, 172),
		},
	} :: Variant,
	DireWolf = {
		npcType = "DireWolf",
		scale = 1.6,
		tempo = 0.9,
		style = "wolf",
		biteDamage = 26,
		pounceDamage = 38,
		howls = true,
		spikes = true,
		speed = 17,
		wander = 6,
		aggro = 55,
		respawn = 25,
		eyeGlow = Color3.fromRGB(255, 40, 24),
		colors = {
			coat = Color3.fromRGB(46, 44, 46),
			dark = Color3.fromRGB(28, 26, 28),
			pale = Color3.fromRGB(110, 104, 100),
			tooth = Color3.fromRGB(240, 236, 224),
			bone = Color3.fromRGB(214, 200, 172),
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
	pounce: { turnUntil: number, launch: number, flight: number, land: number, done: number, radius: number, min: number, max: number },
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
		done = p.done * pace + p.flight - 0.5,
		radius = math.max(p.radius * s, 2.6),
		min = p.min * s,
		max = p.max * s,
	}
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

return Canine
