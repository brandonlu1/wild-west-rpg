--[[
	JudgeRenderer.Moves: what every device draws and plays for the Judge's
	moves (Server Npc/Judge decides and hits; Shared.Monsters.Judge has the
	timings both sides read). His body, clips, props and face come from the
	server; this adds the warnings, the effects and the sounds.

	Warnings are the game's warning red; effects are the house anime look
	(BrandController.LegendFx: flat cel puffs, bursts, torn rings with hard
	cut-offs). Ink for the ledger, sand for the desert, a cold blue for the
	starsteel, gold for the coin.

	  rifle      a red sight line from the muzzle (AimAt), stopping at
	             whatever cover is in the way; it locks white with a glint
	             (LockAt), then the shot: flash, smoke, the crack (the bullet
	             itself is drawn by EffectsHud from the server's Results)
	  ledger     an ink ring sketched round the rock (LedgerRock) or the
	             mark (LedgerAt), hatching inside, then the burst
	  heels      the red strip (GrabFrom, GrabTo); a hit burst when he
	             catches someone (CaughtAt)
	  starsteel  dust as he pulls it up, the lump over his head, the red
	             disc where it lands (ThrowTo) with a ring closing in on the
	             landing time, the flight (ThrowFrom, ThrowAt), the impact.
	             Flights outlive the move, so they are kept apart
	  dance      a low glowing wall spreading from him each beat (RingAt1..,
	             RingFrom): jump it. Rings outlive the move too
	  witness    a red "!" over the accused, red lanes, a dark shade rushing
	             down each in turn
	  wager      the coin up and down, a bar over him for how much more
	             they must hurt him while it is up, the coin going red just
	             before the draw, a flash per shot (Fired); a shattered coin
	             if he lost (WagerLost)
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Boulder = require(ReplicatedStorage.Shared.Monsters.Boulder)
local Judge = require(ReplicatedStorage.Shared.Monsters.Judge)
local JudgeArt = require(ReplicatedStorage.Shared.Tables.JudgeArt)
local VfxArt = require(ReplicatedStorage.Shared.Tables.VfxArt)

local Controllers = script:FindFirstAncestor("Controllers")
local LegendFx = require(Controllers.BrandController.LegendFx)
local CameraShake = require(Controllers.Feel.CameraShake)

local Moves = {}

local R = Judge.RIFLE
local L = Judge.LEDGER
local H = Judge.HEELS
local ST = Judge.STARSTEEL
local D = Judge.DANCE
local W = Judge.WITNESS
local WG = Judge.WAGER
local S = Judge.SCALE
local SOUNDS = JudgeArt.sounds
local UP = Vector3.yAxis

local WARN = Color3.fromRGB(255, 72, 48)
local LOCKED = Color3.fromRGB(255, 246, 226)
local INK = Color3.fromRGB(28, 20, 24)
local INK_RED = Color3.fromRGB(150, 26, 32)
local SAND = { Color3.fromRGB(214, 182, 132), Color3.fromRGB(158, 122, 84), Color3.fromRGB(242, 224, 188) }
local SMOKE = { Color3.fromRGB(226, 220, 208), Color3.fromRGB(150, 144, 136), Color3.fromRGB(250, 248, 242) }
local FIRE = Color3.fromRGB(255, 176, 64)
local WHITE = Color3.new(1, 1, 1)
local STEEL = Color3.fromRGB(120, 166, 255)
local STEEL_DARK = Color3.fromRGB(46, 48, 60)
local GOLD = Color3.fromRGB(255, 206, 84)
local SHADE = Color3.fromRGB(20, 16, 24)
local NOTE = Color3.fromRGB(255, 120, 60)

local RING_SEGMENTS = 36
local SKETCH_SEGMENTS = 30

export type Flight = { from: Vector3, to: Vector3, at: number, seed: number, lump: Model?, disc: BasePart?, closing: BasePart?, landed: boolean }
export type Ring = { origin: Vector3, at: number, parts: { BasePart } }

-- Parts and sounds ----------------------------------------------------------------

local function fxPart(fx: Instance, props: { [string]: any }): BasePart
	local p = LegendFx.part(props)
	p.Parent = fx
	return p
end

-- A warning or effect part kept under `key` while the move lasts.
local function keep(look: any, fx: Instance, key: string, props: { [string]: any }): BasePart
	local part = look.warns[key]
	if part == nil or part.Parent == nil then
		part = fxPart(fx, props)
		look.warns[key] = part
	end
	return part
end

local function drop(look: any, key: string)
	local part = look.warns[key]
	if part then
		part:Destroy()
		look.warns[key] = nil
	end
end

function Moves.clear(look: any)
	for _, part in look.warns do
		part:Destroy()
	end
	look.warns = {}
	look.cues = {}
	if look.rockBox then
		look.rockBox:Destroy()
		look.rockBox = nil
	end
end

local function cue(look: any, name: string): boolean
	if look.cues[name] then
		return false
	end
	look.cues[name] = true
	return true
end

local function soundAt(position: Vector3, id: number, volume: number, speed: number?)
	local holder = Instance.new("Attachment")
	holder.WorldPosition = position
	holder.Parent = Workspace.Terrain
	local s = Instance.new("Sound")
	s.SoundId = "rbxassetid://" .. id
	s.Volume = volume
	s.PlaybackSpeed = speed or 1
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 25
	s.RollOffMaxDistance = 320
	s.Parent = holder
	s:Play()
	Debris:AddItem(holder, 8)
end

-- A shake that fades with distance from the local player.
local function shake(at: Vector3, amount: number, reach: number)
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		local d = (root.Position - at).Magnitude
		if d < reach then
			CameraShake.addTrauma(amount * (1 - d / reach))
		end
	end
end

local function groundY(at: Vector3): number
	local result = Workspace:Raycast(at + UP * 30, -UP * 120, LegendFx.groundParams())
	return if result then result.Position.Y else at.Y
end

-- A flat strip on the ground from `from` along `dir` for `length`.
local function strip(part: BasePart, from: Vector3, dir: Vector3, length: number, width: number, y: number)
	local mid = Vector3.new(from.X, y, from.Z) + dir * (length / 2)
	part.Size = Vector3.new(width, 0.12, math.max(length, 0.2))
	part.CFrame = CFrame.lookAt(mid, mid + dir)
end

local function flatDisc(part: BasePart, centre: Vector3, radius: number)
	part.Size = Vector3.new(0.12, radius * 2, radius * 2)
	part.CFrame = CFrame.new(centre) * CFrame.Angles(0, 0, math.pi / 2)
end

local WARN_STRIP = { Color = WARN, Transparency = 0.45 }
local WARN_DISC = { Color = WARN, Transparency = 0.5, Shape = Enum.PartType.Cylinder }

-- Raycasts for the sight line: the world, not people or effects.
local function sightParams(look: any): RaycastParams
	local params = LegendFx.groundParams()
	local skip = params.FilterDescendantsInstances
	table.insert(skip, look.model)
	params.FilterDescendantsInstances = skip
	return params
end

local function glint(look: any, fx: Instance, at: Vector3, size: number)
	local holder = keep(look, fx, "glint", { Size = Vector3.one * 0.2, Transparency = 1 })
	holder.CFrame = CFrame.new(at)
	local gui = holder:FindFirstChild("Glint") :: BillboardGui?
	if gui == nil then
		local made = Instance.new("BillboardGui")
		made.Name = "Glint"
		made.AlwaysOnTop = true
		made.LightInfluence = 0
		made.Adornee = holder
		local image = Instance.new("ImageLabel")
		image.BackgroundTransparency = 1
		image.Size = UDim2.fromScale(1, 1)
		image.Image = VfxArt.muzzleStar
		image.ImageColor3 = LOCKED
		image.Parent = made
		made.Parent = holder
		gui = made
	end
	(gui :: BillboardGui).Size = UDim2.fromScale(size, size)
	local image = (gui :: BillboardGui):FindFirstChildOfClass("ImageLabel")
	if image then
		image.Rotation = (os.clock() * 220) % 360
	end
end

-- The moves -----------------------------------------------------------------------------

local function rifle(look: any, fx: Instance, t: number, now: number)
	local model = look.model
	local shots = (model:GetAttribute("Shots") :: number?) or 1
	local muzzle = look.root.CFrame:PointToWorldSpace(Judge.MUZZLE)
	local aim = model:GetAttribute("AimAt")
	local lockAt = model:GetAttribute("LockAt")
	local lastFire = Judge.rifleFire(shots)
	local firing = false
	for i = 1, shots do
		local fire = Judge.rifleFire(i)
		if t >= fire and t < fire + 0.12 then
			firing = true
		end
		if t >= fire and cue(look, "fire" .. i) then
			LegendFx.burst(muzzle, 7, FIRE, WHITE, 0.4)
			LegendFx.puff(muzzle + look.root.CFrame.LookVector * 2, 6, SMOKE, 0.9)
			soundAt(muzzle, SOUNDS.rifle, 1.4, 0.95)
			shake(muzzle, 0.35, 90)
		end
	end
	if typeof(aim) ~= "Vector3" or t < R.raise * 0.6 or t >= lastFire or firing then
		drop(look, "sight")
		drop(look, "glint")
		return
	end
	local locked = typeof(lockAt) == "number" and now >= lockAt
	if locked and cue(look, "lock" .. tostring(lockAt)) then
		soundAt(muzzle, SOUNDS.glint, 0.9, 1.4)
	end
	local dir = aim - muzzle
	dir = if dir.Magnitude > 1e-3 then dir.Unit else look.root.CFrame.LookVector
	local hit = Workspace:Raycast(muzzle, dir * R.gun.range, sightParams(look))
	local length = if hit then (hit.Position - muzzle).Magnitude else R.gun.range
	local width = if locked then 0.32 else 0.14
	local line = keep(look, fx, "sight", { Material = Enum.Material.Neon })
	line.Color = if locked then LOCKED else WARN
	line.Transparency = if locked then 0 else 0.25 + 0.2 * math.sin(now * 30) ^ 2
	line.Size = Vector3.new(width, width, length)
	line.CFrame = CFrame.lookAt(muzzle + dir * (length / 2), muzzle + dir * length)
	if locked then
		glint(look, fx, muzzle, 3 + 2 * math.sin(now * 25) ^ 2)
	else
		drop(look, "glint")
	end
end

local function ledgerTarget(look: any): (Vector3?, number, Model?)
	local model = look.model
	local rockName = model:GetAttribute("LedgerRock")
	if typeof(rockName) == "string" then
		local folder = Workspace:FindFirstChild("Judge")
		local rock = folder and folder:FindFirstChild(rockName)
		if rock and rock:IsA("Model") then
			return rock:GetPivot().Position, L.rockBlast, rock
		end
	end
	local at = model:GetAttribute("LedgerAt")
	if typeof(at) == "Vector3" then
		return at, L.groundBlast, nil
	end
	return nil, 0, nil
end

local function ledger(look: any, fx: Instance, t: number, now: number)
	local centre, radius, rock = ledgerTarget(look)
	if centre == nil then
		return
	end
	local snap = Judge.ledgerSnap()
	local y = groundY(centre :: Vector3) + 0.12
	if t >= L.open and t < snap then
		if cue(look, "scribble") then
			soundAt(look.root.Position, SOUNDS.scribble, 1.1, 0.9)
		end
		-- The ring, drawn round as he sketches; then hatching across it.
		local p = math.clamp((t - L.open) / (L.sketch * 0.75), 0, 1)
		local shown = math.floor(p * SKETCH_SEGMENTS + 0.5)
		local c = Vector3.new(centre.X, y, centre.Z)
		local arc = 2 * math.pi / SKETCH_SEGMENTS
		for i = 1, SKETCH_SEGMENTS do
			local key = "ink" .. i
			if i <= shown then
				local a = (i - 0.5) * arc + 0.3
				local wobble = radius * (1 + 0.05 * math.sin(i * 2.3))
				local at = c + Judge.dirOf(a) * wobble
				local seg = keep(look, fx, key, { Color = INK, Material = Enum.Material.SmoothPlastic })
				seg.Size = Vector3.new(0.55 + 0.25 * math.sin(i * 1.7) ^ 2, 0.14, 2 * math.pi * wobble / SKETCH_SEGMENTS + 0.5)
				seg.CFrame = CFrame.lookAt(at, at + Judge.dirOf(a + math.pi / 2))
			else
				drop(look, key)
			end
		end
		local hatch = math.clamp((t - L.open - L.sketch * 0.75) / (L.sketch * 0.25), 0, 1)
		for i = 1, 4 do
			local key = "hatch" .. i
			if hatch * 4 >= i then
				local a = 0.6 + i * 0.5
				local seg = keep(look, fx, key, { Color = INK_RED, Material = Enum.Material.Neon })
				seg.Size = Vector3.new(0.4, 0.14, radius * 1.7)
				seg.CFrame = CFrame.lookAt(c + UP * 0.02 * i, c + UP * 0.02 * i + Judge.dirOf(a))
			else
				drop(look, key)
			end
		end
		-- A rock he has chosen: outlined in ink above the ground too.
		if rock then
			local box = look.rockBox
			if box == nil or box.Parent == nil then
				box = Instance.new("SelectionBox")
				box.Name = "JudgeLedgerMark"
				box.Color3 = INK_RED
				box.SurfaceTransparency = 1
				box.Parent = fx
				look.rockBox = box
			end
			box.Adornee = rock
			box.LineThickness = 0.15 + 0.1 * math.sin(now * 14) ^ 2
		end
	end
	if t >= snap and cue(look, "snap") then
		for key in look.warns do
			drop(look, key)
		end
		if look.rockBox then
			look.rockBox:Destroy()
			look.rockBox = nil
		end
		local burstAt = Vector3.new(centre.X, y + 2.5, centre.Z)
		LegendFx.burst(burstAt, radius * 1.8, INK, INK_RED, 0.6)
		LegendFx.puff(burstAt, radius * 1.5, SAND, 1.1)
		LegendFx.ring(Vector3.new(centre.X, y + 0.3, centre.Z), radius * 2.6, INK_RED, true, 0.6)
		soundAt(look.root.Position, SOUNDS.snap, 1.2, 0.8)
		soundAt(burstAt, SOUNDS.blast, 1.2, 1)
		if rock then
			soundAt(burstAt, SOUNDS.rubble, 1.4, 0.9)
			for i = 1, 8 do
				local chunk = fxPart(fx, { Size = Vector3.one * (0.8 + i % 3 * 0.5), Color = Color3.fromRGB(196, 150, 104), Material = Enum.Material.Sandstone })
				chunk.Anchored = false
				chunk.CanCollide = true
				chunk.CFrame = CFrame.new(burstAt + Judge.dirOf(i) * 2) * CFrame.Angles(i, i * 2, 0)
				chunk.AssemblyLinearVelocity = Judge.dirOf(i * 0.79) * (18 + i * 3) + UP * (30 + i * 2)
				chunk.AssemblyAngularVelocity = Vector3.new(i, -i, i * 0.5)
				Debris:AddItem(chunk, 2.5)
			end
		end
		shake(burstAt, 0.4, 70)
	end
end

local function heels(look: any, fx: Instance, t: number, now: number)
	local model = look.model
	local from, to = model:GetAttribute("GrabFrom"), model:GetAttribute("GrabTo")
	if t < H.windup and typeof(from) == "Vector3" and typeof(to) == "Vector3" then
		local path = Vector3.new(to.X - from.X, 0, to.Z - from.Z)
		local dir = if path.Magnitude > 1e-3 then path.Unit else Vector3.new(0, 0, -1)
		local length = path.Magnitude * math.clamp(t / H.aimUntil, 0.05, 1)
		strip(keep(look, fx, "strip", WARN_STRIP), from, dir, length, H.width, from.Y + 0.15)
	else
		drop(look, "strip")
	end
	if t >= H.windup and cue(look, "lunge") then
		soundAt(look.root.Position, SOUNDS.whoosh, 1.2, 0.8)
		LegendFx.puff(Judge.base(look.root.CFrame).Position + UP, 7, SAND, 0.7)
	end
	local caught = model:GetAttribute("CaughtAt")
	if typeof(caught) == "number" and caught >= look.stateAt and cue(look, "caught" .. caught) then
		local at = look.root.CFrame:PointToWorldSpace(Judge.GRAB)
		LegendFx.burst(at, 9, WARN, WHITE, 0.45)
		LegendFx.ring(at, 12, WHITE, false, 0.45)
		soundAt(at, SOUNDS.slam, 1.3, 1.2)
		shake(at, 0.5, 40)
	end
end

local function starsteel(look: any, fx: Instance, t: number, now: number)
	local base = Judge.base(look.root.CFrame).Position
	if t >= 0.3 and cue(look, "pull") then
		LegendFx.puff(base + look.root.CFrame.LookVector * 3 + UP, 9, SAND, 1.0)
		soundAt(base, SOUNDS.rubble, 1.2, 0.7)
	end
	-- The lump in his hands until it is thrown (then the flight carries it).
	local thrown = typeof(look.model:GetAttribute("ThrowAt")) == "number" and (look.model:GetAttribute("ThrowAt") :: number) >= look.stateAt
	if t >= 0.6 and not thrown then
		local lump: Model? = look.lump
		if lump == nil or lump.Parent == nil then
			lump = Moves.lump(fx, 7)
			look.lump = lump
		end
		local hold = look.root.CFrame:PointToWorldSpace(Judge.OVERHEAD)
		local p = math.clamp((t - 0.6) / 0.4, 0, 1)
		local from = look.root.CFrame:PointToWorldSpace(Judge.GRAB * Vector3.new(0, 1, 1))
		local held = lump :: Model
		held:PivotTo(CFrame.new(from:Lerp(hold, p)) * CFrame.Angles(now * 0.6, now, 0))
	elseif look.lump then
		look.lump:Destroy()
		look.lump = nil
	end
end

-- A lump of starsteel: dark rock with a cold glow.
function Moves.lump(fx: Instance, seed: number): Model
	local lump = Boulder.build(seed, false, 2.4)
	for _, item in lump:GetDescendants() do
		if item:IsA("BasePart") then
			item.Color = STEEL_DARK
			item.Material = Enum.Material.Slate
			item.Anchored = true
			item.CanCollide = false
			item.CanQuery = false
			item.CanTouch = false
		end
	end
	local core = lump:FindFirstChildWhichIsA("BasePart", true)
	if core then
		local light = Instance.new("PointLight")
		light.Color = STEEL
		light.Range = 14
		light.Brightness = 2
		light.Parent = core
	end
	lump.Parent = fx
	return lump
end

-- Flights: from the first sight of ThrowAt to the landing, whatever state he is in.
function Moves.flights(look: any, fx: Instance, now: number)
	local model = look.model
	local throwAt = model:GetAttribute("ThrowAt")
	local to = model:GetAttribute("ThrowTo")
	if typeof(throwAt) == "number" and look.seenThrow ~= throwAt then
		look.seenThrow = throwAt
		local from = model:GetAttribute("ThrowFrom")
		if typeof(from) == "Vector3" and typeof(to) == "Vector3" and now - throwAt < ST.flight then
			table.insert(look.flights, { from = from, to = to, at = throwAt, seed = (model:GetAttribute("ThrowSeed") :: number?) or 7, landed = false })
		end
	end
	-- The landing disc while he still holds it (ThrowTo follows the target).
	local state = model:GetAttribute("State")
	local t = now - ((model:GetAttribute("StateAt") :: number?) or now)
	local holding = state == "starsteel" and t >= ST.warn and t < Judge.starsteelThrow()
	if holding and typeof(to) == "Vector3" then
		flatDisc(keep(look, fx, "aimDisc", WARN_DISC), to + UP * 0.12, ST.radius)
	else
		drop(look, "aimDisc")
	end
	for i = #look.flights, 1, -1 do
		local f: Flight = look.flights[i]
		local p = (now - f.at) / ST.flight
		if f.disc == nil then
			f.disc = fxPart(fx, WARN_DISC)
			flatDisc(f.disc :: BasePart, f.to + UP * 0.12, ST.radius)
			f.closing = fxPart(fx, { Color = WARN, Transparency = 0.2, Shape = Enum.PartType.Cylinder })
			f.lump = Moves.lump(fx, f.seed)
			soundAt(f.from, SOUNDS.whoosh, 1.4, 0.6)
		end
		if p < 1 then
			flatDisc(f.closing :: BasePart, f.to + UP * 0.16, ST.radius * math.clamp(p, 0.05, 1))
			local at = Judge.arc(f.from, f.to, math.clamp(p, 0, 1))
			local flying = f.lump :: Model
			flying:PivotTo(CFrame.new(at) * CFrame.Angles(now * 5, now * 3, 0))
		else
			for _, item in { f.disc, f.closing, f.lump } do
				if item then
					(item :: Instance):Destroy()
				end
			end
			table.remove(look.flights, i)
			local at = f.to + UP * 2
			LegendFx.burst(at, ST.radius * 1.8, STEEL, WHITE, 0.55)
			LegendFx.puff(at, ST.radius * 1.9, SAND, 1.3)
			LegendFx.ring(f.to + UP * 0.4, ST.radius * 3, STEEL, true, 0.7)
			soundAt(at, SOUNDS.slam, 1.6, 0.8)
			soundAt(at, SOUNDS.rubble, 1.2, 0.7)
			shake(at, 0.7, 110)
		end
	end
end

-- Rings on the dance floor, from the first sight of each RingAt to their end.
function Moves.rings(look: any, fx: Instance, now: number)
	local model = look.model
	local count = (model:GetAttribute("RingCount") :: number?) or 0
	local origin = model:GetAttribute("RingFrom")
	for i = 1, count do
		local at = model:GetAttribute("RingAt" .. i)
		if typeof(at) == "number" and not look.ringSeen[at] and typeof(origin) == "Vector3" then
			look.ringSeen[at] = true
			table.insert(look.rings, { origin = origin, at = at, parts = {} })
		end
	end
	for i = #look.rings, 1, -1 do
		local ring: Ring = look.rings[i]
		local radius = (now - ring.at) * D.speed
		if radius > D.reach then
			for _, part in ring.parts do
				part:Destroy()
			end
			table.remove(look.rings, i)
			continue
		end
		if radius < 0 then
			continue
		end
		if #ring.parts == 0 then
			for k = 1, RING_SEGMENTS do
				ring.parts[k] = fxPart(fx, { Color = NOTE, Material = Enum.Material.Neon, Transparency = 0.15 })
			end
			LegendFx.ring(ring.origin + UP * 0.5, 10, NOTE, true, 0.5)
		end
		local fade = math.clamp((D.reach - radius) / 12, 0, 1)
		local r = math.max(radius, 0.5)
		local length = 2 * math.pi * r / RING_SEGMENTS + 0.15
		for k, part in ring.parts do
			local a = (k - 0.5) / RING_SEGMENTS * 2 * math.pi
			local at = ring.origin + Judge.dirOf(a) * r + UP * 0.8
			part.Size = Vector3.new(0.6, 1.6, length)
			part.CFrame = CFrame.lookAt(at, at + Judge.dirOf(a + math.pi / 2))
			part.Transparency = 1 - 0.85 * fade
		end
	end
end

-- A note off the fiddle: it floats up and is gone.
local function note(fx: Instance, at: Vector3, index: number)
	local holder = fxPart(fx, { Size = Vector3.one * 0.2, Transparency = 1 })
	holder.CFrame = CFrame.new(at)
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(46, 46)
	gui.LightInfluence = 0
	gui.Adornee = holder
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.GothamBlack
	label.Text = if index % 2 == 0 then "\u{266A}" else "\u{266B}"
	label.TextScaled = true
	label.TextColor3 = NOTE
	label.TextStrokeColor3 = Color3.fromRGB(60, 20, 10)
	label.TextStrokeTransparency = 0
	label.Parent = gui
	gui.Parent = holder
	local drift = Judge.dirOf(index * 2.1) * 4
	TweenService:Create(holder, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { CFrame = CFrame.new(at + drift + UP * 9) }):Play()
	TweenService:Create(label, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	Debris:AddItem(holder, 1.2)
end

local function dance(look: any, fx: Instance, t: number, now: number)
	local beats = (look.model:GetAttribute("RingCount") :: number?) or 0
	for i = 1, beats do
		if t >= Judge.ringAt(i) and cue(look, "note" .. i) then
			note(fx, look.root.CFrame:PointToWorldSpace(Judge.FIDDLE) + UP * 2, i)
		end
	end
end

local function shade(fx: Instance): Model
	local m = Instance.new("Model")
	m.Name = "Shade"
	local body = fxPart(m, { Name = "Body", Size = Vector3.new(2.6, 3.4, 1.2), Color = SHADE, Transparency = 0.25 })
	local head = fxPart(m, { Name = "Head", Size = Vector3.new(1.5, 1.5, 1.5), Color = SHADE, Transparency = 0.25, Shape = Enum.PartType.Ball })
	local hat = fxPart(m, { Name = "Hat", Size = Vector3.new(0.2, 2.6, 2.6), Color = SHADE, Transparency = 0.25, Shape = Enum.PartType.Cylinder })
	local eye = fxPart(m, { Name = "Eye", Size = Vector3.new(0.9, 0.25, 0.2), Color = WARN, Material = Enum.Material.Neon })
	local smear = fxPart(m, { Name = "Smear", Size = Vector3.new(2.2, 4, 7), Color = SHADE, Transparency = 0.7 })
	body.CFrame = CFrame.new(0, 2.6, 0)
	head.CFrame = CFrame.new(0, 5, 0)
	hat.CFrame = CFrame.new(0, 5.7, 0) * CFrame.Angles(0, 0, math.pi / 2)
	eye.CFrame = CFrame.new(0, 5.1, -0.7)
	smear.CFrame = CFrame.new(0, 3, 4)
	m.WorldPivot = CFrame.new() -- at its feet: PivotTo stands it on the lane
	m.Parent = fx
	return m
end

local function witness(look: any, fx: Instance, t: number, now: number)
	local model = look.model
	-- The accused: a red "!" over their head while he points.
	local accused = model:GetAttribute("Accused")
	local who = if typeof(accused) == "number" then Players:GetPlayerByUserId(accused) else nil
	local head = who and who.Character and who.Character:FindFirstChild("Head")
	if head and head:IsA("BasePart") and t < Judge.witnessDone() - W.after then
		local mark = look.accusedMark
		if mark == nil or mark.Parent == nil then
			local gui = Instance.new("BillboardGui")
			gui.Name = "JudgeAccused"
			gui.Size = UDim2.fromOffset(64, 64)
			gui.StudsOffset = Vector3.new(0, 3.2, 0)
			gui.AlwaysOnTop = true
			local label = Instance.new("TextLabel")
			label.BackgroundTransparency = 1
			label.Size = UDim2.fromScale(1, 1)
			label.Font = Enum.Font.GothamBlack
			label.Text = "!"
			label.TextScaled = true
			label.TextColor3 = WARN
			label.TextStrokeTransparency = 0
			label.Parent = gui
			look.accusedMark = gui
			mark = gui
		end
		mark.Adornee = head
		mark.Parent = fx
		if cue(look, "accuse") then
			soundAt(look.root.Position, SOUNDS.laugh, 1.2, 0.75)
		end
	elseif look.accusedMark then
		look.accusedMark:Destroy()
		look.accusedMark = nil
	end
	-- The lanes, then a shade down each in turn.
	look.shades = look.shades or {}
	for i = 1, W.shades do
		local from, to = model:GetAttribute("LaneFrom" .. i), model:GetAttribute("LaneTo" .. i)
		local run = Judge.witnessRun(i)
		if typeof(from) ~= "Vector3" or typeof(to) ~= "Vector3" or t >= run + W.rush then
			drop(look, "lane" .. i)
			local done = look.shades[i]
			if done and t >= run + W.rush then
				LegendFx.puff(done:GetPivot().Position + UP * 3, 7, { SHADE, Color3.fromRGB(8, 6, 10), Color3.fromRGB(60, 44, 70) }, 0.6)
				done:Destroy()
				look.shades[i] = nil
			end
			continue
		end
		local path = Vector3.new(to.X - from.X, 0, to.Z - from.Z)
		local dir = if path.Magnitude > 1e-3 then path.Unit else Vector3.new(0, 0, -1)
		local lane = keep(look, fx, "lane" .. i, WARN_STRIP)
		strip(lane, from, dir, path.Magnitude, W.width, from.Y + 0.15 + i * 0.01)
		lane.Transparency = if t >= run - 0.25 then 0.2 else 0.5
		if t >= run then
			local figure = look.shades[i]
			if figure == nil then
				figure = shade(fx)
				look.shades[i] = figure
				soundAt(from, SOUNDS.rush, 1.1, 1 + i * 0.05)
			end
			local p = math.clamp((t - run) / W.rush, 0, 1)
			local at = from:Lerp(to, p)
			local rushing = figure :: Model
			rushing:PivotTo(CFrame.lookAt(at, at + dir))
		end
	end
end

local function coinPart(look: any, fx: Instance): BasePart
	return keep(look, fx, "coin", {
		Size = Vector3.new(0.3, 2.2, 2.2),
		Shape = Enum.PartType.Cylinder,
		Color = GOLD,
		Material = Enum.Material.Metal,
		Reflectance = 0.3,
	})
end

local function wagerBar(look: any, fx: Instance, filled: number)
	local holder = keep(look, fx, "barHolder", { Size = Vector3.one * 0.2, Transparency = 1 })
	holder.CFrame = look.root.CFrame * CFrame.new(0, Judge.BAR_HEIGHT + 3, 0)
	local gui = holder:FindFirstChild("Wager") :: BillboardGui?
	if gui == nil then
		local made = Instance.new("BillboardGui")
		made.Name = "Wager"
		made.Size = UDim2.fromOffset(200, 44)
		made.AlwaysOnTop = true
		made.Adornee = holder
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.new(1, 0, 0, 20)
		label.Font = Enum.Font.GothamBlack
		label.Text = "BREAK HIS LUCK"
		label.TextScaled = true
		label.TextColor3 = GOLD
		label.TextStrokeTransparency = 0
		label.Parent = made
		local back = Instance.new("Frame")
		back.Name = "Back"
		back.Position = UDim2.fromOffset(10, 24)
		back.Size = UDim2.new(1, -20, 0, 14)
		back.BackgroundColor3 = Color3.fromRGB(30, 22, 18)
		back.BorderSizePixel = 0
		back.Parent = made
		local fill = Instance.new("Frame")
		fill.Name = "Fill"
		fill.BackgroundColor3 = GOLD
		fill.BorderSizePixel = 0
		fill.Parent = back
		made.Parent = holder
		gui = made
	end
	local fill = (gui :: BillboardGui).Back.Fill :: Frame
	fill.Size = UDim2.fromScale(math.clamp(filled, 0, 1), 1)
end

local function wager(look: any, fx: Instance, t: number, now: number)
	local model = look.model
	local lands = Judge.wagerLands()
	local from = model:GetAttribute("CoinFrom")
	if look.flipHealth == nil then
		look.flipHealth = (model:GetAttribute("Health") :: number?) or 0
	end
	if t >= WG.flip and t < lands and typeof(from) == "Vector3" then
		if cue(look, "flip") then
			soundAt(from, SOUNDS.coin, 1.2, 1)
		end
		local coin = coinPart(look, fx)
		local at = from + UP * Judge.coinHeight(t)
		coin.CFrame = CFrame.new(at) * CFrame.Angles(now * 18, 0, 0)
		look.coinAt = at
		local late = t >= lands - 0.45
		coin.Color = if late then WARN else GOLD
		coin.Material = if late then Enum.Material.Neon else Enum.Material.Metal
		if late and cue(look, "late") then
			glint(look, fx, at, 4)
		end
		if look.warns.glint then
			look.warns.glint.CFrame = CFrame.new(at)
		end
		local health = (model:GetAttribute("Health") :: number?) or 0
		wagerBar(look, fx, (look.flipHealth - health) / WG.breakDamage)
	else
		drop(look, "coin")
		drop(look, "glint")
		drop(look, "barHolder")
	end
	-- The draw: a flash and a crack for every shot.
	local fired = (model:GetAttribute("Fired") :: number?) or 0
	look.flashed = look.flashed or 0
	if t >= lands and fired > look.flashed then
		local muzzle = look.root.CFrame:PointToWorldSpace(Judge.PISTOL)
		for _ = look.flashed + 1, fired do
			LegendFx.burst(muzzle, 5, FIRE, WHITE, 0.3)
			soundAt(muzzle, SOUNDS.revolver, 1.3, 0.95 + math.random() * 0.1)
		end
		LegendFx.puff(muzzle, 4, SMOKE, 0.7)
		look.flashed = fired
	end
end

-- Lost the bet: the coin shatters where it was.
local function stagger(look: any, fx: Instance, t: number, now: number)
	local lost = look.model:GetAttribute("WagerLost")
	if typeof(lost) == "number" and lost >= look.stateAt - 0.1 and cue(look, "shatter") then
		local at = look.coinAt or look.root.CFrame:PointToWorldSpace(Judge.HAND + UP * 8)
		LegendFx.burst(at, 10, GOLD, WHITE, 0.6)
		LegendFx.ring(at, 16, GOLD, false, 0.6)
		soundAt(at, SOUNDS.snap, 1.4, 1.4)
		soundAt(look.root.Position, SOUNDS.glint, 1, 0.6)
	end
	if t >= 0.1 and cue(look, "reel") then
		LegendFx.puff(Judge.base(look.root.CFrame).Position + UP, 9, SAND, 0.9)
	end
end

local function taunt(look: any, fx: Instance, t: number, now: number)
	if cue(look, "laugh") then
		soundAt(look.root.Position, SOUNDS.laugh, 1.5, 0.7)
	end
	if t >= 0.45 and cue(look, "dust") then
		LegendFx.ring(Judge.base(look.root.CFrame).Position + UP * 0.4, 30, SAND[3], true, 0.7)
	end
end

local function kneel(look: any, fx: Instance, t: number, now: number)
	if t >= 0.55 and cue(look, "kneel") then
		local base = Judge.base(look.root.CFrame).Position
		LegendFx.puff(base + UP, 12, SAND, 1.2)
		LegendFx.ring(base + UP * 0.4, 26, SAND[3], true, 0.7)
		soundAt(base, SOUNDS.slam, 1.3, 0.6)
		shake(base, 0.4, 80)
	end
end

local BY_STATE = {
	taunt = taunt,
	rifle = rifle,
	ledger = ledger,
	heels = heels,
	starsteel = starsteel,
	witness = witness,
	wager = wager,
	stagger = stagger,
	fallen = kneel,
	dance = dance,
}

function Moves.update(look: any, fx: Instance, state: string, t: number, now: number)
	local draw = BY_STATE[state]
	if draw then
		draw(look, fx, t, now)
	end
	if state ~= "starsteel" and look.lump then
		look.lump:Destroy()
		look.lump = nil
	end
	if state ~= "witness" and look.shades then
		for _, figure in look.shades do
			figure:Destroy()
		end
		look.shades = nil
	end
	if state ~= "witness" and look.accusedMark then
		look.accusedMark:Destroy()
		look.accusedMark = nil
	end
	if state ~= "wager" and state ~= "stagger" then
		look.flipHealth = nil
		look.flashed = nil
	end
	Moves.flights(look, fx, now)
	Moves.rings(look, fx, now)
end

function Moves.destroy(look: any)
	Moves.clear(look)
	for _, f in look.flights do
		for _, item in { f.disc, f.closing, f.lump } do
			if item then
				(item :: Instance):Destroy()
			end
		end
	end
	look.flights = {}
	for _, ring in look.rings do
		for _, part in ring.parts do
			part:Destroy()
		end
	end
	look.rings = {}
	for _, item in { look.lump, look.accusedMark, look.rockBox } do
		if item then
			item:Destroy()
		end
	end
	if look.shades then
		for _, figure in look.shades do
			figure:Destroy()
		end
	end
end

return Moves
