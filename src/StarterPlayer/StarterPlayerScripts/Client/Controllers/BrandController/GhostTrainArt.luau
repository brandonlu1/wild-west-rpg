--[[
	BrandController.GhostTrainArt: what the Ghost Train Legendary looks like
	(Tables.Brands GhostTrain). User, 2026-12-01: "one that runs a massive
	anime ghost train forwards"; legendaries "pretty OP and ... accompanied by
	cool anime VFX".

	  Track    through the charge, two glowing rails and their sleepers snap
	           out from behind the shooter down the aim, a stretch at a time
	  Portal   a spinning ring of green ghost fire stands across the track
	           trainBehind studs back; ghost smoke pours round it
	  Whistle  the shot (the start of "fire"): a white burst and a torn ring
	           up where the pistol points
	  Train    the locomotive (Art.ghostTrain, placed by LegendaryArtTable)
	           bursts out of the portal and runs down the track on the same
	           clock the server hits with (Movement.Brand.trainNose); wheels
	           and rods turning, rumbling, ghost smoke pouring from the stack,
	           dust under the wheels, the face's eyes flashing
	  End      past the end of the line it cuts off in a burst of smoke, and
	           the track with it (light cuts off, it never fades)

	GhostTrainArt.update(dt, now, folder, users) runs every frame.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local LegendaryArtTable = require(ReplicatedStorage.Shared.Tables.LegendaryArtTable)
local Movement = require(ReplicatedStorage.Shared.Movement)
local LegendFx = require(script.Parent.LegendFx)

local GhostTrainArt = {}

local TAU = 2 * math.pi
local HIDDEN = CFrame.new(0, -10000, 0)
local ART = LegendaryArtTable.ghostTrain

local LOOK = {
	body = Color3.fromRGB(40, 200, 168),
	bodyClear = 0.3, -- see-through: it is a ghost
	trim = Color3.fromRGB(196, 255, 236),
	dark = Color3.fromRGB(18, 96, 92),
	eye = Color3.fromRGB(255, 250, 196),
	eyeFlash = Color3.fromRGB(255, 255, 255),
	rail = Color3.fromRGB(120, 255, 214),
	sleeper = Color3.fromRGB(26, 140, 120),
	gauge = 5.2, -- studs between the rails
	sleeperEvery = 3.2,
	smoke = { Color3.fromRGB(150, 255, 220), Color3.fromRGB(40, 170, 150), Color3.fromRGB(235, 255, 248) },
	dust = { Color3.fromRGB(214, 182, 128), Color3.fromRGB(150, 112, 70), Color3.fromRGB(246, 226, 184) },
	portalRadius = 8,
	portalBits = 20,
	smokeEvery = 0.05, -- seconds between stack puffs
	dustEvery = 0.08,
	behindExtra = 34, -- the track starts this far behind the portal (the train sits there before it comes)
	runOn = 30, -- studs the train runs past the end of the line before it cuts off
}

type User = { character: Model, owner: Instance }
type State = {
	started: number,
	character: Model,
	brand: any,
	holder: Folder,
	at: Vector3,
	aim: Vector3,
	right: Vector3,
	reach: number,
	ground: number,
	rails: { BasePart },
	sleepers: { { part: BasePart, along: number } },
	portal: { BasePart },
	train: { { part: BasePart, spec: any, base: CFrame } },
	trainShown: boolean,
	whistled: boolean,
	ended: boolean,
	smokeAt: number,
	dustAt: number,
	wheelAngle: number,
}

local states: { [Model]: State } = {}

local function flatCF(position: Vector3, aim: Vector3): CFrame
	return CFrame.lookAt(position, position + aim)
end

local function build(user: User, brand: any, started: number, folder: Instance): State?
	local character = user.character
	local at, aim = Movement.Brand.origin(character)
	if at == nil then
		return nil
	end
	local holder = Instance.new("Folder")
	holder.Name = "GhostTrain"
	local right = Vector3.new(-aim.Z, 0, aim.X)
	local reach = Brands.scaled(brand, user.owner:GetAttribute("Power")).radius
	local ground = LegendFx.groundY(at)
	local back = (brand.trainBehind or 14) + LOOK.behindExtra

	-- the rails and sleepers, hidden until the charge lays them
	local rails = {}
	for _, side in { -1, 1 } do
		local rail = LegendFx.part({
			Name = "Rail",
			Material = Enum.Material.Neon,
			Color = LOOK.rail,
			Size = Vector3.new(0.35, 0.3, 1),
			CFrame = HIDDEN,
			Parent = holder,
		})
		rail:SetAttribute("side", side)
		table.insert(rails, rail)
	end
	local sleepers = {}
	local along = -back
	while along <= reach + LOOK.runOn do
		local part = LegendFx.part({
			Name = "Sleeper",
			Color = LOOK.sleeper,
			Size = Vector3.new(LOOK.gauge + 2.2, 0.25, 0.8),
			Transparency = 0.15,
			CFrame = HIDDEN,
			Parent = holder,
		})
		table.insert(sleepers, { part = part, along = along })
		along += LOOK.sleeperEvery
	end

	-- the portal: bits of a ring standing across the track
	local portal = {}
	for i = 1, LOOK.portalBits do
		table.insert(portal, LegendFx.part({
			Name = "Portal",
			Material = Enum.Material.Neon,
			Color = if i % 2 == 0 then LOOK.trim else LOOK.rail,
			Size = Vector3.new(0.9, 2.4, 0.5),
			CFrame = HIDDEN,
			Parent = holder,
		}))
	end

	-- the train
	local train = {}
	for _, spec in ART.pieces do
		local part = LegendFx.mesh("ghostTrain", spec.name)
		if part then
			if spec.kind == "body" then
				part.Color = LOOK.body
				part.Transparency = LOOK.bodyClear
			elseif spec.kind == "trim" or spec.kind == "rod" then
				part.Color = LOOK.trim
				part.Material = Enum.Material.Neon
			elseif spec.kind == "eyes" or spec.kind == "lamp" then
				part.Color = LOOK.eye
				part.Material = Enum.Material.Neon
			else
				part.Color = LOOK.dark
				part.Transparency = 0.15
			end
			part.CFrame = HIDDEN
			part.Parent = holder
			table.insert(train, { part = part, spec = spec, base = CFrame.new(spec.at) })
		end
	end

	holder.Parent = folder
	return {
		started = started,
		character = character,
		brand = brand,
		holder = holder,
		at = Vector3.new(at.X, ground, at.Z),
		aim = aim,
		right = right,
		reach = reach,
		ground = ground,
		rails = rails,
		sleepers = sleepers,
		portal = portal,
		train = train,
		trainShown = false,
		whistled = false,
		ended = false,
		smokeAt = 0,
		dustAt = 0,
		wheelAngle = 0,
	}
end

-- How much of the track is laid `elapsed` seconds in: none before the
-- charge, all of it by the shot, laid outward a stretch at a time.
local function laid(brand: any, elapsed: number): number
	local from = brand.drawSeconds or 0
	local u = (elapsed - from) / math.max(brand.chargeSeconds or 0.5, 0.05)
	return math.clamp(math.floor(u * 8) / 8, 0, 1) -- in eight snaps, not a smooth slide
end

local function step(state: State, dt: number, now: number)
	local brand = state.brand
	local elapsed = now - state.started
	local back = (brand.trainBehind or 14) + LOOK.behindExtra
	local length = state.reach + LOOK.runOn + back
	local nose = Movement.Brand.trainNose(brand, elapsed)
	local over = nose > state.reach + LOOK.runOn

	if over and not state.ended then
		-- the end of the line: it all cuts off in a burst of ghost smoke
		state.ended = true
		local tip = state.at + state.aim * nose + Vector3.new(0, 6, 0)
		LegendFx.puff(tip, 22, LOOK.smoke, 0.9)
		LegendFx.puff(tip - state.aim * 14, 18, LOOK.smoke, 0.8)
		LegendFx.ring(tip, 30, LOOK.trim, false, 0.6)
	end
	if state.ended then
		for _, rail in state.rails do
			rail.CFrame = HIDDEN
		end
		for _, s in state.sleepers do
			s.part.CFrame = HIDDEN
		end
		for _, p in state.portal do
			p.CFrame = HIDDEN
		end
		for _, piece in state.train do
			piece.part.CFrame = HIDDEN
		end
		return
	end

	-- the track, laid out from behind the portal to past the end
	local share = laid(brand, elapsed)
	local shown = length * share
	local lift = Vector3.new(0, 0.2, 0)
	for _, rail in state.rails do
		local side = rail:GetAttribute("side") :: number
		if shown > 0.5 then
			local mid = state.at + state.aim * (-back + shown / 2) + state.right * side * LOOK.gauge / 2 + lift
			rail.Size = Vector3.new(0.35, 0.3, shown)
			rail.CFrame = flatCF(mid, state.aim)
		else
			rail.CFrame = HIDDEN
		end
	end
	for _, s in state.sleepers do
		if s.along + back <= shown then
			s.part.CFrame = flatCF(state.at + state.aim * s.along + Vector3.new(0, 0.05, 0), state.aim)
		else
			s.part.CFrame = HIDDEN
		end
	end

	-- the portal, from the charge until the train is through it
	local portalAt = state.at - state.aim * (brand.trainBehind or 14) + Vector3.new(0, LOOK.portalRadius * 0.85, 0)
	local portalOn = elapsed >= (brand.drawSeconds or 0) and nose < (brand.trainBehind or 0) * -1 + ART.length + 6
	local grow = math.clamp((elapsed - (brand.drawSeconds or 0)) / 0.25, 0, 1)
	local spin = elapsed * 4
	for i, p in state.portal do
		if portalOn then
			local a = spin + (i - 1) / #state.portal * TAU
			local r = LOOK.portalRadius * grow * (1 + 0.06 * math.sin(elapsed * 30 + i)) -- the edge crackles
			local offset = state.right * math.cos(a) * r + Vector3.new(0, math.sin(a) * r, 0)
			p.CFrame = CFrame.lookAt(portalAt + offset, portalAt + offset + state.aim) * CFrame.Angles(0, 0, a)
		else
			p.CFrame = HIDDEN
		end
	end
	if portalOn and now >= state.smokeAt then
		state.smokeAt = now + 0.09
		local a = math.random() * TAU
		LegendFx.puff(portalAt + state.right * math.cos(a) * LOOK.portalRadius + Vector3.new(0, math.sin(a) * LOOK.portalRadius, 0), 6, LOOK.smoke, 0.7)
	end

	-- the whistle shot
	if not state.whistled and elapsed >= brand.riseSeconds then
		state.whistled = true
		local hand = state.character:FindFirstChild("RightHand")
		local sky = if hand and hand:IsA("BasePart") then hand.Position + Vector3.new(0, 3, 0) else state.at + Vector3.new(0, 8, 0)
		LegendFx.burst(sky, 7, LOOK.trim, Color3.new(1, 1, 1))
		LegendFx.ring(sky + Vector3.new(0, 1, 0), 12, LOOK.trim, false, 0.55)
		LegendFx.puff(portalAt, 20, LOOK.smoke, 0.8) -- the train bursts through
		LegendFx.ring(portalAt, 26, LOOK.rail, false, 0.6)
	end

	-- the train
	local running = elapsed >= brand.riseSeconds
	if running then
		local rumble = Vector3.new(0, math.sin(elapsed * 55) * 0.12, 0)
		local frame = flatCF(state.at + state.aim * (nose + ART.nose.Z) + rumble, state.aim)
		local rolled = math.max(0, nose + (brand.trainBehind or 14)) -- studs run since the portal
		state.wheelAngle = rolled / 1.6 -- the drive wheels' turn (radius about 1.6)
		local flash = math.floor(elapsed * 12) % 2 == 0
		local parts, cframes = {}, {}
		for _, piece in state.train do
			local cf = frame * piece.base
			if piece.spec.kind == "wheel" then
				local r = piece.spec.size.Y / 2
				cf *= CFrame.Angles(-rolled / math.max(r, 0.5), 0, 0) -- rolls toward the nose
			elseif piece.spec.kind == "rod" then
				local crank = state.wheelAngle
				cf = frame * CFrame.new(piece.spec.at + Vector3.new(0, 0.7 * math.sin(crank), -0.7 * math.cos(crank)))
			elseif piece.spec.kind == "eyes" then
				piece.part.Color = if flash then LOOK.eyeFlash else LOOK.eye
			end
			table.insert(parts, piece.part)
			table.insert(cframes, cf)
		end
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
		state.trainShown = true

		-- ghost smoke out of the stack, dust under the wheels
		if now >= state.smokeAt then
			state.smokeAt = now + LOOK.smokeEvery
			LegendFx.puff(frame * ART.stack + Vector3.new(0, 1.5, 0), 7 + math.random() * 3, LOOK.smoke, 0.75)
		end
		if now >= state.dustAt then
			state.dustAt = now + LOOK.dustEvery
			local side = if math.random() < 0.5 then -1 else 1
			LegendFx.puff((frame * CFrame.new(side * 4.5, 0.8, 8 + math.random() * 16)).Position, 5, LOOK.dust, 0.6)
		end
	else
		for _, piece in state.train do
			piece.part.CFrame = HIDDEN
		end
	end
end

local function finish(state: State)
	state.holder:Destroy()
end

function GhostTrainArt.update(dt: number, now: number, folder: Instance, users: { User })
	local seen: { [Model]: boolean } = {}
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		-- Drawn from the start until the train has run off the end of the line.
		local live = false
		if brand ~= nil and brand.kind == "train" and started ~= nil then
			local elapsed = now - started
			local reach = Brands.scaled(brand, user.owner:GetAttribute("Power")).radius
			local done = brand.riseSeconds + (reach + LOOK.runOn + (brand.trainBehind or 0)) / (brand.trainSpeed or 90) + 0.5
			live = elapsed >= 0 and elapsed < math.max(done, Brands.seconds(brand))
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

return GhostTrainArt
