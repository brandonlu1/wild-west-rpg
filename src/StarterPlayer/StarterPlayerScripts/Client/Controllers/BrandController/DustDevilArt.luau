--[[
	BrandController.DustDevilArt: what the Dust Devil Brand looks like around
	the character (its shots are drawn by BrandController itself).

	Art direction, from the user (2026-11-30): "use flat anime colors, light
	that cutts off instead of fading, and keep everything moving". So here:

	  Flat      every piece is one solid colour, unlit (LightInfluence 0), with
	            no see-through gradient anywhere. Shapes come from the drawn
	            textures (Shared.Tables.VfxArt) and from tapering widths.
	  Cuts off  nothing fades out. Things end by snapping off (the ring, the
	            light) or by shrinking to a point (ribbons taper, dust puffs
	            shrink). The light is on at full or off, never dimming.
	  Moving    nothing sits still: the wind ribbons orbit and bob, the dust
	            spots orbit while their puffs tumble and climb, the ring
	            widens and turns for its whole short life.

	The pieces:
	  Ring     the drawn shock ring flat on the ground as the character lifts
	           off: widening and turning for a quarter of a second, then gone.
	  Burst    drawn dust thrown out from the feet at lift-off.
	  Ribbons  bands of wind circling the character between the ground and its
	           chest, a funnel that is tight at the ground and wide at the
	           top. Each is a Trail behind a point that orbits; it tapers to a
	           point at its tail. They start tight around the body as it rises
	           and open out as the spin starts.
	  Dust     drawn dust puffs kicked up from two spots circling on the
	           ground under the character, and two more circling at the
	           Brand's reach, which marks how far the shots carry.
	  Border   a dashed ring on the ground at the Brand's reach, so everyone
	           can see where the shots stop (user, 2026-11-30). Gold dashes
	           with a dark ink outline, so they read on sand, grass or rock.
	           The ring sweeps out from the character as it lifts off (the
	           warning: no shot lands before the ring is full size), the
	           dashes march round it for the whole spin, and it is gone the
	           instant the Brand ends. It follows the ground's height. The
	           server measures the reach across the ground too (BrandService),
	           so the ring is the real edge.
	  Light    one warm light on the character for the spin: full on as the
	           spin starts, off the instant it ends. Left out with flash
	           reduction on. (The shots' own blinks of light are left out too:
	           ten a second would be a strobe.)

	DustDevilArt.update(dt, now, folder, users) runs every frame: it starts,
	moves and ends the art for every one of `users` (players' characters and
	NPC models) whose Dust Devil is under way, from the attributes on the
	character or model (Shared.Movement.Brand).

	To build:
	  [ ] The Brand's burning sigil, drawn on a flipbook (Anime look page)
	  [ ] A baked flipbook for the funnel (a sprite sheet, 8x8 frames at most,
	      1024 pixels square at most), if the ribbons alone don't read
]]

local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local FeelTuning = require(ReplicatedStorage.Shared.Tables.FeelTuning)
local Movement = require(ReplicatedStorage.Shared.Movement)
local VfxArt = require(ReplicatedStorage.Shared.Tables.VfxArt)

local DustDevilArt = {}

local KEY = "DustDevil"

-- Every number and colour that shapes the look, in one place.
local LOOK = {
	colours = {
		sand = Color3.fromRGB(222, 190, 140),
		shade = Color3.fromRGB(176, 136, 92), -- sand in shadow
		cream = Color3.fromRGB(250, 238, 214),
		gold = Color3.fromRGB(255, 196, 80),
		ink = Color3.fromRGB(30, 22, 16), -- the outline
	},
	-- Each ribbon: how far up between the ground (0) and the character (1),
	-- studs from the middle, turns a second, studs wide, how far it bobs.
	-- Two arms each, on opposite sides.
	ribbons = {
		{ height = 0.1, radius = 1.9, turns = 2.6, width = 0.5, bob = 0.2, colour = "shade" },
		{ height = 0.42, radius = 2.8, turns = 2.1, width = 0.7, bob = 0.4, colour = "sand" },
		{ height = 0.76, radius = 3.7, turns = 1.7, width = 0.6, bob = 0.35, colour = "cream" },
		{ height = 1.12, radius = 3.1, turns = 2.3, width = 0.3, bob = 0.3, colour = "gold" },
	},
	ribbonSeconds = 0.17, -- how long a ribbon trails behind its point
	ribbonTight = 0.35, -- share of its radius a ribbon starts at, at lift-off
	bobRate = 6, -- radians a second
	-- Dust spots on the ground: under the character, and out at the Brand's reach.
	dust = {
		{ at = "inner", radius = 2.2, turns = 1.9, rate = 30, size = 1.7, colour = "sand" },
		{ at = "reach", radius = 0, turns = 0.7, rate = 18, size = 1.2, colour = "cream" },
	},
	-- The border at the Brand's reach: dashes round a circle on the ground.
	border = {
		dashes = 20,
		fill = 0.62, -- share of each dash's slot that is drawn; the rest is the gap
		turns = 0.1, -- turns a second the dashes march round (about 14 studs a second at 22 studs out)
		line = 0.45, -- studs across the gold line
		ink = 1.0, -- studs across the dark outline under it
		lift = 0.3, -- studs above the ground, so it doesn't sink into it
		slots = 48, -- the ground's height is sampled at this many points round the ring
		perFrame = 8, -- and this many of them are sampled again each frame
		probeUp = 14, -- each sample looks from this far above the ground under the character
		probeDown = 22, -- to this far below it
	},
	burst = { count = 18, size = 2.2 },
	ring = { from = 3, to = 16, seconds = 0.24, turns = 1.5 }, -- studs across, then gone
	light = { brightness = 2.2, range = 18 },
	reachDown = 16, -- studs below the character the ground is looked for
	late = 0.2, -- a lift-off noticed later than this gets no ring or burst
}
DustDevilArt.LOOK = LOOK

-- Someone who can use a Brand: a player's character or an NPC's model, and
-- where its "Power" attribute lives (the Player, or that same model).
export type User = { character: Model, owner: Instance }

type Ribbon = { top: Attachment, bottom: Attachment, trail: Trail, spec: any, phase: number }
type Spot = { spot: Attachment, emitter: ParticleEmitter, spec: any, phase: number }
type Dash = { from: Attachment, to: Attachment, ink: Beam, line: Beam }
type State = {
	started: number,
	character: Model,
	root: BasePart,
	brand: any,
	reach: number,
	params: RaycastParams, -- for finding the ground: skips the character and the effects
	groundY: number,
	groundAt: number,
	ribbons: { Ribbon },
	spots: { Spot },
	border: { Dash },
	heights: { number }, -- the ground's height round the border, one per LOOK.border.slots
	cursor: number, -- the last of those sampled
	light: Attachment?,
	live: boolean, -- false until everything has been put in place once
}
type Ring = { part: BasePart, at: Vector3, age: number }

local states: { [Model]: State } = {}
local rings: { Ring } = {}

local function smooth(u: number): number
	u = math.clamp(u, 0, 1)
	return u * u * (3 - 2 * u)
end

-- An attachment in Terrain (which sits at the origin, so its Position is its
-- place in the world).
local function spot(name: string): Attachment
	local a = Instance.new("Attachment")
	a.Name = name
	a.Parent = Workspace.Terrain
	return a
end

-- The drawn dust: the cloud picture in one flat colour, unlit, never
-- see-through. It swells, tumbles and climbs, then shrinks to nothing.
local function dustEmitter(colour: Color3, size: number, parent: Attachment): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Texture = VfxArt.smokePuff
	e.Color = ColorSequence.new(colour)
	e.LightInfluence = 0
	e.LightEmission = 0
	e.Transparency = NumberSequence.new(0)
	e.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, size * 0.35),
		NumberSequenceKeypoint.new(0.3, size),
		NumberSequenceKeypoint.new(1, 0),
	})
	e.Rotation = NumberRange.new(0, 360)
	e.RotSpeed = NumberRange.new(-220, 220)
	e.Lifetime = NumberRange.new(0.35, 0.55)
	e.Speed = NumberRange.new(4, 9)
	e.SpreadAngle = Vector2.new(35, 35)
	e.EmissionDirection = Enum.NormalId.Top
	e.Acceleration = Vector3.new(0, 5, 0)
	e.Drag = 3
	e.Rate = 0
	e.Enabled = false
	e.Parent = parent
	return e
end

-- Raycasts that look for the ground: past the character and every effect.
local function groundParams(character: Model): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local skip: { Instance } = { character }
	for _, name in { "Effects", "FeelEffects", "Hitboxes", "PlayerHitboxes" } do
		local folder = Workspace:FindFirstChild(name)
		if folder then
			table.insert(skip, folder)
		end
	end
	params.FilterDescendantsInstances = skip
	return params
end

-- The ground under a character (its height), or nil if there is none close.
local function groundUnder(root: BasePart, params: RaycastParams): number?
	local hit = Workspace:Raycast(root.Position, Vector3.new(0, -LOOK.reachDown, 0), params)
	return if hit then hit.Position.Y else nil
end

-- Is this part of somebody's body (a player or an NPC)? The border runs
-- along the ground under them, not over their heads.
local function isBody(part: Instance): boolean
	local model = part:FindFirstAncestorOfClass("Model")
	return model ~= nil and model:FindFirstChildOfClass("Humanoid") ~= nil
end

-- The ground's height where the border crosses `angle`, between the two
-- nearest samples.
local function heightAt(state: State, angle: number): number
	local slots = LOOK.border.slots
	local f = (angle / (2 * math.pi)) % 1 * slots
	local i = math.floor(f)
	local a = state.heights[i % slots + 1]
	local b = state.heights[(i + 1) % slots + 1]
	return a + (b - a) * (f - i)
end

-- Lift-off: the ring on the ground and a burst of dust.
local function liftOff(at: Vector3, folder: Instance)
	local r = LOOK.ring
	local part = Instance.new("Part")
	part.Name = "DustDevilRing"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.new(r.from, 0.05, r.from)
	part.CFrame = CFrame.new(at + Vector3.new(0, 0.08, 0))
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Top
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(256, 256)
	gui.LightInfluence = 0
	gui.Brightness = 1.6
	gui.Parent = part
	local image = Instance.new("ImageLabel")
	image.Size = UDim2.fromScale(1, 1)
	image.BackgroundTransparency = 1
	image.Image = VfxArt.shockRing
	image.ImageColor3 = LOOK.colours.cream
	image.Parent = gui
	part.Parent = folder
	table.insert(rings, { part = part, at = at + Vector3.new(0, 0.08, 0), age = 0 })

	local holder = spot("DustDevilBurst")
	holder.Position = at + Vector3.new(0, 0.3, 0)
	local burst = dustEmitter(LOOK.colours.sand, LOOK.burst.size, holder)
	burst.Speed = NumberRange.new(10, 17)
	burst.SpreadAngle = Vector2.new(80, 80)
	burst.Drag = 5
	burst:Emit(LOOK.burst.count)
	Debris:AddItem(holder, 1)
end

-- `owner`: where the "Power" attribute lives (the Player, or an NPC's model).
local function begin(owner: Instance, character: Model, brand: any, started: number, now: number, folder: Instance): State?
	local root = character:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") then
		return nil
	end
	local params = groundParams(character)
	local floor = groundUnder(root, params)
	local groundY = floor or (root.Position.Y - 3)
	local state: State = {
		started = started,
		character = character,
		root = root,
		brand = brand,
		reach = Brands.scaled(brand, owner:GetAttribute("Power")).radius,
		params = params,
		groundY = groundY,
		groundAt = now,
		ribbons = {},
		spots = {},
		border = {},
		heights = table.create(LOOK.border.slots, groundY),
		cursor = 0,
		light = nil,
		live = false,
	}

	-- The border: each dash is a gold line over a wider ink line, between two
	-- points on the ring.
	local b = LOOK.border
	for _ = 1, b.dashes do
		local from = spot("DustDevilBorder")
		local to = spot("DustDevilBorder")
		local function strip(width: number, colour: Color3, toward: number): Beam
			local beam = Instance.new("Beam")
			beam.Attachment0 = from
			beam.Attachment1 = to
			beam.FaceCamera = true
			beam.Segments = 1
			beam.Width0 = width
			beam.Width1 = width
			beam.Color = ColorSequence.new(colour)
			beam.Transparency = NumberSequence.new(0)
			beam.LightEmission = 0
			beam.LightInfluence = 0
			beam.ZOffset = toward -- studs toward the camera: the gold sits in front of the ink
			beam.Enabled = false
			beam.Parent = from
			return beam
		end
		table.insert(state.border, {
			from = from,
			to = to,
			ink = strip(b.ink, LOOK.colours.ink, 0),
			line = strip(b.line, LOOK.colours.gold, 0.25),
		})
	end

	for index, spec in LOOK.ribbons do
		for arm = 0, 1 do
			local top = spot("DustDevilRibbon")
			local bottom = spot("DustDevilRibbon")
			local trail = Instance.new("Trail")
			trail.Attachment0 = top
			trail.Attachment1 = bottom
			trail.FaceCamera = true
			trail.Lifetime = LOOK.ribbonSeconds
			trail.MinLength = 0.05
			trail.Color = ColorSequence.new(LOOK.colours[spec.colour])
			trail.Transparency = NumberSequence.new(0)
			-- A blunt nose at the point, widest just behind it, a long taper to the tail.
			trail.WidthScale = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.3),
				NumberSequenceKeypoint.new(0.12, 1),
				NumberSequenceKeypoint.new(1, 0),
			})
			trail.LightEmission = 0
			trail.LightInfluence = 0
			trail.Enabled = false
			trail.Parent = top
			table.insert(state.ribbons, {
				top = top,
				bottom = bottom,
				trail = trail,
				spec = spec,
				phase = arm * math.pi + index * 1.3,
			})
		end
	end

	for index, spec in LOOK.dust do
		for arm = 0, 1 do
			local holder = spot("DustDevilDust")
			local emitter = dustEmitter(LOOK.colours[spec.colour], spec.size, holder)
			emitter.Rate = spec.rate
			table.insert(state.spots, { spot = holder, emitter = emitter, spec = spec, phase = arm * math.pi + index * 0.9 })
		end
	end

	if floor and now - started < LOOK.late then
		liftOff(Vector3.new(root.Position.X, floor, root.Position.Z), folder)
	end
	return state
end

local function step(state: State, now: number, phase: string, inPhase: number)
	local root = state.root
	local position = root.Position
	if now - state.groundAt > 0.1 then
		state.groundAt = now
		local floor = groundUnder(root, state.params)
		if floor then
			state.groundY = floor
		end
	end
	local base = math.min(state.groundY, position.Y - 1)
	local span = position.Y - base
	local elapsed = now - state.started
	local open = if phase == "rise"
		then LOOK.ribbonTight + (1 - LOOK.ribbonTight) * smooth(inPhase / state.brand.riseSeconds)
		else 1

	for _, ribbon in state.ribbons do
		local spec = ribbon.spec
		local angle = ribbon.phase + 2 * math.pi * spec.turns * elapsed
		local radius = spec.radius * open
		local y = base + span * spec.height + spec.bob * math.sin(elapsed * LOOK.bobRate + ribbon.phase)
		local at = Vector3.new(position.X - math.sin(angle) * radius, y, position.Z - math.cos(angle) * radius)
		ribbon.top.Position = at + Vector3.new(0, spec.width / 2, 0)
		ribbon.bottom.Position = at - Vector3.new(0, spec.width / 2, 0)
	end

	for _, dust in state.spots do
		local spec = dust.spec
		local angle = dust.phase + 2 * math.pi * spec.turns * elapsed
		local radius = if spec.at == "reach" then state.reach else spec.radius * open
		dust.spot.Position = Vector3.new(position.X - math.sin(angle) * radius, base + 0.3, position.Z - math.cos(angle) * radius)
	end

	-- The border. It sweeps out from the character over the rise, then holds
	-- at the Brand's reach while the dashes march round it.
	local b = LOOK.border
	local out = state.reach * (if phase == "rise" then smooth(inPhase / state.brand.riseSeconds) else 1)
	-- The ground's height round the ring, a few points each frame. A body
	-- standing on the ring is looked past by keeping the height from before.
	for _ = 1, b.perFrame do
		state.cursor = state.cursor % b.slots + 1
		local angle = (state.cursor - 1) / b.slots * 2 * math.pi
		local from = Vector3.new(position.X - math.sin(angle) * out, base + b.probeUp, position.Z - math.cos(angle) * out)
		local hit = Workspace:Raycast(from, Vector3.new(0, -(b.probeUp + b.probeDown), 0), state.params)
		if hit == nil then
			state.heights[state.cursor] = base
		elseif not isBody(hit.Instance) then
			state.heights[state.cursor] = hit.Position.Y
		end
	end
	local slot = 2 * math.pi / b.dashes
	local march = 2 * math.pi * b.turns * elapsed
	for index, dash in state.border do
		local a0 = march + (index - 1) * slot
		local a1 = a0 + slot * b.fill
		dash.from.Position =
			Vector3.new(position.X - math.sin(a0) * out, heightAt(state, a0) + b.lift, position.Z - math.cos(a0) * out)
		dash.to.Position =
			Vector3.new(position.X - math.sin(a1) * out, heightAt(state, a1) + b.lift, position.Z - math.cos(a1) * out)
	end

	-- Switched on only once everything is where it belongs: a Trail or an
	-- emitter that is on while its point jumps into place draws the jump.
	if not state.live then
		state.live = true
		for _, ribbon in state.ribbons do
			ribbon.trail.Enabled = true
		end
		for _, dust in state.spots do
			dust.emitter.Enabled = true
		end
		for _, dash in state.border do
			dash.ink.Enabled = true
			dash.line.Enabled = true
		end
	end

	-- The light: full on for the spin. It is destroyed, not dimmed, at the end.
	if phase == "spin" and state.light == nil and not FeelTuning.settings.flashReduction then
		local holder = spot("DustDevilLight")
		local light = Instance.new("PointLight")
		light.Color = LOOK.colours.gold
		light.Brightness = LOOK.light.brightness
		light.Range = LOOK.light.range
		light.Shadows = false
		light.Parent = holder
		state.light = holder
	end
	if state.light then
		state.light.Position = position + Vector3.new(0, 1, 0)
	end
end

-- The end: the light and the border go this frame (the border is the edge of
-- the danger, so it must not outlast it); ribbons and dust stop being made,
-- and what is already out runs down to a point by itself.
local function finish(state: State)
	if state.light then
		state.light:Destroy()
		state.light = nil
	end
	for _, dash in state.border do
		dash.from:Destroy() -- its two lines go with it
		dash.to:Destroy()
	end
	table.clear(state.border)
	for _, ribbon in state.ribbons do
		ribbon.trail.Enabled = false
		Debris:AddItem(ribbon.top, 0.5)
		Debris:AddItem(ribbon.bottom, 0.5)
	end
	for _, dust in state.spots do
		dust.emitter.Enabled = false
		Debris:AddItem(dust.spot, 1)
	end
end

-- `users`: everyone who can use a Brand (BrandController.brandUsers): each
-- player's character and each tagged NPC model.
function DustDevilArt.update(dt: number, now: number, folder: Instance, users: { User })
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		local phase: string?, inPhase = nil, 0
		if brand and brand.key == KEY and started then
			phase, inPhase = Movement.Brand.phase(character, now)
		end

		local state = states[character]
		if state and (phase == nil or state.started ~= started) then
			finish(state)
			states[character] = nil
			state = nil
		end
		if phase and started and state == nil then
			state = begin(user.owner, character, brand, started, now, folder)
			if state then
				states[character] = state
			end
		end
		if state and phase then
			step(state, now, phase, inPhase)
		end
	end

	-- A character that is gone (respawned, removed, or its player left) ends its art.
	for character, state in states do
		if character.Parent == nil then
			finish(state)
			states[character] = nil
		end
	end

	local r = LOOK.ring
	for n = #rings, 1, -1 do
		local ring = rings[n]
		ring.age += dt
		local u = ring.age / r.seconds
		if u >= 1 then
			ring.part:Destroy() -- snapped off, not faded
			table.remove(rings, n)
		else
			-- Widens fast and slows, turning all the while.
			local across = r.from + (r.to - r.from) * (1 - (1 - u) ^ 3)
			ring.part.Size = Vector3.new(across, 0.05, across)
			ring.part.CFrame = CFrame.new(ring.at) * CFrame.Angles(0, 2 * math.pi * r.turns * ring.age, 0)
		end
	end
end

return DustDevilArt
