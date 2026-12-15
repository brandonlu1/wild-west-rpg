--!strict
--[[
	Snake: the shape, timings and hit points of the rattlesnakes (user,
	2026-12-01: "lets make a rattle snake monster. it will slither and will
	try to lunge and bite the player if they get too close. its melee attack
	will be a bite animation, and its special attack will be it lunges
	forwards and tries to bite ... two variants, regular and boss snake").

	Shared by the server (Server Npc/Snakes: where bites land) and devices
	(Client SnakeRenderer: what it looks like), like Shared.Monsters.Scorpion.
	Shapes are at scale 1; a kind scales them (Snake.kind(name); the model's
	`Variant` attribute names it).
	  Regular  a rattlesnake: rears up and rattles when you come near, bites
	           when you're close, lunges from further out
	  Boss     the Giant Rattlesnake: its own armoured body, rust red, a crown of
	           horns and a frill, plated and spiked down its back,
	           hits harder and lunges further

	Positions are in the BASE frame: the ground under the root, facing where
	the root faces (-Z ahead). The root is the neck's base: the head and neck
	are in front of it, the body trails behind along the path it took.

	States (`State`; `StateAt` = workspace:GetServerTimeNow() when it began):
	  roam   slithering about, or toward a player
	  bite   the melee: rears back, snaps down at BITE point, jaws shut on it
	  lunge  the special, a strike: coils back (a strip on the ground shows
	         where it will reach), then its body shoots OUT along the strip with
	         its jaws open, biting whoever is in the way. The snake does not
	         travel (user, 2026-12-01: "by lunge forward, i mean they would
	         extend their body, not a physical lunge forward"): its root stays
	         put, it lies stretched out a moment (the opening), then draws back
	  spit   the ranged attack (user, 2026-12-01: "can we add a "spitting
	         venom" attack to the snakes? or atleast the big snake"): rears
	         up with its head tipped back while a disc on the ground follows
	         the target (`SpitTo`), the disc stops following, it snaps its
	         head forward and a glob of venom arcs out and lands on the disc
	         (splash damage), leaving a puddle that burns whoever stands in
	         it (`PuddleAt`, `PuddleUntil` = server time it dries)
	  down   knocked out;  gone  hidden until it comes back
]]

local Snake = {}

Snake.TAG = "Snake"

-- The pit (Server Snakes): its home in WorldMap.Homes and the circle its
-- snakes keep to. Any snake (the boss's brood too) lets go of a player
-- LEASH_BEYOND past its home circle, and nobody further out is noticed.
Snake.LEASH_BEYOND = 26
local PIT_RADIUS = 32
Snake.PIT = { home = "Snakes", radius = PIT_RADIUS, leash = PIT_RADIUS + Snake.LEASH_BEYOND }

Snake.HULL = Vector3.new(2.8, 1.8, 4.4)
Snake.HIP_HEIGHT = 0.1
Snake.SEGMENTS = 28 -- body segments, neck to tail (SnakeMesh.radius gives each one's thickness); long and slim so it can coil (user, 2026-12-01)
Snake.NECK = 3 -- of them in front of the root: the raised neck
Snake.CHORD = 1.0 -- studs between spine joints
Snake.HITBOXES = { -- root space; the first box covers the coil round the neck (about 5 studs each way at scale 1)
	{ name = "Body", size = Vector3.new(9.0, 2.8, 9.0), offset = CFrame.new(0, 0.6, 1.0) },
	{ name = "Head", size = Vector3.new(2.4, 1.8, 2.8), offset = CFrame.new(0, 2.0, -2.8) },
	{ name = "Body", size = Vector3.new(3.0, 1.6, 10.0), offset = CFrame.new(0, 0, 10.5) },
	{ name = "Body", size = Vector3.new(2.6, 1.4, 10.0), offset = CFrame.new(0, 0, 20.0) },
}
Snake.BAR_HEIGHT = 4.6

-- The melee.
Snake.BITE = {
	turnUntil = 0.25,
	strike = 0.3, -- the head starts down
	hit = 0.42, -- jaws shut: damage here
	done = 0.95,
	point = Vector3.new(0, 0.7, -5.4),
	radius = 2.4,
}
-- The special.
Snake.LUNGE = {
	turnUntil = 0.5,
	launch = 0.65, -- the body shoots out
	land = 1.0, -- fully stretched; the jaws snap shut
	done = 1.8, -- stretched out, then drawn back in by here (the opening)
	distance = 12, -- how far the strike reaches out
	hitRadius = 2.4,
	head = Vector3.new(0, 0.7, -5.6), -- where it bites before it reaches out (Snake.lungeHead adds the reach)
}

-- The ranged attack.
Snake.SPIT = {
	turnUntil = 0.55, -- the disc follows the target until here, then stays put
	spit = 0.75, -- the glob leaves the mouth
	flight = 0.5, -- seconds in the air: it lands at spit + flight (splash damage)
	done = 1.5,
	range = 20, -- studs (scale 1) it spits from, at most
	radius = 3, -- the splash and the puddle (scale 1)
	puddleFor = 4, -- seconds the puddle lasts
	tick = 0.5, -- seconds between the puddle's burns
}

export type Variant = {
	npcType: string,
	scale: number,
	tempo: number,
	weave: number, -- how wide (and long) its slither is, on top of its size (user 2026-12-01: bigger snakes, bigger slithers)
	headUp: boolean, -- idle and coiled, it holds its head up (the Boss) instead of resting it on the coil (user 2026-12-02)
	biteDamage: number,
	lungeDamage: number,
	spits: boolean, -- only the Giant spits venom (user 2026-12-02: "only the mother snake can spit venom")
	spitDamage: number, -- the glob's splash
	puddleDamage: number, -- each burn standing in the puddle
	speed: number,
	wander: number,
	aggro: number, -- studs: it notices a player this close
	respawn: number,
	body: string, -- which Blender body (Tables.SnakeMesh): "snake" or "giant"
	eyeGlow: Color3,
	colors: { [string]: Color3 }, -- body (skin, skull), jaw (lips, jaw), mouth, fang, tongue (pits, pupils), rattle, horn, armour (dark diamonds, eye stripe, dark tail bands), rim (pale diamond borders, pale tail band)
}

Snake.VARIANTS = {
	Regular = {
		npcType = "Rattlesnake",
		scale = 0.85,
		tempo = 1,
		weave = 1,
		headUp = false,
		spits = false,
		biteDamage = 18,
		lungeDamage = 25,
		spitDamage = 10,
		puddleDamage = 3,
		speed = 11,
		wander = 4,
		aggro = 26,
		respawn = 12,
		body = "snake",
		eyeGlow = Color3.fromRGB(255, 170, 40),
		colors = {
			body = Color3.fromRGB(156, 122, 78),
			jaw = Color3.fromRGB(206, 184, 140),
			mouth = Color3.fromRGB(176, 70, 84),
			fang = Color3.fromRGB(240, 236, 224),
			tongue = Color3.fromRGB(50, 22, 28),
			rattle = Color3.fromRGB(184, 164, 120),
			horn = Color3.fromRGB(214, 200, 172),
			armour = Color3.fromRGB(88, 62, 44),
			rim = Color3.fromRGB(226, 208, 166),
		},
	} :: Variant,
	Boss = {
		npcType = "GiantRattlesnake",
		scale = 1.7,
		tempo = 0.9,
		weave = 1.3,
		headUp = true,
		spits = true,
		biteDamage = 32,
		lungeDamage = 45,
		spitDamage = 20,
		puddleDamage = 6,
		speed = 12,
		wander = 4,
		aggro = 38,
		respawn = 25,
		body = "giant",
		eyeGlow = Color3.fromRGB(255, 40, 24),
		colors = {
			body = Color3.fromRGB(128, 74, 44),
			jaw = Color3.fromRGB(150, 120, 96),
			mouth = Color3.fromRGB(150, 40, 48),
			fang = Color3.fromRGB(240, 236, 224),
			tongue = Color3.fromRGB(40, 16, 20),
			rattle = Color3.fromRGB(150, 130, 100),
			horn = Color3.fromRGB(214, 200, 172),
			armour = Color3.fromRGB(52, 40, 34),
			rim = Color3.fromRGB(190, 142, 98),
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
	biteReach: number, -- root to target: close enough for the bite to land
	lungeMin: number,
	lungeMax: number,
	spit: { turnUntil: number, spit: number, flight: number, done: number, radius: number, puddleFor: number, tick: number },
	spitMin: number, -- root to target: spits from this far ...
	spitMax: number, -- ... to this far
	bite: { turnUntil: number, strike: number, hit: number, done: number, point: Vector3, radius: number },
	lunge: { turnUntil: number, launch: number, land: number, done: number, distance: number, hitRadius: number, head: Vector3 },
}

local kinds: { [string]: Kind } = {}

function Snake.kind(name: string?): Kind
	local key = if name and Snake.VARIANTS[name] then name else "Regular"
	local cached = kinds[key]
	if cached then
		return cached
	end
	local v = Snake.VARIANTS[key]
	local s, pace = v.scale, 1 / v.tempo
	local hitboxes = {}
	for _, box in Snake.HITBOXES do
		table.insert(hitboxes, { name = box.name, size = box.size * s, offset = CFrame.new(box.offset.Position * s) })
	end
	local kind = table.clone(v) :: any
	kind.name = key
	kind.hull = Snake.HULL * s
	kind.hipHeight = Snake.HIP_HEIGHT * s
	kind.rootY = (Snake.HIP_HEIGHT + Snake.HULL.Y / 2) * s
	kind.barHeight = Snake.BAR_HEIGHT * s
	kind.hitboxes = hitboxes
	local b, l = Snake.BITE, Snake.LUNGE
	kind.bite = {
		turnUntil = b.turnUntil * pace,
		strike = b.strike * pace,
		hit = b.hit * pace,
		done = b.done * pace,
		point = b.point * s,
		radius = math.max(b.radius * s, 2),
	}
	kind.lunge = {
		turnUntil = l.turnUntil * pace,
		launch = l.launch * pace,
		land = l.land * pace,
		done = l.done * pace,
		distance = l.distance * s,
		hitRadius = math.max(l.hitRadius * s, 2.2),
		head = l.head * s,
	}
	kind.biteReach = 6.2 * s
	kind.lungeMin = 7.5 * s
	kind.lungeMax = (l.distance + 3) * s
	local sp = Snake.SPIT
	kind.spit = {
		turnUntil = sp.turnUntil * pace,
		spit = sp.spit * pace,
		flight = sp.flight,
		done = sp.done * pace,
		radius = math.max(sp.radius * s, 2.5),
		puddleFor = sp.puddleFor,
		tick = sp.tick,
	}
	kind.spitMin = 8 * s
	kind.spitMax = sp.range * s
	kinds[key] = kind
	return kind
end

function Snake.base(rootCFrame: CFrame, kind: Kind): CFrame
	return rootCFrame * CFrame.new(0, -kind.rootY, 0)
end

function Snake.bitePoint(rootCFrame: CFrame, kind: Kind): Vector3
	return Snake.base(rootCFrame, kind):PointToWorldSpace(kind.bite.point)
end

-- How far (studs) the strike reaches out, `t` seconds into the lunge state:
-- nothing while it coils back, shooting out to `distance` between launch and
-- land, held there, then drawn back in by `done`. The server bites along
-- this and devices draw it, so they agree.
function Snake.lungeExtend(kind: Kind, t: number): number
	local l = kind.lunge
	if t <= l.launch then
		return 0
	elseif t < l.land then
		local p = (t - l.launch) / (l.land - l.launch)
		return l.distance * (1 - (1 - p) * (1 - p))
	end
	local rest = math.clamp((t - l.land) / math.max(l.done - l.land, 1e-3), 0, 1)
	local pull = math.clamp((rest - 0.45) / 0.55, 0, 1)
	return l.distance * (1 - pull * pull * (3 - 2 * pull))
end

-- Where the head is, `t` seconds into the lunge state.
function Snake.lungeHead(rootCFrame: CFrame, kind: Kind, t: number): Vector3
	local reach = Snake.lungeExtend(kind, t)
	return Snake.base(rootCFrame, kind):PointToWorldSpace(kind.lunge.head + Vector3.new(0, 0, -reach))
end

return Snake
