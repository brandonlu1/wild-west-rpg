--[[
	JudgeRenderer.Moves: what every device draws and plays for the Judge's
	moves (Server Npc/Judge decides and hits; Shared.Monsters.Judge has the
	timings both sides read). His body, clips, props and face come from the
	server; this adds the warnings, the effects and the sounds.

	Warnings are the game's warning red; effects are the house anime look
	(BrandController.LegendFx: flat cel puffs, bursts, torn rings with hard
	cut-offs). Ink for the ledger, sand for the desert, a cold blue for the
	starsteel, gold for the coin.

	  rifle      (out of his moves since v4) a red sight line from the muzzle (AimAt), stopping at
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
	  leap       the red disc where he will land (LeapTo) with a red wall
	             closing on its edge as he comes down; the coil: gusts of
	             wind drawn in round him, the ground cracking open under
	             him; the blast as he goes up with a whirlwind torn up off
	             the ground and gusts blown out flat; a dark trail and
	             rings of wind in the air; landing (LandAt): a crater, two
	             sets of cracks running far out, a ring of gusts blasting
	             outward, flying rock, a heavy shake, and the shock wall
	             rolling out (Walls, it outlives the move)
	  roar       dark smoke drawn in, then (RoarAt) a burst at his head, red
	             rings, a red wall out to the blast's edge, a big shake
	  quickdraw  (v4, fan the hammer) the hammer's click as the pistol comes
	             up, then a flash, a puff of smoke and the bang for each shot
	             (QUICKDRAW timings, Shots); no sight line
	  stomp      a red ring at his feet closing in (StompAt), gusts drawn
	             in round him as the knee comes up; the slam is a landing
	             (LandAt), so Walls draws it and its shock wall
	  leash      the noose going round over his hand, a red ring where it
	             will fall (LassoTo) with a wall closing on it, the noose
	             flying on its rope (LassoFrom, LassoAt); caught (Leashed,
	             LeashAt): the noose round them, the rope taut, then the
	             leap's disc following them (LeapTo); missed: reeled in
	  chase      a red mark over the hunted (Hunted), a red strip ahead of
	             him while he runs, dust behind; a rock he runs through
	             bursts (Smashed, SmashAt); someone bowled over (CaughtAt)

	Fight v2 (user, 2026-12-02: "the effects are weird ... its not really
	like oh my god hes this big unstoppable force and inbodiment of evil"):
	every step shakes the ground; dark smoke curls round his feet (embers and
	a red glow in his eyes once enraged); the dance rings, shades, notes and
	warning discs are Blender meshes (VfxArt.MODELS.judgeFx, boxes in
	Shared.Tables.JudgeFxMesh), with the old part shapes kept as a fallback
	until they have loaded.
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Boulder = require(ReplicatedStorage.Shared.Monsters.Boulder)
local Judge = require(ReplicatedStorage.Shared.Monsters.Judge)
local JudgeArt = require(ReplicatedStorage.Shared.Tables.JudgeArt)
local JudgeFxMesh = require(ReplicatedStorage.Shared.Tables.JudgeFxMesh)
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
local LP = Judge.LEAP
local RO = Judge.ROAR
local QD = Judge.QUICKDRAW
local N = Judge.LEASH
local CH = Judge.CHASE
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
local BLOOD = Color3.fromRGB(255, 64, 44) -- the roar
local DARK = { Color3.fromRGB(30, 22, 36), Color3.fromRGB(10, 8, 14), Color3.fromRGB(86, 44, 66) }
local EMBER = { Color3.fromRGB(110, 18, 24), Color3.fromRGB(46, 8, 12), Color3.fromRGB(255, 96, 60) }
local HALL_DUST = { Color3.fromRGB(196, 184, 168), Color3.fromRGB(128, 116, 104), Color3.fromRGB(232, 226, 214) }
local WALL = Color3.fromRGB(246, 232, 200) -- the shock wall after the leap
local HALL_CRATER = Color3.fromRGB(170, 128, 96) -- the crater tinted to the hall's boards
local TAU = 2 * math.pi
local FX = "judgeFx" -- ReplicatedStorage.Art.judgeFx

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

-- One of the fight's effect meshes, set up with `props`; nil until ArtService has it.
local function fxMesh(fx: Instance, name: string, props: { [string]: any }): MeshPart?
	local part = LegendFx.mesh(FX, name)
	if part == nil then
		return nil
	end
	for key, value in props do
		(part :: any)[key] = value
	end
	part.Parent = fx
	return part
end

-- Puts a mesh at `origin` (its own origin, JudgeFxMesh), stretched by `k`.
local function placeMesh(part: BasePart, name: string, origin: CFrame, k: Vector3)
	local box = JudgeFxMesh[name]
	part.Size = box.size * k
	part.CFrame = origin * CFrame.new(box.middle * k)
end

-- Like `keep`, a mesh: the part shape `fallback` while the mesh has not loaded.
local function keepMesh(look: any, fx: Instance, key: string, name: string, props: { [string]: any }, fallback: { [string]: any }?): BasePart?
	local part = look.warns[key]
	if part == nil or part.Parent == nil then
		part = fxMesh(fx, name, props) or (if fallback then fxPart(fx, fallback) else nil)
		look.warns[key] = part
	end
	return part
end

local function dust(look: any): { Color3 }
	return if look.model:GetAttribute("Phase") == 2 then HALL_DUST else SAND
end

-- Ground marks: they stay a while, then sink away.
local function fadeAway(part: BasePart, after: number, over: number)
	task.delay(after, function()
		if part.Parent then
			TweenService:Create(part, TweenInfo.new(over, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Transparency = 1,
				CFrame = part.CFrame - UP * part.Size.Y,
			}):Play()
		end
	end)
	Debris:AddItem(part, after + over + 0.1)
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
local WARN_DISC_MESH = { Color = WARN, Transparency = 0.35 }

-- A warning disc, the mesh (a fill, a ring, a rim) or the plain cylinder.
local function discAt(part: BasePart, centre: Vector3, radius: number)
	if part:IsA("MeshPart") then
		placeMesh(part, "Disc", CFrame.new(centre), Vector3.new(radius, 6, radius))
	else
		flatDisc(part, centre, radius)
	end
end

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

-- A gun move (`g`: Judge.RIFLE; the quickdraw had it until v4): the red sight line from the
-- muzzle (root space `muzzlePoint`) to AimAt, stopping at cover; white with a
-- glint once locked (LockAt); a flash, smoke and `sound` for each shot.
local function sights(look: any, fx: Instance, t: number, now: number, g: any, muzzlePoint: Vector3, sound: number, flash: number)
	local model = look.model
	local shots = (model:GetAttribute("Shots") :: number?) or 1
	local muzzle = look.root.CFrame:PointToWorldSpace(muzzlePoint)
	local aim = model:GetAttribute("AimAt")
	local lockAt = model:GetAttribute("LockAt")
	local lastFire = Judge.fireAt(g, shots)
	local firing = false
	for i = 1, shots do
		local fire = Judge.fireAt(g, i)
		if t >= fire and t < fire + 0.12 then
			firing = true
		end
		if t >= fire and cue(look, "fire" .. i) then
			LegendFx.burst(muzzle, flash, FIRE, WHITE, 0.4)
			LegendFx.puff(muzzle + look.root.CFrame.LookVector * 2, flash - 1, SMOKE, 0.9)
			soundAt(muzzle, sound, 1.4, 0.95 + math.random() * 0.08)
			shake(muzzle, flash * 0.05, 90)
		end
	end
	if typeof(aim) ~= "Vector3" or t < g.raise * 0.6 or t >= lastFire or firing then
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
	local hit = Workspace:Raycast(muzzle, dir * g.gun.range, sightParams(look))
	local length = if hit then (hit.Position - muzzle).Magnitude else g.gun.range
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

local function rifle(look: any, fx: Instance, t: number, now: number)
	sights(look, fx, t, now, R, Judge.MUZZLE, SOUNDS.rifle, 7)
end

-- Fan the hammer: no sight line, only the click as the pistol comes up and
-- each shot's flash, smoke and bang (the bullets are EffectsHud's, from the
-- server's Results).
local function quickdraw(look: any, fx: Instance, t: number, now: number)
	if t >= 0.1 and cue(look, "draw") then
		soundAt(look.root.Position, SOUNDS.glint, 0.8, 0.75) -- the hammer back
	end
	local shots = (look.model:GetAttribute("Shots") :: number?) or QD.shots
	for i = 1, shots do
		local at = Judge.quickdrawShot(i)
		if t >= at and t < at + 0.15 and cue(look, "fan" .. i) then
			local muzzle = look.root.CFrame:PointToWorldSpace(Judge.PISTOL)
			LegendFx.burst(muzzle, 3.5, FIRE, WHITE, 0.18)
			LegendFx.puff(muzzle + look.root.CFrame.LookVector * 1.5, 3, SMOKE, 0.6)
			soundAt(muzzle, SOUNDS.revolver, 1.2, 0.94 + math.random() * 0.12)
			shake(muzzle, 0.12, 60)
		end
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
		local disc = keepMesh(look, fx, "aimDisc", "Disc", WARN_DISC_MESH, WARN_DISC) :: BasePart
		discAt(disc, to + UP * 0.12, ST.radius)
	else
		drop(look, "aimDisc")
	end
	for i = #look.flights, 1, -1 do
		local f: Flight = look.flights[i]
		local p = (now - f.at) / ST.flight
		if f.disc == nil then
			f.disc = fxMesh(fx, "Disc", WARN_DISC_MESH) or fxPart(fx, WARN_DISC)
			discAt(f.disc :: BasePart, f.to + UP * 0.12, ST.radius)
			f.closing = fxMesh(fx, "Disc", { Color = WARN, Transparency = 0.1 })
				or fxPart(fx, { Color = WARN, Transparency = 0.2, Shape = Enum.PartType.Cylinder })
			f.lump = Moves.lump(fx, f.seed)
			soundAt(f.from, SOUNDS.whoosh, 1.4, 0.6)
		end
		if p < 1 then
			discAt(f.closing :: BasePart, f.to + UP * 0.16, ST.radius * math.clamp(p, 0.05, 1))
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
		local from = model:GetAttribute("RingFrom" .. i)
		if typeof(from) ~= "Vector3" then
			from = origin
		end
		if typeof(at) == "number" and not look.ringSeen[at] and typeof(from) == "Vector3" then
			look.ringSeen[at] = true
			table.insert(look.rings, { origin = from, at = at, parts = {} })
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
			local wall = fxMesh(fx, "Wave", { Color = NOTE, Material = Enum.Material.Neon, Transparency = 0.1 })
			if wall then
				ring.parts[1] = wall
			else
				for k = 1, RING_SEGMENTS do
					ring.parts[k] = fxPart(fx, { Color = NOTE, Material = Enum.Material.Neon, Transparency = 0.15 })
				end
			end
			LegendFx.ring(ring.origin + UP * 0.5, 10, NOTE, true, 0.5)
		end
		local fade = math.clamp((D.reach - radius) / 12, 0, 1)
		local r = math.max(radius, 0.5)
		local wall = ring.parts[1]
		if wall and wall:IsA("MeshPart") then
			placeMesh(wall, "Wave", CFrame.new(ring.origin) * CFrame.Angles(0, radius * 0.02, 0), Vector3.new(r, 1.8, r))
			wall.Transparency = 1 - 0.9 * fade
			continue
		end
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

-- A note off the fiddle: it floats up, turning, and is gone.
local function note(fx: Instance, at: Vector3, index: number)
	local mesh = fxMesh(fx, "Note", { Color = NOTE, Material = Enum.Material.Neon })
	if mesh then
		local k = Vector3.one * 3.4
		local turn = CFrame.Angles(0, index * 1.3, math.rad(if index % 2 == 0 then 12 else -12))
		placeMesh(mesh, "Note", CFrame.new(at) * turn, k)
		local drift = Judge.dirOf(index * 2.1) * 5
		TweenService:Create(mesh, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			CFrame = mesh.CFrame * CFrame.Angles(0, math.pi, 0) + drift + UP * 10,
			Transparency = 0.4,
		}):Play()
		Debris:AddItem(mesh, 1.15) -- gone in a cut, not a fade
		return
	end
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
	local mesh = LegendFx.mesh(FX, "Shade")
	if mesh then
		local m = Instance.new("Model")
		m.Name = "Shade"
		mesh.Transparency = 0.1
		placeMesh(mesh, "Shade", CFrame.new(), Vector3.one * 1.15)
		mesh.Parent = m
		m.WorldPivot = CFrame.new() -- at its feet: PivotTo stands it on the lane
		m.Parent = fx
		return m
	end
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

-- Wind (2026-12-03, user: "the jump and slam should feel like he is
-- powerful ... wind VFX"): the Gust and Whirl meshes, white and grey in the
-- flat anime look. Each piece spins about its own origin while it grows or
-- closes from k0 to k1 over `life` (fast, then settling), and in its last
-- fifth pinches away to nothing: a Gust thins to a line, a Whirl squeezes
-- shut. Nothing fades.
local WIND = Color3.fromRGB(240, 236, 226)

local function wind(look: any, fx: Instance, name: string, origin: CFrame, k0: Vector3, k1: Vector3, spin: number, life: number, now: number)
	local part = fxMesh(fx, name, { Color = WIND, Material = Enum.Material.Neon, Transparency = 0.3, CastShadow = false })
	if part == nil then
		return
	end
	look.winds = look.winds or {}
	table.insert(look.winds, { part = part, name = name, origin = origin, k0 = k0, k1 = k1, spin = spin, at = now, life = life })
	placeMesh(part, name, origin, k0)
end

-- `count` gusts spaced round `origin`'s Y axis, all going the same way.
local function gusts(look: any, fx: Instance, count: number, origin: CFrame, k0: Vector3, k1: Vector3, spin: number, life: number, now: number)
	local yaw = math.random() * TAU
	for i = 1, count do
		wind(look, fx, "Gust", origin * CFrame.Angles(0, yaw + i / count * TAU, 0), k0, k1, spin, life, now)
	end
end

local function winds(look: any, now: number)
	local list = look.winds
	if list == nil then
		return
	end
	for i = #list, 1, -1 do
		local w = list[i]
		local p = (now - w.at) / w.life
		if p >= 1 or w.part.Parent == nil then
			w.part:Destroy()
			table.remove(list, i)
			continue
		end
		local k = w.k0:Lerp(w.k1, 1 - (1 - p) ^ 3)
		if p > 0.8 then
			local s = 1 - (p - 0.8) / 0.2
			k = if w.name == "Whirl" then Vector3.new(k.X * s, k.Y, k.Z * s) else Vector3.new(k.X, k.Y * s, k.Z)
		end
		placeMesh(w.part, w.name, w.origin * CFrame.Angles(0, w.spin * (now - w.at), 0), k)
	end
end

-- Cracks under him that open while he gathers himself (the leap's coil),
-- kept under `key` and widened to `radius`; `settle` leaves them on the
-- ground to sink away like the landing's.
local function coilCracks(look: any, fx: Instance, key: string, at: Vector3, radius: number)
	local cracks = keepMesh(look, fx, key, "Cracks", {})
	if cracks then
		if cracks:GetAttribute("Yaw") == nil then
			cracks:SetAttribute("Yaw", math.random() * TAU)
		end
		local yaw = cracks:GetAttribute("Yaw") :: number
		placeMesh(cracks, "Cracks", CFrame.new(at + UP * 0.05) * CFrame.Angles(0, yaw, 0), Vector3.new(radius, 10, radius))
	end
end

local function settle(look: any, key: string)
	local part = look.warns[key]
	if part then
		look.warns[key] = nil -- Moves.clear no longer owns it: it stays and sinks
		fadeAway(part, 2.5, 0.8)
	end
end

-- Flying rock off the landing.
local function rubble(fx: Instance, at: Vector3, count: number, speed: number)
	for i = 1, count do
		local chunk = LegendFx.mesh("boulder", "Rock" .. (i % 3 + 1))
		if chunk then
			chunk.Size *= 2.2 + (i % 4) * 0.4
			chunk.Parent = fx
		else
			chunk = fxPart(fx, { Size = Vector3.one * (0.8 + i % 3 * 0.5), Color = Color3.fromRGB(196, 150, 104), Material = Enum.Material.Sandstone }) :: any
		end
		local rock = chunk :: BasePart
		rock.Anchored = false
		rock.CanCollide = true
		local a = i / count * TAU + math.random() * 0.4
		rock.CFrame = CFrame.new(at + Judge.dirOf(a) * 3 + UP * 2) * CFrame.Angles(i, i * 2, 0)
		rock.AssemblyLinearVelocity = Judge.dirOf(a) * (speed * (0.6 + math.random() * 0.6)) + UP * (34 + math.random() * 26)
		rock.AssemblyAngularVelocity = Vector3.new(i, -i, i * 0.5)
		Debris:AddItem(rock, 2.6)
	end
end

-- Where he comes down: a crater of broken ground, cracks running far out
-- (two sets, crossed), a ring of wind blasting outward low over the ground,
-- rock, dust.
local function landFx(look: any, fx: Instance, at: Vector3, now: number)
	local yaw = math.random() * TAU
	local hall = look.model:GetAttribute("Phase") == 2
	local crater = fxMesh(fx, "Crater", { Color = if hall then HALL_CRATER else WHITE })
	if crater then
		placeMesh(crater, "Crater", CFrame.new(at) * CFrame.Angles(0, yaw, 0), Vector3.new(LP.radius * 0.7, 2.4, LP.radius * 0.7))
		fadeAway(crater, 4, 1)
	end
	for i, reach in { 2.3, 1.4 } do
		local cracks = fxMesh(fx, "Cracks", {})
		if cracks then
			placeMesh(cracks, "Cracks", CFrame.new(at + UP * (0.04 + 0.02 * i)) * CFrame.Angles(0, yaw + 0.4 * i, 0),
				Vector3.new(LP.radius * reach, 12, LP.radius * reach))
			fadeAway(cracks, 6, 1)
		end
	end
	local ground = CFrame.new(at + UP * 1.6)
	gusts(look, fx, 6, ground, Vector3.new(5, 3.4, 5), Vector3.new(LP.radius * 2.6, 1.4, LP.radius * 2.6), 1.2, 0.42, now)
	gusts(look, fx, 4, ground * CFrame.new(0, 2.4, 0), Vector3.new(4, 2.4, 4), Vector3.new(LP.radius * 1.8, 1, LP.radius * 1.8), -1.6, 0.36, now)
	local tones = dust(look)
	LegendFx.burst(at + UP * 3, LP.radius * 2, tones[1], WHITE, 0.55)
	LegendFx.puff(at + UP * 2, LP.radius * 2.2, tones, 1.4)
	LegendFx.ring(at + UP * 0.4, LP.radius * 3.4, WHITE, true, 0.55)
	LegendFx.ring(at + UP * 0.6, LP.radius * 4.6, WIND, true, 0.35)
	for i = 1, 8 do
		LegendFx.puff(at + Judge.dirOf(i / 8 * TAU) * LP.radius * 0.9 + UP, 8, tones, 1.0)
	end
	rubble(fx, at, 10, 40)
	soundAt(at, SOUNDS.slam, 1.8, 0.55)
	soundAt(at, SOUNDS.rubble, 1.5, 0.7)
	soundAt(at, SOUNDS.blast, 1.2, 0.5)
	shake(at, 1.0, 160)
end

local function leap(look: any, fx: Instance, t: number, now: number)
	local model = look.model
	local to = model:GetAttribute("LeapTo")
	local landing = Judge.leapLand()
	local landAt = model:GetAttribute("LandAt")
	local landed = typeof(landAt) == "number" and landAt >= look.stateAt
	-- The disc where he will land, and a red wall closing on its edge as he comes down.
	if typeof(to) == "Vector3" and not landed and t < landing + 0.15 then
		local centre = Vector3.new(to.X, to.Y + 0.12, to.Z)
		local disc = keepMesh(look, fx, "leapDisc", "Disc", WARN_DISC_MESH, WARN_DISC) :: BasePart
		discAt(disc, centre, LP.radius)
		local closing = keepMesh(look, fx, "leapClose", "Wave", { Color = WARN, Material = Enum.Material.Neon, Transparency = 0.05 })
		if closing then
			local r = LP.radius * (2.2 - 1.2 * math.clamp(t / landing, 0, 1))
			placeMesh(closing, "Wave", CFrame.new(centre), Vector3.new(r, 1.2, r))
		end
	else
		drop(look, "leapDisc")
		drop(look, "leapClose")
	end
	local base = Judge.base(look.root.CFrame).Position
	if t >= 0.08 and cue(look, "coil") then
		soundAt(base, SOUNDS.rubble, 1.0, 0.5)
		LegendFx.ring(base + UP * 0.4, 20, dust(look)[3], true, 0.45)
		LegendFx.puff(base + UP, 9, DARK, 0.8)
	end
	-- The coil (2026-12-03): the wind drawn in round him in two rushes, and
	-- the ground cracking open under his feet as he sinks (he only turns).
	if t >= 0.08 and t < LP.crouch then
		coilCracks(look, fx, "coilCracks", base, 3 + 11 * math.clamp(t / LP.crouch, 0, 1) ^ 2)
	end
	for i, at in { 0.1, 0.34 } do
		if t >= at and t < LP.crouch and cue(look, "draw" .. i) then
			local middle = CFrame.new(base + UP * (3 + 2 * i))
			gusts(look, fx, 3, middle, Vector3.new(15, 2.6, 15), Vector3.new(4, 1.2, 4), 6 + 2 * i, 0.42, now)
			soundAt(base, SOUNDS.rush, 0.8, 0.6 + 0.15 * i)
		end
	end
	if t >= LP.crouch and cue(look, "launch") then
		settle(look, "coilCracks")
		local tones = dust(look)
		LegendFx.puff(base + UP, 18, tones, 1.1)
		LegendFx.burst(base + UP * 2, 14, tones[1], WHITE, 0.4)
		LegendFx.ring(base + UP * 0.4, 36, WHITE, true, 0.5)
		-- A whirlwind torn up off the ground with him, and gusts blown out flat.
		wind(look, fx, "Whirl", CFrame.new(base), Vector3.new(5, 6, 5), Vector3.new(9, 30, 9), 16, 0.5, now)
		gusts(look, fx, 5, CFrame.new(base + UP * 1.4), Vector3.new(4, 2.6, 4), Vector3.new(24, 1, 24), 2, 0.38, now)
		rubble(fx, base, 5, 18)
		soundAt(base, SOUNDS.whoosh, 1.6, 0.5)
		soundAt(base, SOUNDS.slam, 1.1, 0.75)
		shake(base, 0.5, 100)
	end
	-- In the air: dark smoke trailing off him, and rings of wind torn off
	-- round him that stay where he passed.
	if t >= LP.crouch and t < landing and now - (look.trailAt or 0) >= 0.05 then
		look.trailAt = now
		LegendFx.puff(look.root.Position - UP * 3, 8, DARK, 0.45)
	end
	if t >= LP.crouch and t < landing and now - (look.whirlAt or 0) >= 0.12 then
		look.whirlAt = now
		local body = look.root.CFrame * CFrame.new(0, -1.6 * S, 0)
		wind(look, fx, "Whirl", CFrame.new(body.Position), Vector3.new(3.4 * S, 3.4 * S, 3.4 * S), Vector3.new(4.4 * S, 3.8 * S, 4.4 * S), 12, 0.28, now)
	end
end

-- The leash -------------------------------------------------------------------------

local RAWHIDE = Color3.fromRGB(150, 108, 66)
local ROPE_SEGMENTS = 12
local NOOSE_SEGMENTS = 12

-- His right hand (the arm block's end) where the clips have put it: down the
-- forearm when he has one (JudgeMesh.joints: the elbow is a twentieth of the
-- arm below its middle, so the hand is 0.45 of the arm past the elbow).
local function handOf(look: any): Vector3
	local arm = look.model:FindFirstChild("Right Arm")
	local forearm = look.model:FindFirstChild("JudgeRightForearm")
	if arm and arm:IsA("BasePart") and forearm and forearm:IsA("BasePart") then
		return forearm.CFrame:PointToWorldSpace(Vector3.new(0, -arm.Size.Y * 0.45, 0))
	elseif arm and arm:IsA("BasePart") then
		return arm.CFrame:PointToWorldSpace(Vector3.new(0, -arm.Size.Y / 2, 0))
	end
	return look.root.CFrame:PointToWorldSpace(Judge.LASSO)
end

-- A short length of rope from `a` to `b`, kept under `key`.
local function ropeBit(look: any, fx: Instance, key: string, a: Vector3, b: Vector3, thick: number)
	local seg = keep(look, fx, key, { Color = RAWHIDE, Material = Enum.Material.SmoothPlastic })
	local length = (b - a).Magnitude
	seg.Size = Vector3.new(thick, thick, length + thick * 0.6)
	seg.CFrame = if length > 1e-3 then CFrame.lookAt((a + b) / 2, b) else CFrame.new(a)
end

-- The rope from his hand `a` to `b`, sagging `sag` studs in the middle.
local function rope(look: any, fx: Instance, a: Vector3, b: Vector3, sag: number)
	local last = a
	for i = 1, ROPE_SEGMENTS do
		local p = i / ROPE_SEGMENTS
		local at = a:Lerp(b, p) - UP * (sag * 4 * p * (1 - p))
		ropeBit(look, fx, "rope" .. i, last, at, 0.5)
		last = at
	end
end

-- The noose: a flat loop of rope round `centre`, turned `spin` radians.
local function noose(look: any, fx: Instance, centre: Vector3, radius: number, spin: number)
	for i = 1, NOOSE_SEGMENTS do
		local a0 = (i - 1) / NOOSE_SEGMENTS * TAU + spin
		local a1 = i / NOOSE_SEGMENTS * TAU + spin
		local p0 = centre + Vector3.new(math.cos(a0), 0, math.sin(a0)) * radius
		local p1 = centre + Vector3.new(math.cos(a1), 0, math.sin(a1)) * radius
		ropeBit(look, fx, "noose" .. i, p0, p1, 0.6)
	end
end

local function dropRope(look: any)
	for i = 1, ROPE_SEGMENTS do
		drop(look, "rope" .. i)
	end
	for i = 1, NOOSE_SEGMENTS do
		drop(look, "noose" .. i)
	end
end

-- A red disc on the ground at `centre` and a red wall closing in on its edge
-- as `p` (0 to 1) runs out (the leap's warning).
local function closingDisc(look: any, fx: Instance, key: string, centre: Vector3, radius: number, p: number)
	local disc = keepMesh(look, fx, key, "Disc", WARN_DISC_MESH, WARN_DISC) :: BasePart
	discAt(disc, centre, radius)
	local closing = keepMesh(look, fx, key .. "Close", "Wave", { Color = WARN, Material = Enum.Material.Neon, Transparency = 0.05 })
	if closing then
		local r = radius * (2.2 - 1.2 * math.clamp(p, 0, 1))
		placeMesh(closing, "Wave", CFrame.new(centre), Vector3.new(r, 1.2, r))
	end
end

local function dropDisc(look: any, key: string)
	drop(look, key)
	drop(look, key .. "Close")
end

local function leash(look: any, fx: Instance, t: number, now: number)
	local model = look.model
	local lands = Judge.leashLands()
	local to = model:GetAttribute("LassoTo")
	local thrownAt = model:GetAttribute("LassoAt")
	local thrown = typeof(thrownAt) == "number" and thrownAt >= look.stateAt
	local hand = handOf(look)
	-- The ring where the noose will fall, a wall closing on it as it comes down.
	if typeof(to) == "Vector3" and t < lands + 0.05 then
		closingDisc(look, fx, "lassoDisc", to + UP * 0.12, N.radius, t / lands)
	else
		dropDisc(look, "lassoDisc")
	end
	if not thrown then
		-- Whirling: the noose going round over his hand, a whoosh each turn.
		if t >= 0.1 then
			local centre = hand + UP * (0.9 * S)
			noose(look, fx, centre, 1.5 * S, now * 10)
			ropeBit(look, fx, "rope1", hand, centre + Vector3.new(math.cos(now * 10), 0, math.sin(now * 10)) * 1.5 * S, 0.5)
			if cue(look, "whirl" .. math.floor(t / 0.48)) then
				soundAt(hand, SOUNDS.whoosh, 0.8, 1.3)
			end
		end
		return
	end
	local from = model:GetAttribute("LassoFrom")
	local p = (now - (thrownAt :: number)) / N.flight
	if p < 1 and typeof(from) == "Vector3" and typeof(to) == "Vector3" then
		-- In the air: high over anything in the way, opening as it goes.
		if cue(look, "throw") then
			soundAt(hand, SOUNDS.whoosh, 1.4, 0.9)
		end
		local open = math.clamp(p, 0, 1)
		local at = Judge.noose(from, to, open)
		noose(look, fx, at, 1.5 * S + (N.radius * 0.85 - 1.5 * S) * open, now * 4)
		rope(look, fx, hand, at, 4)
		return
	end
	local leashAt = model:GetAttribute("LeashAt")
	local caught = typeof(leashAt) == "number" and leashAt >= look.stateAt
	if not caught then
		-- Missed: it lies where it fell, then he reels it in.
		if typeof(to) ~= "Vector3" then
			dropRope(look)
			return
		end
		local grace = 0.25 -- a catch (LeashAt) is still on its way from the server
		if t < lands + grace then
			noose(look, fx, to + UP * 0.3, N.radius * 0.85, 0)
			rope(look, fx, hand, to + UP * 0.3, 2)
			return
		end
		if cue(look, "miss") then
			LegendFx.puff(to + UP, 6, dust(look), 0.6)
		end
		local q = math.clamp((t - lands - grace) / (N.reel - grace), 0, 1)
		if q >= 1 then
			dropRope(look)
			return
		end
		local at = to + UP * 0.3
		at = at:Lerp(hand, q * q)
		noose(look, fx, at, N.radius * 0.85 * (1 - 0.7 * q), 0)
		rope(look, fx, hand, at, 2 * (1 - q))
		return
	end
	-- Caught: the noose round them, the rope taut, the yank; then he leaps.
	local id = model:GetAttribute("Leashed")
	local who = if typeof(id) == "number" then Players:GetPlayerByUserId(id) else nil
	local root = who and who.Character and who.Character:FindFirstChild("HumanoidRootPart")
	if cue(look, "caught") then
		local at = if root and root:IsA("BasePart") then root.Position else to :: Vector3
		LegendFx.burst(at, 8, WARN, WHITE, 0.4)
		LegendFx.ring(at, 10, RAWHIDE, false, 0.4)
		soundAt(at, SOUNDS.snap, 1.3, 0.7)
		soundAt(look.root.Position, SOUNDS.laugh, 1.3, 0.6)
		shake(at, 0.5, 40)
	end
	local launchAt = Judge.leashLaunch()
	if root and root:IsA("BasePart") and t < launchAt + 0.08 then
		noose(look, fx, root.Position, 1.6, 0)
		rope(look, fx, hand, root.Position, 0.3)
	else
		dropRope(look)
	end
	local smash = Judge.leashSmash()
	local leapTo = model:GetAttribute("LeapTo")
	local landAt = model:GetAttribute("LandAt")
	local landed = typeof(landAt) == "number" and landAt >= look.stateAt
	if t >= launchAt - 0.05 and t < smash + 0.15 and not landed and typeof(leapTo) == "Vector3" then
		closingDisc(look, fx, "leapDisc", leapTo + UP * 0.12, N.slam, (t - launchAt) / N.air)
	else
		dropDisc(look, "leapDisc")
	end
	local base = Judge.base(look.root.CFrame).Position
	if t >= launchAt and cue(look, "launch") then
		local tones = dust(look)
		LegendFx.puff(base + UP, 14, tones, 1.0)
		LegendFx.ring(base + UP * 0.4, 30, WHITE, true, 0.5)
		soundAt(base, SOUNDS.whoosh, 1.5, 0.5)
		shake(base, 0.4, 90)
	end
	if t >= launchAt and t < smash and now - (look.trailAt or 0) >= 0.05 then
		look.trailAt = now
		LegendFx.puff(look.root.Position - UP * 3, 8, DARK, 0.45)
	end
end

-- The chase ------------------------------------------------------------------------

-- A red mark over a player's head (the chase's hunted, kept in look.huntedMark).
local function huntedMark(look: any, fx: Instance, head: BasePart)
	local mark = look.huntedMark
	if mark == nil or mark.Parent == nil then
		local gui = Instance.new("BillboardGui")
		gui.Name = "JudgeHunted"
		gui.Size = UDim2.fromOffset(60, 60)
		gui.StudsOffset = Vector3.new(0, 3.4, 0)
		gui.AlwaysOnTop = true
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, 1)
		label.Font = Enum.Font.GothamBlack
		label.Text = "\u{25BC}"
		label.TextScaled = true
		label.TextColor3 = WARN
		label.TextStrokeTransparency = 0
		label.Parent = gui
		look.huntedMark = gui
		mark = gui
	end
	mark.Adornee = head
	mark.Parent = fx
	local label = mark:FindFirstChildOfClass("TextLabel")
	if label then
		label.TextTransparency = 0.25 * math.sin(os.clock() * 14) ^ 2
	end
end

local function chase(look: any, fx: Instance, t: number, now: number)
	local model = look.model
	local id = model:GetAttribute("Hunted")
	local who = if typeof(id) == "number" then Players:GetPlayerByUserId(id) else nil
	local head = who and who.Character and who.Character:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		huntedMark(look, fx, head)
	elseif look.huntedMark then
		look.huntedMark:Destroy()
		look.huntedMark = nil
	end
	local base = Judge.base(look.root.CFrame).Position
	if cue(look, "hunt") then
		soundAt(look.root.Position, SOUNDS.laugh, 1.5, 0.55)
	end
	if t < CH.windup then
		if now - (look.trailAt or 0) >= 0.1 then
			look.trailAt = now
			LegendFx.puff(base + look.root.CFrame.LookVector * 2 + UP, 6, dust(look), 0.5)
		end
		return
	end
	if cue(look, "charge") then
		LegendFx.ring(base + UP * 0.4, 30, dust(look)[3], true, 0.5)
		LegendFx.puff(base + UP, 12, dust(look), 0.9)
		soundAt(base, SOUNDS.whoosh, 1.5, 0.6)
		shake(base, 0.4, 80)
	end
	-- Running: the red strip where he catches, dust kicked up behind.
	local v = look.root.AssemblyLinearVelocity
	local speed = Vector3.new(v.X, 0, v.Z).Magnitude
	if speed > CH.speed * 0.6 then
		local look3 = look.root.CFrame.LookVector
		local dir = Vector3.new(look3.X, 0, look3.Z)
		dir = if dir.Magnitude > 1e-3 then dir.Unit else Vector3.new(0, 0, -1)
		strip(keep(look, fx, "lane", WARN_STRIP), base - dir * 2, dir, CH.reach + 6, CH.width, groundY(base) + 0.15)
		if now - (look.trailAt or 0) >= 0.06 then
			look.trailAt = now
			LegendFx.puff(base - dir * 4 + UP, 7, dust(look), 0.7)
		end
	else
		drop(look, "lane")
	end
	-- A rock he ran through: it bursts.
	local smashAt = model:GetAttribute("SmashAt")
	if typeof(smashAt) == "number" and smashAt >= look.stateAt and look.smashSeen ~= smashAt then
		look.smashSeen = smashAt
		local name = model:GetAttribute("Smashed")
		local folder = Workspace:FindFirstChild("Judge")
		local rock = if typeof(name) == "string" and folder then folder:FindFirstChild(name) else nil
		local at = if rock and rock:IsA("Model") then rock:GetPivot().Position else look.root.Position
		LegendFx.burst(at + UP * 2, 16, SAND[2], WHITE, 0.5)
		LegendFx.puff(at + UP * 2, 18, SAND, 1.2)
		rubble(fx, at, 9, 46)
		soundAt(at, SOUNDS.rubble, 1.6, 0.8)
		soundAt(at, SOUNDS.slam, 1.3, 0.7)
		shake(at, 0.7, 90)
	end
	-- Someone he ran into.
	local caught = model:GetAttribute("CaughtAt")
	if typeof(caught) == "number" and caught >= look.stateAt and cue(look, "caught" .. caught) then
		local at = look.root.CFrame:PointToWorldSpace(Judge.GRAB)
		LegendFx.burst(at, 10, WARN, WHITE, 0.45)
		LegendFx.ring(at, 14, WHITE, false, 0.45)
		soundAt(at, SOUNDS.slam, 1.4, 1.1)
		shake(at, 0.6, 50)
	end
end

-- The stomp ----------------------------------------------------------------------

-- The red ring at his feet closing in until the slam (the slam and its
-- wall are a landing: Moves.walls). As his knee comes up the wind is
-- dragged in round him.
local function stomp(look: any, fx: Instance, t: number, now: number)
	local base = Judge.base(look.root.CFrame).Position
	if cue(look, "coil") then
		LegendFx.puff(base + UP, 8, dust(look), 0.5)
		gusts(look, fx, 3, CFrame.new(base + UP * 4), Vector3.new(13, 2.4, 13), Vector3.new(4, 1, 4), 8, Judge.STOMP.windup, now)
		soundAt(base, SOUNDS.rush, 0.7, 0.8)
	end
	if t < Judge.STOMP.windup then
		closingDisc(look, fx, "stompDisc", base + UP * 0.12, Judge.STOMP.radius, t / Judge.STOMP.windup)
	else
		dropDisc(look, "stompDisc")
	end
end

-- A wall rolling out from `origin` (Moves.walls moves it): the Wave mesh,
-- or a ring of segments while it has not loaded.
local WALL_SEGMENTS = 36
local function newWall(fx: Instance, colour: Color3, origin: Vector3, at: number, speed: number, reach: number, height: number): any
	local parts = {}
	local mesh = fxMesh(fx, "Wave", { Color = colour, Material = Enum.Material.Neon, Transparency = 0.1 })
	if mesh then
		parts[1] = mesh
	else
		for k = 1, WALL_SEGMENTS do
			parts[k] = fxPart(fx, { Color = colour, Material = Enum.Material.Neon, Transparency = 0.15 })
		end
	end
	return { parts = parts, origin = origin, at = at, speed = speed, reach = reach, height = height }
end

local function dropWall(w: any)
	for _, part in w.parts do
		part:Destroy()
	end
end

local function roar(look: any, fx: Instance, t: number, now: number)
	local model = look.model
	local base = Judge.base(look.root.CFrame).Position
	local head = look.root.CFrame:PointToWorldSpace(Vector3.new(0, 1.75 * S, -0.3 * S))
	if cue(look, "growl") then
		soundAt(head, SOUNDS.laugh, 1.7, 0.42)
	end
	-- Gathering: dark smoke drawn in round his feet.
	if t < RO.blast and now - (look.gatherAt or 0) >= 0.06 then
		look.gatherAt = now
		local r = RO.radius * (1 - t / RO.blast) * 0.8 + 3
		LegendFx.puff(base + Judge.dirOf(math.random() * TAU) * r + UP * 2, 7, DARK, 0.4)
	end
	local roarAt = model:GetAttribute("RoarAt")
	if typeof(roarAt) == "number" and roarAt >= look.stateAt - 0.1 and cue(look, "blast") then
		LegendFx.burst(head, 28, DARK[1], BLOOD, 0.6)
		LegendFx.ring(head, 48, BLOOD, false, 0.5)
		for i, size in { RO.radius * 2, RO.radius * 3, RO.radius * 4.2 } do
			task.delay((i - 1) * 0.1, function()
				LegendFx.ring(base + UP * 0.4, size, if i == 1 then WHITE else BLOOD, true, 0.55)
			end)
		end
		local tones = dust(look)
		for i = 1, 10 do
			LegendFx.puff(base + Judge.dirOf(i / 10 * TAU) * RO.radius * 0.65 + UP, 9, tones, 0.9)
		end
		soundAt(base, SOUNDS.blast, 1.6, 0.55)
		soundAt(base, SOUNDS.slam, 1.3, 0.45)
		shake(base, 1.0, 150)
		look.walls = look.walls or {}
		table.insert(look.walls, newWall(fx, BLOOD, base, now, RO.radius / 0.3, RO.radius, 6))
	end
end

-- Walls rolling out along the ground: the shock wall after a leap (to
-- jump, the server's LEAP.wave numbers) and the roar's blast edge.
function Moves.walls(look: any, fx: Instance, now: number)
	look.walls = look.walls or {}
	local model = look.model
	local landAt = model:GetAttribute("LandAt")
	if typeof(landAt) == "number" and look.landSeen ~= landAt then
		look.landSeen = landAt
		local at = model:GetAttribute("LeapTo")
		if typeof(at) == "Vector3" and now - landAt < 1 then
			landFx(look, fx, at, now)
			local wave = LP.wave
			table.insert(look.walls, newWall(fx, WALL, at, landAt, wave.speed, wave.reach, wave.height))
		end
	end
	for i = #look.walls, 1, -1 do
		local w = look.walls[i]
		local radius = (now - w.at) * w.speed
		if radius > w.reach or w.parts[1].Parent == nil then
			dropWall(w)
			table.remove(look.walls, i)
			continue
		end
		local r = math.max(radius, 0.5)
		local fade = math.clamp((w.reach - radius) / (w.reach * 0.25), 0, 1)
		local height = w.height * (0.6 + 0.4 * fade)
		local first = w.parts[1]
		if first:IsA("MeshPart") then
			placeMesh(first, "Wave", CFrame.new(w.origin) * CFrame.Angles(0, radius * 0.015, 0), Vector3.new(r, height, r))
			first.Transparency = 1 - 0.95 * fade
		else
			local count = #w.parts
			local length = 2 * math.pi * r / count + 0.15
			for k, part in w.parts do
				local a = (k - 0.5) / count * TAU
				local spot = w.origin + Judge.dirOf(a) * r + UP * (height / 2)
				part.Size = Vector3.new(0.8, height, length)
				part.CFrame = CFrame.lookAt(spot, spot + Judge.dirOf(a + math.pi / 2))
				part.Transparency = 1 - 0.85 * fade
			end
		end
	end
end

-- Every step he takes shakes the ground: dust under the foot, a thud.
local STILL = { idle = true, gone = true, curtain = true, cutscene = true, fade = true }
local NEAR = 300 -- studs from the camera: past this, no steps or smoke on this device

local function far(look: any): boolean
	local camera = Workspace.CurrentCamera
	return camera == nil or (camera.CFrame.Position - look.root.Position).Magnitude > NEAR
end

local function footsteps(look: any, fx: Instance, now: number)
	if STILL[look.state] or far(look) then
		look.stepFrom = nil
		return
	end
	local base = Judge.base(look.root.CFrame).Position
	local from = look.stepFrom
	if from == nil then
		look.stepFrom = base
		return
	end
	-- Running (the Run clip, 2026-12-03): fewer, heavier steps, each foot
	-- stamped down from high up: a bigger thud, dust kicked out, the ground
	-- cracking under it.
	local velocity = look.root.AssemblyLinearVelocity
	local running = Vector3.new(velocity.X, 0, velocity.Z).Magnitude >= Judge.RUN_FROM
	local step = if running then Judge.RUN_STEP else Judge.WALK_STRIDE / 2
	local moved = Vector3.new(base.X - from.X, 0, base.Z - from.Z).Magnitude
	if moved < step then
		return
	end
	look.stepFrom = base
	if moved > step * 4 then
		return -- a leap or a move to the hall, not a step
	end
	local y = groundY(base)
	if math.abs(base.Y - y) > 2.5 then
		return -- in the air
	end
	look.foot = -(look.foot or 1)
	local foot = look.root.CFrame:PointToWorldSpace(Vector3.new(look.foot * 0.5 * S, -Judge.ROOT_Y, -0.3 * S))
	local at = Vector3.new(foot.X, y + 0.6, foot.Z)
	if running then
		LegendFx.puff(at, 10, dust(look), 0.7)
		LegendFx.ring(at, 12, dust(look)[3], true, 0.3)
		local cracks = fxMesh(fx, "Cracks", {})
		if cracks then
			placeMesh(cracks, "Cracks", CFrame.new(Vector3.new(at.X, y + 0.05, at.Z)) * CFrame.Angles(0, math.random() * TAU, 0), Vector3.new(4.5, 6, 4.5))
			fadeAway(cracks, 1.4, 0.5)
		end
		soundAt(at, SOUNDS.slam, 0.6, 0.38 + math.random() * 0.06)
		shake(at, 0.24, 60)
		return
	end
	LegendFx.puff(at, 6, dust(look), 0.6)
	soundAt(at, SOUNDS.slam, 0.4, 0.42 + math.random() * 0.06)
	shake(at, 0.14, 50)
end

-- Dark smoke curling round his feet while he fights; once enraged, embers
-- and a red glow in his eyes.
local function aura(look: any, now: number)
	local model = look.model
	local enraged = model:GetAttribute("Enraged") == true and not STILL[look.state]
	local head = model:FindFirstChild("JudgeHead")
	if enraged and head and head:IsA("BasePart") then
		if look.eyeLight == nil or look.eyeLight.Parent == nil then
			local light = Instance.new("PointLight")
			light.Name = "JudgeEyes"
			light.Color = BLOOD
			light.Range = 16
			light.Brightness = 3
			light.Shadows = false
			light.Parent = head
			look.eyeLight = light
		end
	elseif look.eyeLight then
		look.eyeLight:Destroy()
		look.eyeLight = nil
	end
	if STILL[look.state] or look.state == "beaten" or look.state == "fallen" or far(look) then
		return
	end
	local gap = if enraged then 0.1 else 0.28
	if now - (look.auraAt or 0) < gap then
		return
	end
	look.auraAt = now
	local a = math.random() * TAU
	local at = Judge.base(look.root.CFrame).Position + Judge.dirOf(a) * (0.6 + math.random() * 0.9) * S + UP * (0.4 + math.random() * 1.6)
	LegendFx.puff(at, if enraged then 7 else 5.5, if enraged then EMBER else DARK, if enraged then 0.8 else 1.1)
end

local BY_STATE = {
	leap = leap,
	roar = roar,
	taunt = taunt,
	rifle = rifle,
	quickdraw = quickdraw,
	leash = leash,
	chase = chase,
	stomp = stomp,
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
	if state ~= "chase" and look.huntedMark then
		look.huntedMark:Destroy()
		look.huntedMark = nil
	end
	if state ~= "wager" and state ~= "stagger" then
		look.flipHealth = nil
		look.flashed = nil
	end
	Moves.flights(look, fx, now)
	Moves.rings(look, fx, now)
	Moves.walls(look, fx, now)
	footsteps(look, fx, now)
	winds(look, now)
	aura(look, now)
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
	for _, w in look.walls or {} do
		dropWall(w)
	end
	look.walls = {}
	for _, w in look.winds or {} do
		w.part:Destroy()
	end
	look.winds = {}
	for _, item in { look.lump, look.accusedMark, look.huntedMark, look.rockBox, look.eyeLight } do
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
