--[[
	BrandController.RoundupArt: what the Roundup Legendary looks like
	(Tables.Brands Roundup). User, 2026-12-01: "a lasso that is huge and
	grabs everything in the center".

	All on the clock the server catches with (Movement.Brand.lassoStage):
	  swing    the loop whirls over the shooter's head, growing, a gold rope
	           from the right hand to it; wind lines spin round it
	  flying   the loop flies out in an arc to where it lands
	           (Movement.Brand.loopCentre), opening to the full radius; a
	           marching dashed ring marks the ground it will catch
	  cinch    it drops and snaps shut on the middle: dust kicked inward,
	           a gold shock ring, the rope pulled taut
	  hold     a tight coil round the bundle, jittering as they struggle;
	           the rope twangs
	  slam     hauled up, a hang, then slammed (Movement.Brand.slamHeight):
	           a big burst, two flat shock rings and a ring of dust where it
	           lands (Movement.Brand.SLAM_HIT of the way through)

	RoundupArt.update(dt, now, folder, users) runs every frame.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local Movement = require(ReplicatedStorage.Shared.Movement)
local LegendFx = require(script.Parent.LegendFx)

local RoundupArt = {}

local TAU = 2 * math.pi
local HIDDEN = CFrame.new(0, -10000, 0)

local LOOK = {
	rope = Color3.fromRGB(255, 214, 92),
	ropeHot = Color3.fromRGB(255, 250, 214),
	ropeWidth = 0.45,
	loopBits = 28, -- pieces of rope round the loop
	loopThick = 0.55,
	whirlRadius = 4.5, -- the loop over the head, at its widest
	whirlHeight = 4.2, -- above BrandAt (the feet)
	whirlSpin = 13, -- radians a second
	flyHeight = 10, -- the top of the throw's arc
	bundleRadius = 2.6, -- the coil round the catch
	ring = Color3.fromRGB(255, 226, 120),
	warn = Color3.fromRGB(255, 196, 64),
	dust = { Color3.fromRGB(222, 190, 136), Color3.fromRGB(156, 116, 72), Color3.fromRGB(250, 232, 190) },
	wind = Color3.fromRGB(255, 246, 220),
	windBits = 6,
}

type User = { character: Model, owner: Instance }
type State = {
	started: number,
	character: Model,
	brand: any,
	holder: Folder,
	at: Vector3,
	aim: Vector3,
	ground: number,
	centre: Vector3,
	reach: number,
	loop: { BasePart },
	wind: { BasePart },
	handSpot: Attachment,
	loopSpot: Attachment,
	rope: Beam,
	warn: LegendFx.DashRing,
	stage: string?,
	slammed: boolean,
	dustAt: number,
}

local states: { [Model]: State } = {}

local function build(user: User, brand: any, started: number, folder: Instance): State?
	local character = user.character
	local at, aim = Movement.Brand.origin(character)
	if at == nil then
		return nil
	end
	local holder = Instance.new("Folder")
	holder.Name = "Roundup"
	local reach = Brands.scaled(brand, user.owner:GetAttribute("Power")).radius
	local centre = Movement.Brand.loopCentre(brand, at, aim)
	local ground = LegendFx.groundY(centre)
	centre = Vector3.new(centre.X, ground, centre.Z)

	local loop = {}
	for i = 1, LOOK.loopBits do
		table.insert(loop, LegendFx.part({
			Name = "Loop",
			Material = Enum.Material.Neon,
			Color = if i % 4 == 0 then LOOK.ropeHot else LOOK.rope, -- a twist in the rope
			Size = Vector3.new(LOOK.loopThick, LOOK.loopThick, 1),
			CFrame = HIDDEN,
			Parent = holder,
		}))
	end
	local wind = {}
	for _ = 1, LOOK.windBits do
		table.insert(wind, LegendFx.part({
			Name = "Wind",
			Material = Enum.Material.Neon,
			Color = LOOK.wind,
			Size = Vector3.new(0.12, 0.12, 3),
			CFrame = HIDDEN,
			Parent = holder,
		}))
	end

	-- the rope: a Beam from the right hand to the loop, sagging while slack
	local hand = character:FindFirstChild("RightHand")
	local handSpot = Instance.new("Attachment")
	handSpot.Name = "RopeHand"
	handSpot.Parent = if hand and hand:IsA("BasePart") then hand else Workspace.Terrain
	local loopSpot = Instance.new("Attachment")
	loopSpot.Name = "RopeLoop"
	loopSpot.Parent = Workspace.Terrain
	local rope = Instance.new("Beam")
	rope.Attachment0 = handSpot
	rope.Attachment1 = loopSpot
	rope.FaceCamera = true
	rope.Segments = 12
	rope.Width0 = LOOK.ropeWidth
	rope.Width1 = LOOK.ropeWidth
	rope.Color = ColorSequence.new(LOOK.rope)
	rope.Transparency = NumberSequence.new(0)
	rope.LightEmission = 0.4
	rope.LightInfluence = 0
	rope.Enabled = false
	rope.Parent = holder

	local warn = LegendFx.dashRing(24, LOOK.warn, 0.5)

	holder.Parent = folder
	return {
		started = started,
		character = character,
		brand = brand,
		holder = holder,
		at = at,
		aim = aim,
		ground = ground,
		centre = centre,
		reach = reach,
		loop = loop,
		wind = wind,
		handSpot = handSpot,
		loopSpot = loopSpot,
		rope = rope,
		warn = warn,
		stage = nil,
		slammed = false,
		dustAt = 0,
	}
end

-- Lays the loop's pieces round a circle: `centre`, `radius`, turned `spin`,
-- tipped by `tilt` (a CFrame rotation; identity lies flat). `wobble` makes
-- the rope ripple.
local function placeLoop(state: State, centre: Vector3, radius: number, spin: number, tilt: CFrame, wobble: number, t: number)
	local n = #state.loop
	local parts, cframes = table.create(n), table.create(n)
	local chord = TAU * radius / n * 1.15
	for i, part in state.loop do
		local a0 = spin + (i - 1) / n * TAU
		local a1 = a0 + TAU / n
		local r0 = radius + math.sin(a0 * 3 + t * 20) * wobble
		local r1 = radius + math.sin(a1 * 3 + t * 20) * wobble
		local p0 = centre + tilt:VectorToWorldSpace(Vector3.new(math.cos(a0) * r0, 0, math.sin(a0) * r0))
		local p1 = centre + tilt:VectorToWorldSpace(Vector3.new(math.cos(a1) * r1, 0, math.sin(a1) * r1))
		part.Size = Vector3.new(LOOK.loopThick, LOOK.loopThick, math.max(chord, 0.3))
		table.insert(parts, part)
		table.insert(cframes, CFrame.lookAt((p0 + p1) / 2, p1))
	end
	Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
end

local function hideAll(state: State)
	for _, p in state.loop do
		p.CFrame = HIDDEN
	end
	for _, p in state.wind do
		p.CFrame = HIDDEN
	end
	state.rope.Enabled = false
	state.warn:show(false)
end

local function step(state: State, dt: number, now: number)
	local brand = state.brand
	local elapsed = now - state.started
	local stage, u = Movement.Brand.lassoStage(brand, elapsed)
	local entered = stage ~= state.stage
	state.stage = stage
	if stage == nil then
		hideAll(state)
		return
	end
	local over = state.at + Vector3.new(0, LOOK.whirlHeight, 0)
	local flatTilt = CFrame.new()

	-- the warning ring from the throw until it lands
	if stage == "swing" or stage == "flying" then
		state.warn:show(elapsed >= (brand.drawSeconds or 0))
		state.warn:place(state.centre + Vector3.new(0, 0.2, 0), state.reach, elapsed * 1.4)
	else
		state.warn:show(false)
	end

	local loopCentre: Vector3
	if stage == "swing" then
		-- whirling over the head, growing as the arm opens up
		local grow = math.clamp(u * 1.6, 0.25, 1)
		local spin = elapsed * LOOK.whirlSpin
		local tilt = CFrame.Angles(math.rad(12), 0, math.rad(-8)) -- leaning out like a real loop
		loopCentre = over + Vector3.new(0, math.sin(elapsed * LOOK.whirlSpin) * 0.25, 0)
		placeLoop(state, loopCentre, LOOK.whirlRadius * grow, spin, tilt, 0.15, elapsed)
		-- wind lines spinning round it
		for i, w in state.wind do
			local a = -spin * 0.8 + i / #state.wind * TAU
			local r = LOOK.whirlRadius * grow + 1.4
			local p = over + Vector3.new(math.cos(a) * r, -0.4 + (i % 3) * 0.4, math.sin(a) * r)
			local along = Vector3.new(-math.sin(a), 0, math.cos(a))
			w.CFrame = CFrame.lookAt(p, p + along)
		end
		state.rope.CurveSize0 = 0
		state.rope.CurveSize1 = 0
	elseif stage == "flying" then
		for _, w in state.wind do
			w.CFrame = HIDDEN
		end
		-- an arc out to the landing, opening from the whirl to the full reach
		local e = 1 - (1 - u) * (1 - u)
		local flat = over:Lerp(state.centre, e)
		loopCentre = flat + Vector3.new(0, 4 * LOOK.flyHeight * e * (1 - e) * (1 - e * 0.5), 0)
		local radius = LOOK.whirlRadius + (state.reach - LOOK.whirlRadius) * e
		local tilt = CFrame.Angles(math.rad(25 * (1 - e)), 0, 0)
		placeLoop(state, loopCentre, radius, elapsed * 6, tilt, 0.3, elapsed)
		state.rope.CurveSize0 = -3 * (1 - e)
		state.rope.CurveSize1 = 2 * (1 - e)
		if entered then
			LegendFx.ring(over, 10, LOOK.ring, false, 0.55) -- the release crack
		end
	elseif stage == "cinch" then
		-- snapping shut on the middle (fast at the end)
		local e = u * u
		loopCentre = state.centre + Vector3.new(0, 0.4, 0)
		local radius = state.reach + (LOOK.bundleRadius - state.reach) * e
		placeLoop(state, loopCentre, radius, elapsed * 3, flatTilt, 0.4 * (1 - e), elapsed)
		state.rope.CurveSize0 = 0
		state.rope.CurveSize1 = 0
		if entered then
			LegendFx.ring(state.centre + Vector3.new(0, 0.6, 0), state.reach * 2.2, LOOK.ring, true, 0.5)
		end
		-- dust kicked up where the rope drags
		if now >= state.dustAt then
			state.dustAt = now + 0.03
			local a = math.random() * TAU
			LegendFx.puff(state.centre + Vector3.new(math.cos(a) * radius, 1, math.sin(a) * radius), 4.5, LOOK.dust, 0.6)
		end
	elseif stage == "hold" then
		-- a tight coil round the bundle, jittering as they fight it
		local jitter = Vector3.new(math.sin(elapsed * 47) * 0.15, 0.6 + 0.6 * u, math.cos(elapsed * 39) * 0.15)
		loopCentre = state.centre + jitter + Vector3.new(0, 1.2, 0)
		placeLoop(state, loopCentre, LOOK.bundleRadius, elapsed * 2, flatTilt, 0.12, elapsed)
		state.rope.CurveSize0 = math.sin(elapsed * 40) * 0.6 -- the rope twangs
		state.rope.CurveSize1 = 0
		if entered then
			LegendFx.burst(loopCentre, 6, LOOK.ring, Color3.new(1, 1, 1))
		end
	else -- slam
		local height = Movement.Brand.slamHeight(brand, u)
		loopCentre = state.centre + Vector3.new(0, 2 + height, 0)
		placeLoop(state, loopCentre, LOOK.bundleRadius, elapsed * 2, flatTilt, 0.1, elapsed)
		state.rope.CurveSize0 = 0
		state.rope.CurveSize1 = 0
		if not state.slammed and u >= Movement.Brand.SLAM_HIT then
			state.slammed = true
			local spot = state.centre + Vector3.new(0, 1.5, 0)
			LegendFx.burst(spot, 16, LOOK.ring, Color3.new(1, 1, 1), 0.6)
			LegendFx.ring(state.centre + Vector3.new(0, 0.4, 0), 26, LOOK.ring, true, 0.6)
			LegendFx.ring(state.centre + Vector3.new(0, 0.5, 0), 40, LOOK.ropeHot, true, 0.8)
			for i = 1, 10 do
				local a = i / 10 * TAU
				LegendFx.puff(state.centre + Vector3.new(math.cos(a) * 5, 1.2, math.sin(a) * 5), 8, LOOK.dust, 0.9)
			end
		end
	end

	state.loopSpot.WorldPosition = loopCentre
	state.rope.Enabled = true
	state.rope.Color = ColorSequence.new(if stage == "hold" and math.floor(elapsed * 14) % 2 == 0 then LOOK.ropeHot else LOOK.rope)
end

local function finish(state: State)
	state.warn:destroy()
	state.handSpot:Destroy()
	state.loopSpot:Destroy()
	state.holder:Destroy()
end

function RoundupArt.update(dt: number, now: number, folder: Instance, users: { User })
	local seen: { [Model]: boolean } = {}
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		local live = false
		if brand ~= nil and brand.kind == "lasso" and started ~= nil then
			live = (Movement.Brand.lassoStage(brand, now - started)) ~= nil
		end
		local state = states[character]
		if state and (not live or state.started ~= started) then
			finish(state)
			states[character] = nil
			state = nil
		end
		if live and state == nil then
			state = build(user, brand, started :: number, folder)
			states[character] = state
		end
		if state then
			seen[character] = true
			step(state, dt, now)
		end
	end
	for character, state in states do
		if not seen[character] then
			finish(state)
			states[character] = nil
		end
	end
end

return RoundupArt
