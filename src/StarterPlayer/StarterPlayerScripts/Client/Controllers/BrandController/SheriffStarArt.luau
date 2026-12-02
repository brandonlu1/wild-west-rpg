--[[
	BrandController.SheriffStarArt: what the Sheriff's Star Legendary looks
	like (Tables.Brands SheriffStar). The badge off the chest, grown huge and
	thrown like a buzzsaw: out, grinding in place dragging everyone in, and
	back to the hand (a Genshin-style held skill, cowboy flavoured).

	All on the clock the server cuts with (Movement.Brand.starAt):
	  Wind-up  the badge on the chest flashes gold, a ring snaps round it
	  out      the star (Art.sheriffStar, LegendaryArtTable) spins out flat,
	           a gold streak trailing either side of it
	  grind    it spins faster in place, tipped a little, wobbling: sparks
	           thrown off it, a dashed ring marching inward at the pull
	           radius (it drags NPCs in), shock rings every so often
	  back     it flies home to the thrower's chest, caught in a burst

	SheriffStarArt.update(dt, now, folder, users) runs every frame.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local LegendaryArtTable = require(ReplicatedStorage.Shared.Tables.LegendaryArtTable)
local Movement = require(ReplicatedStorage.Shared.Movement)
local VfxArt = require(ReplicatedStorage.Shared.Tables.VfxArt)
local LegendFx = require(script.Parent.LegendFx)

local SheriffStarArt = {}

local TAU = 2 * math.pi
local HIDDEN = CFrame.new(0, -10000, 0)
local ART = LegendaryArtTable.sheriffStar

local LOOK = {
	gold = Color3.fromRGB(255, 196, 56),
	bright = Color3.fromRGB(255, 244, 176),
	bronze = Color3.fromRGB(196, 120, 40),
	core = Color3.fromRGB(255, 255, 236),
	streak = Color3.fromRGB(255, 216, 96),
	spark = Color3.fromRGB(255, 236, 150),
	pull = Color3.fromRGB(255, 206, 80),
	spinOut = 22, -- radians a second flying
	spinGrind = 40,
	tilt = math.rad(14), -- grinding, it leans into the wobble
	sparkEvery = 0.04,
	ringEvery = 0.35,
}

type User = { character: Model, owner: Instance }
type State = {
	started: number,
	character: Model,
	brand: any,
	holder: Folder,
	at: Vector3,
	aim: Vector3,
	scale: number,
	pieces: { { part: BasePart, base: CFrame } },
	carrier: BasePart, -- an invisible part the trails ride on
	trails: { Trail },
	pull: LegendFx.DashRing,
	spin: number,
	stage: string?,
	thrown: boolean,
	caught: boolean,
	flashed: boolean,
	sparkAt: number,
	ringAt: number,
}

local states: { [Model]: State } = {}

local function chest(character: Model, fallback: Vector3): Vector3
	local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("HumanoidRootPart")
	return if torso and torso:IsA("BasePart") then torso.Position else fallback
end

local function build(user: User, brand: any, started: number, folder: Instance): State?
	local character = user.character
	local at, aim = Movement.Brand.origin(character)
	if at == nil then
		return nil
	end
	local holder = Instance.new("Folder")
	holder.Name = "SheriffStar"
	local reach = Brands.scaled(brand, user.owner:GetAttribute("Power")).radius
	-- the star grows with the reach (Power), from its drawn size at the base reach
	local scale = math.max(0.6, reach / math.max(brand.radius or reach, 1)) * 1.25

	local pieces = {}
	for _, spec in ART.pieces do
		local part = LegendFx.mesh("sheriffStar", spec.name)
		if part then
			part.Size = spec.size * scale
			if spec.kind == "blade" then
				part.Color = LOOK.gold
			elseif spec.kind == "balls" then
				part.Color = LOOK.bright
				part.Material = Enum.Material.Neon
			elseif spec.kind == "ring" then
				part.Color = LOOK.bronze
			else
				part.Color = LOOK.core
				part.Material = Enum.Material.Neon
			end
			part.CFrame = HIDDEN
			part.Parent = holder
			table.insert(pieces, { part = part, base = CFrame.new(spec.at * scale) })
		end
	end

	local carrier = LegendFx.part({ Name = "StarCarrier", Size = Vector3.new(0.2, 0.2, 0.2), Transparency = 1, CFrame = HIDDEN, Parent = holder })
	local trails = {}
	for _, side in { -1, 1 } do
		local a0 = Instance.new("Attachment")
		a0.Position = Vector3.new(side * ART.radius * scale * 0.95, 0.25, 0)
		a0.Parent = carrier
		local a1 = Instance.new("Attachment")
		a1.Position = Vector3.new(side * ART.radius * scale * 0.55, -0.25, 0)
		a1.Parent = carrier
		local trail = Instance.new("Trail")
		trail.Attachment0 = a0
		trail.Attachment1 = a1
		trail.Texture = VfxArt.LEGENDARY.streak
		trail.TextureMode = Enum.TextureMode.Stretch
		trail.Lifetime = 0.22
		trail.MinLength = 0.05
		trail.FaceCamera = false
		trail.Color = ColorSequence.new(LOOK.streak)
		trail.Transparency = NumberSequence.new(0) -- the streak's own shape thins it, no fade
		trail.LightEmission = 0.5
		trail.LightInfluence = 0
		trail.Enabled = false
		trail.Parent = carrier
		table.insert(trails, trail)
	end

	holder.Parent = folder
	return {
		started = started,
		character = character,
		brand = brand,
		holder = holder,
		at = at,
		aim = aim,
		scale = scale,
		pieces = pieces,
		carrier = carrier,
		trails = trails,
		pull = LegendFx.dashRing(20, LOOK.pull, 0.4),
		spin = 0,
		stage = nil,
		thrown = false,
		caught = false,
		flashed = false,
		sparkAt = 0,
		ringAt = 0,
	}
end

local function placeStar(state: State, frame: CFrame)
	local parts, cframes = table.create(#state.pieces), table.create(#state.pieces)
	for i, piece in state.pieces do
		-- the ring and core turn against the blade: it reads as spinning even still
		local turn = if i >= 3 then CFrame.Angles(0, -state.spin * 1.6, 0) else CFrame.new()
		table.insert(parts, piece.part)
		table.insert(cframes, frame * piece.base * turn)
	end
	Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
end

local function step(state: State, dt: number, now: number)
	local brand = state.brand
	local elapsed = now - state.started
	local character = state.character
	local home = chest(character, state.at + Vector3.new(0, Movement.Brand.STAR_HEIGHT, 0))
	local pos, stage = Movement.Brand.starAt(brand, elapsed, state.at, state.aim, home)

	-- the wind-up: the badge on the chest flashes
	if not state.flashed and elapsed >= (brand.drawSeconds or 0) then
		state.flashed = true
		LegendFx.burst(home + state.aim * 0.6, 4, LOOK.gold, LOOK.core)
		LegendFx.ring(home + state.aim * 0.6, 7, LOOK.bright, false, 0.55)
	end

	if pos == nil then
		for _, piece in state.pieces do
			piece.part.CFrame = HIDDEN
		end
		for _, trail in state.trails do
			trail.Enabled = false
		end
		state.pull:show(false)
		if state.thrown and not state.caught then
			-- home: caught in a burst
			state.caught = true
			LegendFx.burst(home, 6, LOOK.gold, LOOK.core)
			LegendFx.ring(home, 9, LOOK.bright, false, 0.55)
		end
		return
	end

	if not state.thrown then
		state.thrown = true
		LegendFx.ring(pos, 10, LOOK.bright, false, 0.5) -- off the hand with a crack
	end
	local entered = stage ~= state.stage
	state.stage = stage

	local spinRate = if stage == "grind" then LOOK.spinGrind else LOOK.spinOut
	state.spin = (state.spin + spinRate * dt) % TAU
	local tilt = if stage == "grind"
		then CFrame.Angles(math.sin(elapsed * 9) * LOOK.tilt, 0, math.cos(elapsed * 9) * LOOK.tilt)
		else CFrame.new()
	local facing = CFrame.lookAt(pos, pos + state.aim)
	placeStar(state, facing * tilt * CFrame.Angles(0, state.spin, 0))
	state.carrier.CFrame = facing -- the trails stay level across the flight
	for _, trail in state.trails do
		trail.Enabled = stage ~= "grind"
	end

	if stage == "grind" then
		if entered then
			LegendFx.ring(pos, 18, LOOK.bright, true, 0.55)
			LegendFx.burst(pos, 8, LOOK.gold, LOOK.core)
		end
		-- the pull: a dashed ring at the pull radius, marching, sliding inward
		local pullRadius = brand.pullRadius or 14
		local breathe = 1 - (elapsed * 1.5 % 1) * 0.35
		local ground = LegendFx.groundY(pos)
		state.pull:show(true)
		state.pull:place(Vector3.new(pos.X, ground + 0.2, pos.Z), pullRadius * breathe, elapsed * 3)
		-- sparks thrown off the tips
		if now >= state.sparkAt then
			state.sparkAt = now + LOOK.sparkEvery
			local a = math.random() * TAU
			local r = ART.radius * state.scale
			LegendFx.burst(pos + Vector3.new(math.cos(a) * r, math.random() * 0.6, math.sin(a) * r), 2.2, LOOK.spark, LOOK.core)
		end
		if now >= state.ringAt then
			state.ringAt = now + LOOK.ringEvery
			LegendFx.ring(Vector3.new(pos.X, ground + 0.3, pos.Z), 14, LOOK.pull, true, 0.55)
		end
	else
		state.pull:show(false)
	end
end

local function finish(state: State)
	state.pull:destroy()
	state.holder:Destroy()
end

function SheriffStarArt.update(dt: number, now: number, folder: Instance, users: { User })
	local seen: { [Model]: boolean } = {}
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		local live = false
		if brand ~= nil and brand.kind == "star" and started ~= nil then
			local elapsed = now - started
			live = elapsed >= 0 and elapsed < Brands.lasts(brand) + 0.1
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

return SheriffStarArt
