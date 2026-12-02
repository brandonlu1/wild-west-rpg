--!strict
--[[
	SnakeBossRenderer.Venom: the boss's venom volley on this device.

	The server sends each glob as it leaves the mouth (Glob1.., GlobAt1.. on
	the boss model: where it will land, and the server time it left). Each
	one seen is kept here until its puddle has dried, so the next volley
	writing over those attributes doesn't cut a puddle short.

	  Swell    while it rears back, and just before each glob, a glob swells
	           in its mouth
	  Flight   the glob arcs out to where it lands, two droplets trailing; a
	           red disc on the ground shows the spot until it lands
	  Splash   a ring and droplets thrown up where it lands (a splat)
	  Puddle   spreads, sits while it burns, then fades and shrinks away over
	           its last VOLLEY.fade seconds (user, 2026-12-02: "temporary
	           puddles on the ground that will persist for a few seconds
	           before fading away")
	Flat venom greens with hard edges, like the rattlesnakes' venom; the
	puddle's fade is the one soft thing, as asked.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SnakeBoss = require(ReplicatedStorage.Shared.Monsters.SnakeBoss)

local Venom = {}

local V = SnakeBoss.VOLLEY
local S = SnakeBoss.SCALE
local UP = Vector3.new(0, 1, 0)
local VENOM = Color3.fromRGB(150, 235, 70)
local VENOM_DARK = Color3.fromRGB(68, 138, 40)
local WARN = Color3.fromRGB(255, 72, 48)
local GLOB = 1.1 * S -- the glob's width: big enough to read and dodge from across the arena
local SPLASH_FOR = 0.3 -- seconds the splash shows
local SWELL_BEFORE = 0.25 -- seconds before each glob leaves that it swells in the mouth

type Glob = {
	to: Vector3,
	at: number, -- server time it left the mouth
	from: Vector3,
	ball: BasePart,
	drops: { BasePart },
	disc: BasePart,
	ring: BasePart,
	splash: { BasePart },
	rim: BasePart,
	puddle: BasePart,
	landed: boolean,
}

export type State = {
	globs: { [string]: Glob },
	swell: BasePart?,
}

-- Sounds the look plays for it: "spit" at the mouth, "splat" where one lands.
export type Play = (name: string, at: Vector3) -> ()

local function part(fx: Instance, shape: Enum.PartType, color: Color3): BasePart
	local p = Instance.new("Part")
	p.Shape = shape
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.Transparency = 1
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Size = Vector3.one
	p.Parent = fx
	return p
end

-- A flat disc lying on the ground at `at`.
local function disc(p: BasePart, at: Vector3, width: number, height: number)
	p.Size = Vector3.new(height, width, width)
	p.CFrame = CFrame.new(at) * CFrame.Angles(0, 0, math.pi / 2)
end

local function makeGlob(fx: Instance, to: Vector3, at: number, from: Vector3): Glob
	local drops, splash = {}, {}
	for _ = 1, 2 do
		table.insert(drops, part(fx, Enum.PartType.Ball, VENOM))
	end
	for _ = 1, 6 do
		table.insert(splash, part(fx, Enum.PartType.Ball, VENOM))
	end
	local ball = part(fx, Enum.PartType.Ball, VENOM)
	ball.CastShadow = true
	local warn = part(fx, Enum.PartType.Cylinder, WARN)
	return {
		to = to,
		at = at,
		from = from,
		ball = ball,
		drops = drops,
		disc = warn,
		ring = part(fx, Enum.PartType.Cylinder, VENOM),
		splash = splash,
		rim = part(fx, Enum.PartType.Cylinder, VENOM_DARK),
		puddle = part(fx, Enum.PartType.Cylinder, VENOM),
		landed = false,
	}
end

local function destroyGlob(g: Glob)
	for _, p in { g.ball, g.disc, g.ring, g.rim, g.puddle } do
		p:Destroy()
	end
	for _, list in { g.drops, g.splash } do
		for _, p in list do
			p:Destroy()
		end
	end
end

function Venom.new(): State
	return { globs = {}, swell = nil }
end

function Venom.destroy(v: State)
	for key, g in v.globs do
		destroyGlob(g)
		v.globs[key] = nil
	end
	if v.swell then
		v.swell:Destroy()
		v.swell = nil
	end
end

-- The glob `u` (0 to 1) of the way along its arc.
local function arc(g: Glob, u: number): Vector3
	u = math.clamp(u, 0, 1)
	local landing = g.to + UP * (GLOB * 0.5)
	local across = Vector3.new(g.to.X - g.from.X, 0, g.to.Z - g.from.Z).Magnitude
	local height = 1.5 * S + across * 0.18
	return g.from:Lerp(landing, u) + UP * (height * 4 * u * (1 - u))
end

local function draw(g: Glob, now: number, play: Play): boolean
	local age = now - g.at
	local u = age / V.flight
	if u < 1 then
		-- In the air, with its red disc on the ground.
		g.ball.Transparency = 0
		g.ball.Size = Vector3.one * GLOB
		g.ball.CFrame = CFrame.new(arc(g, u))
		for i, drop in g.drops do
			local lag = u - 0.08 * i
			drop.Transparency = if lag > 0 then 0 else 1
			if lag > 0 then
				drop.Size = Vector3.one * GLOB * (0.55 - 0.15 * i)
				drop.CFrame = CFrame.new(arc(g, lag))
			end
		end
		g.disc.Transparency = 0.45
		local width = V.radius * 2 * math.clamp(0.35 + u, 0.35, 1)
		disc(g.disc, g.to + UP * 0.16, width, 0.12)
		return true
	end
	if not g.landed then
		g.landed = true
		g.ball.Transparency = 1
		g.disc.Transparency = 1
		for _, drop in g.drops do
			drop.Transparency = 1
		end
		play("splat", g.to)
	end

	-- The splash: a ring and droplets for a moment.
	local since = age - V.flight
	local splashing = since < SPLASH_FOR
	g.ring.Transparency = if splashing then 0 else 1
	for i, drop in g.splash do
		drop.Transparency = if splashing then 0 else 1
		if splashing then
			local p = since / SPLASH_FOR
			local angle = (i / #g.splash) * 2 * math.pi + 0.4
			local out = Vector3.new(math.cos(angle), 0, math.sin(angle)) * (V.radius * 0.9 * p)
			drop.Size = Vector3.one * GLOB * 0.4 * (1 - 0.5 * p)
			drop.CFrame = CFrame.new(g.to + out + UP * ((2.2 * S) * 4 * p * (1 - p) + 0.2))
		end
	end
	if splashing then
		local p = since / SPLASH_FOR
		disc(g.ring, g.to + UP * 0.2, V.radius * 2 * (0.5 + 0.8 * p), 0.25 * (1 - p) + 0.05)
	end

	-- The puddle: spreads, sits while it burns, then fades and shrinks away.
	local left = V.puddleFor - since
	if left <= 0 then
		return false
	end
	local grow = math.clamp(since / 0.15, 0, 1)
	local fading = math.clamp(1 - left / V.fade, 0, 1)
	local width = V.puddleRadius * 2 * (0.35 + 0.65 * grow) * (1 - 0.4 * fading)
	g.puddle.Transparency = 0.15 + 0.85 * fading
	g.rim.Transparency = fading
	disc(g.rim, g.to + UP * 0.06, width + 0.4 * S, 0.1)
	disc(g.puddle, g.to + UP * 0.09, width, 0.1)
	return true
end

-- `mouth`: where globs leave (nil until the head has been placed). `t`:
-- seconds into the boss's state.
function Venom.update(v: State, model: Model, fx: Instance, now: number, state: string, t: number, mouth: Vector3?, play: Play)
	-- New globs from the server.
	for i = 1, SnakeBoss.MAX_GLOBS do
		local to = model:GetAttribute("Glob" .. i)
		local at = model:GetAttribute("GlobAt" .. i)
		if typeof(to) ~= "Vector3" or typeof(at) ~= "number" then
			continue
		end
		local key = `{i}:{math.floor(at * 1000)}`
		if v.globs[key] == nil and now < at + V.flight + V.puddleFor then
			local from = mouth or (to + UP * (6 * S))
			v.globs[key] = makeGlob(fx, to, at, from)
			if now - at < 0.3 then
				play("spit", from)
			end
		end
	end
	for key, g in v.globs do
		if not draw(g, now, play) then
			destroyGlob(g)
			v.globs[key] = nil
		end
	end

	-- The glob swelling in its mouth: rearing back, and just before each one leaves.
	local swelling = 0
	if state == "volley" and mouth then
		local count = (model:GetAttribute("GlobCount") :: number?) or V.count
		for i = 1, count do
			local leaves = SnakeBoss.globAt(i)
			local from = if i == 1 then leaves * 0.35 else leaves - SWELL_BEFORE
			if t >= from and t < leaves then
				swelling = math.max(swelling, (t - from) / (leaves - from))
			end
		end
	end
	if swelling > 0 then
		local swell = v.swell
		if swell == nil then
			swell = part(fx, Enum.PartType.Ball, VENOM)
			v.swell = swell
		end
		local p = swell :: BasePart
		p.Transparency = 0
		p.Size = Vector3.one * GLOB * (0.3 + 0.7 * swelling)
		p.CFrame = CFrame.new(mouth :: Vector3)
	elseif v.swell then
		v.swell:Destroy()
		v.swell = nil
	end
end

return Venom
