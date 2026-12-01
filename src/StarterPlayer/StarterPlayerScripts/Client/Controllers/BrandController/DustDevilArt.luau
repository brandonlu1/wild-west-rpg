--[[
	BrandController.DustDevilArt: what the Dust Devil Brand looks like around
	the character (its shots are drawn by BrandController itself).

	Art direction, from the user (2026-11-30 and 12-01): "use flat anime
	colors, light that cutts off instead of fading, and keep everything
	moving"; "give every particle one color that draws flat colors: three
	tones"; "get rid of the small particles". So here:

	  Flat      every strand is ONE solid colour from three tones (light, mid,
	            dark), drawn unlit by a Highlight fill, with the ink outline
	            from the same Highlight. No shading, no see-through.
	  Cuts off  nothing fades out. Strands shrink to a point and are gone; the
	            ring, the border and the light snap off.
	  Moving    nothing sits still: every strand orbits the dome's middle,
	            bobs, and lives a short life (snaps in, rides, shrinks away,
	            comes back somewhere else round the dome).

	The pieces:
	  Dome     wind whirls built in Blender (tools/vfx/dust_devil_dome.py,
	           previewed with the user 2026-12-01) and loaded by ArtService
	           into ReplicatedStorage.Art.dustDevilDome. Where each sits and
	           how it moves is Shared.Tables.DustDevilDome. Its edge is the
	           Brand's reach (scaled when Power grows the reach), centred on
	           the ground under the character. It sweeps up from small as the
	           character lifts.
	           Each tone is one Model with one Highlight (3 per Dust Devil:
	           Roblox shows at most 31 Highlights at a time).
	  Ring     three light crescents flat on the ground where the character
	           lifted off, widening and turning for a quarter of a second.
	  End      when the Brand ends: one frame-length flash with every strand
	           light (left out with flash reduction on), then the strands whip
	           outward and up and shrink to points. Then the dome is gone.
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
	           reduction on.

	On the caster's own screen, strands that come within LOOK.dome.nearCamera
	studs of the camera are hidden, so the wall doesn't sweep across the aim.

	Until ArtService has loaded the meshes (a moment after a server starts),
	a Dust Devil draws only its border and light.

	DustDevilArt.update(dt, now, folder, users) runs every frame: it starts,
	moves and ends the art for every one of `users` (players' characters and
	NPC models) whose Dust Devil is under way, from the attributes on the
	character or model (Shared.Movement.Brand).

	To build:
	  [ ] The Brand's burning sigil
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local DustDevilDome = require(ReplicatedStorage.Shared.Tables.DustDevilDome)
local FeelTuning = require(ReplicatedStorage.Shared.Tables.FeelTuning)
local Movement = require(ReplicatedStorage.Shared.Movement)

local DustDevilArt = {}

local KEY = "DustDevil"
local TAU = 2 * math.pi
local HIDDEN = CFrame.new(0, -10000, 0) -- where a strand waits while it is gone

-- Every number and colour that shapes the look, in one place.
local LOOK = {
	-- The three tones: every strand is one of them.
	tones = {
		light = Color3.fromRGB(250, 238, 214), -- cream
		mid = Color3.fromRGB(222, 190, 140), -- sand
		dark = Color3.fromRGB(176, 136, 92), -- shade
	},
	colours = {
		gold = Color3.fromRGB(255, 196, 80),
		ink = Color3.fromRGB(30, 22, 16), -- the outline
	},
	dome = {
		growFrom = 0.15, -- share of full size the dome starts at, at lift-off
		lifeIn = 0.15, -- share of a strand's life spent snapping in
		lifeOut = 0.86, -- share of its life after which it shrinks away
		flash = 1 / 12, -- seconds every strand is light when the Brand ends
		breakSeconds = 0.22, -- seconds each strand takes to whip away
		stagger = 0.015, -- seconds between the five waves of the break
		breakOut = 0.5, -- share of its distance from the middle it flies out
		breakUp = 3, -- studs it climbs
		breakTurn = 2, -- extra radians it turns
		hideBelow = 0.03, -- a strand smaller than this share of itself is gone
		nearCamera = 6, -- studs: on the caster's screen, closer strands are hidden
		-- Frames a second to step the motion at, for the held-frame anime
		-- look ("on twos" = 12). nil: smooth.
		stepRate = nil :: number?,
	},
	ring = { seconds = 0.24, from = 1.5, to = 8, turns = 1.5 }, -- scale of the crescents (1 = 2 studs across)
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
	light = { brightness = 2.2, range = 18 },
	reachDown = 16, -- studs below the character the ground is looked for
	late = 0.2, -- a lift-off noticed later than this gets no ring
}
DustDevilArt.LOOK = LOOK

-- Someone who can use a Brand: a player's character or an NPC's model, and
-- where its "Power" attribute lives (the Player, or that same model).
export type User = { character: Model, owner: Instance }

type Piece = { part: MeshPart, spec: DustDevilDome.Piece }
type Dome = {
	holder: Folder,
	pieces: { Piece },
	highlights: { [string]: Highlight },
	ringAt: Vector3?, -- where the character lifted off (nil: no ring)
	centre: Vector3, -- the dome's middle on the ground, as last seen
	flashing: boolean,
	parts: { BasePart }, -- reused every frame for BulkMoveTo
	cframes: { CFrame },
}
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
	dome: Dome?,
	mine: boolean, -- the local player's own Dust Devil
	endedAt: number?, -- when the Brand ended (the break runs from here)
	border: { Dash },
	heights: { number }, -- the ground's height round the border, one per LOOK.border.slots
	cursor: number, -- the last of those sampled
	light: Attachment?,
	live: boolean, -- false until everything has been put in place once
}

local states: { [Model]: State } = {}
local ending: { State } = {} -- Brands that have ended, their domes breaking apart

local function smooth(u: number): number
	u = math.clamp(u, 0, 1)
	return u * u * (3 - 2 * u)
end

local function easeOut(u: number): number
	u = math.clamp(u, 0, 1)
	return 1 - (1 - u) ^ 3
end

-- A steady random number in 0..1 for a strand's nth life: where round the
-- dome it comes back.
local function hash01(a: number, b: number): number
	local x = math.sin(a * 12.9898 + b * 78.233) * 43758.5453
	return x - math.floor(x)
end

-- An attachment in Terrain (which sits at the origin, so its Position is its
-- place in the world).
local function spot(name: string): Attachment
	local a = Instance.new("Attachment")
	a.Name = name
	a.Parent = Workspace.Terrain
	return a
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

-- The dome: a copy of every strand, one Model per tone with its Highlight.
-- nil while ArtService hasn't loaded the meshes yet.
local function buildDome(folder: Instance, centre: Vector3, ringAt: Vector3?): Dome?
	local art = ReplicatedStorage:FindFirstChild("Art")
	local source = art and art:FindFirstChild("dustDevilDome")
	if source == nil then
		return nil
	end
	local holder = Instance.new("Folder")
	holder.Name = "DustDevilDome"
	local groups: { [string]: Model } = {}
	local highlights: { [string]: Highlight } = {}
	for tone, colour in LOOK.tones do
		local model = Instance.new("Model")
		model.Name = tone
		local highlight = Instance.new("Highlight")
		highlight.FillColor = colour
		highlight.FillTransparency = 0
		highlight.OutlineColor = LOOK.colours.ink
		highlight.OutlineTransparency = 0
		highlight.DepthMode = Enum.HighlightDepthMode.Occluded
		highlight.Parent = model
		model.Parent = holder
		groups[tone] = model
		highlights[tone] = highlight
	end
	local dome: Dome = {
		holder = holder,
		pieces = {},
		highlights = highlights,
		ringAt = ringAt,
		centre = centre,
		flashing = false,
		parts = {},
		cframes = {},
	}
	for _, spec in DustDevilDome.pieces do
		if spec.kind == "ring" and ringAt == nil then
			continue
		end
		local template = source:FindFirstChild(spec.name)
		if template == nil or not template:IsA("MeshPart") then
			continue
		end
		local part = template:Clone()
		-- The Highlight draws the flat colour; this is what shows if Roblox
		-- runs out of Highlights.
		part.Color = LOOK.tones[spec.tone]
		part.Material = Enum.Material.SmoothPlastic
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.CFrame = HIDDEN
		part.Parent = groups[spec.tone]
		table.insert(dome.pieces, { part = part, spec = spec })
	end
	holder.Parent = folder
	return dome
end

-- A strand's life: its size now (0 to 1) and how far round the dome its
-- current life is turned.
local function life(spec: DustDevilDome.Piece, t: number): (number, number)
	local d = LOOK.dome
	local c = t / (spec.period :: number) + (spec.off :: number)
	local n = math.floor(c)
	local cyc = c - n
	local s = if cyc < d.lifeIn
		then easeOut(cyc / d.lifeIn)
		elseif cyc > d.lifeOut then 1 - (cyc - d.lifeOut) / (1 - d.lifeOut)
		else 1
	return s, hash01(spec.seed, n) * TAU
end

-- Moves every strand. Returns true once the dome has fully broken apart.
local function moveDome(state: State, now: number): boolean
	local dome = state.dome :: Dome
	local d = LOOK.dome
	local elapsed = now - state.started
	if d.stepRate then
		elapsed = math.floor(elapsed * d.stepRate) / d.stepRate
	end
	-- The dome's edge is the Brand's reach, so it grows when Power grows the
	-- reach (the meshes are made for DustDevilDome.radius).
	local grow = (d.growFrom + (1 - d.growFrom) * easeOut(elapsed / state.brand.riseSeconds))
		* (state.reach / DustDevilDome.radius)

	-- The end: a flash, then the break.
	local flashOn = not FeelTuning.settings.flashReduction
	local since = if state.endedAt then now - state.endedAt else nil
	local flashing = since ~= nil and flashOn and since < d.flash
	local broken = if since == nil then nil else since - (if flashOn then d.flash else 0)

	if state.root.Parent then
		dome.centre = Vector3.new(state.root.Position.X, math.min(state.groundY, state.root.Position.Y - 1), state.root.Position.Z)
	end
	local centre = dome.centre
	local camera = if state.mine and Workspace.CurrentCamera then Workspace.CurrentCamera.CFrame.Position else nil

	local parts, cframes = dome.parts, dome.cframes
	table.clear(parts)
	table.clear(cframes)
	for _, piece in dome.pieces do
		local spec = piece.spec
		local cf, scale
		if spec.kind == "ring" then
			local r = LOOK.ring
			local u = elapsed / r.seconds
			local ringAt = dome.ringAt
			if u >= 1 or ringAt == nil then
				scale = 0
			else
				local across = r.from + (r.to - r.from) * easeOut(u)
				local turn = spec.seed * 2.09 + TAU * r.turns * elapsed
				local at = CFrame.Angles(0, turn, 0) * spec.at
				-- outward with the width; its height off the ground stays put
				cf = CFrame.new(ringAt + Vector3.new(at.X * across, at.Y, at.Z * across)) * CFrame.Angles(0, turn, 0)
				scale = across
			end
		else
			local s, jump = life(spec, elapsed)
			local turn = jump + TAU * (spec.speed :: number) * elapsed
			local at = CFrame.Angles(0, turn, 0) * spec.at
			local bob = (spec.bob :: number) * math.sin(elapsed * (spec.bobRate :: number) + spec.seed)
			if broken and broken >= 0 then
				local u = math.clamp((broken - (spec.seed % 5) * d.stagger) / d.breakSeconds, 0, 1)
				at = Vector3.new(at.X * (1 + d.breakOut * u), at.Y + d.breakUp * u, at.Z * (1 + d.breakOut * u))
				turn += d.breakTurn * u
				s *= 1 - u
			end
			local position = centre + at * grow + Vector3.new(0, bob, 0)
			cf = CFrame.new(position) * CFrame.Angles(0, turn, 0)
			scale = s * grow
		end
		local part = piece.part
		if scale < d.hideBelow or (camera and cf and (cf.Position - camera).Magnitude < d.nearCamera) then
			cf = HIDDEN
		else
			-- The ring widens without thickening; strands scale all over.
			local size = if spec.kind == "ring"
				then Vector3.new(spec.size.X * scale, spec.size.Y, spec.size.Z * scale)
				else spec.size * scale
			part.Size = Vector3.new(math.max(size.X, 0.001), math.max(size.Y, 0.001), math.max(size.Z, 0.001))
		end
		table.insert(parts, part)
		table.insert(cframes, cf :: CFrame)
	end
	Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)

	if flashing ~= dome.flashing then
		dome.flashing = flashing
		for tone, highlight in dome.highlights do
			highlight.FillColor = if flashing then LOOK.tones.light else LOOK.tones[tone]
		end
	end
	return broken ~= nil and broken > d.breakSeconds + 4 * d.stagger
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
	local localPlayer = Players.LocalPlayer
	local state: State = {
		started = started,
		character = character,
		root = root,
		brand = brand,
		reach = Brands.scaled(brand, owner:GetAttribute("Power")).radius,
		params = params,
		groundY = groundY,
		groundAt = now,
		dome = nil,
		mine = localPlayer ~= nil and localPlayer.Character == character,
		endedAt = nil,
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

	local centre = Vector3.new(root.Position.X, groundY, root.Position.Z)
	local ringAt = if floor and now - started < LOOK.late then Vector3.new(root.Position.X, floor, root.Position.Z) else nil
	state.dome = buildDome(folder, centre, ringAt)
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
	local elapsed = now - state.started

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

	-- Switched on only once everything is where it belongs: a Beam that is
	-- on while its points jump into place draws the jump.
	if not state.live then
		state.live = true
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
-- the danger, so it must not outlast it). The dome keeps going a moment
-- longer to flash and break apart; a backup timer removes it even if
-- something stops it from finishing.
local function finish(state: State, now: number)
	if state.light then
		state.light:Destroy()
		state.light = nil
	end
	for _, dash in state.border do
		dash.from:Destroy() -- its two lines go with it
		dash.to:Destroy()
	end
	table.clear(state.border)
	local dome = state.dome
	if dome then
		state.endedAt = now
		Debris:AddItem(dome.holder, 1)
		table.insert(ending, state)
	end
end

-- `users`: everyone who can use a Brand (BrandController.brandUsers): each
-- player's character and each tagged NPC model.
function DustDevilArt.update(_dt: number, now: number, folder: Instance, users: { User })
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
			finish(state, now)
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
			if state.dome then
				moveDome(state, now)
			end
		end
	end

	-- A character that is gone (respawned, removed, or its player left) ends its art.
	for character, state in states do
		if character.Parent == nil then
			finish(state, now)
			states[character] = nil
		end
	end

	-- Domes breaking apart after their Brand ended.
	for n = #ending, 1, -1 do
		local state = ending[n]
		local dome = state.dome :: Dome
		if dome.holder.Parent == nil or moveDome(state, now) then
			dome.holder:Destroy()
			table.remove(ending, n)
		end
	end
end

return DustDevilArt
