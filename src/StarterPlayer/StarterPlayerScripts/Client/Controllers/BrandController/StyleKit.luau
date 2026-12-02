--[[
	BrandController.StyleKit: the anime looks a Brand's art can be drawn in.
	User, 2026-12-02: the Legendaries "all look similar ... i want to get
	different anime styles but have the same underlying stuff". Every
	Legendary still runs on the same pipeline (its Tables.Brands row,
	Movement.Brand timing, BrandService damage, a clip, an art module); the
	art module draws with one of these kits, so any Brand can be dressed in
	any look.

	Screen (call them only for viewers near the moment: StyleKit.near)
	  grade(props)          a ColorCorrection on this screen until :stop()
	  letterbox(share)      black cinema bars slide in, out on :close()
	  silhouettes(models, fill, rim)  the models filled flat (Highlights)
	                        until :stop()
	  flash(colour, frames) the whole screen one colour for a few frames; with
	                        flash reduction a light tint instead
	  word(at, text, size, fill, stroke, life)  a big word slammed into the
	                        world (onomatopoeia, a countdown)
	Sunset   spaghetti-western anime (Trigun, Cowboy Bebop): sun(radius) a
	         striped setting sun to :place(centre, facing); tumbleweed(from,
	         to, seconds)
	Ink      sumi-e (Okami, Samurai Champloo): splat, flick (a brush stroke
	         beam), spikes (ink blades out of the ground), cloud
	Neon     Trigger polygons (Promare, Edgerunners): shards, hex (a hexagon
	         ring), star (a burst of long triangles); PALETTE
	Manga    impact frames (Jujutsu Kaisen, One Punch Man): impact (Feel's
	         stark black-and-white frame), speedLines, bolt (crackling
	         lightning), sparks

	Moving pieces are stepped by StyleKit.update(dt), from BrandController's
	RenderStepped. Light cuts off, nothing fades out, everything keeps moving
	(the Brand art rules, README "Art direction for Brand effects").
]]

local Debris = game:GetService("Debris")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local FeelTuning = require(ReplicatedStorage.Shared.Tables.FeelTuning)
local VfxArt = require(ReplicatedStorage.Shared.Tables.VfxArt)
local LegendFx = require(script.Parent.LegendFx)

local StyleKit = {}

local TAU = 2 * math.pi
local FRAME = 1 / 60
local NEAR = 90 -- studs: who counts as watching
local LONGEST = 8 -- seconds anything here may live, whatever happens

type Piece = { age: number, life: number, step: (Piece, number, number) -> (), stop: ((Piece) -> ())?, [string]: any }
local pieces: { Piece } = {}

local function add(life: number, step: (Piece, number, number) -> (), stop: ((Piece) -> ())?): Piece
	local piece: Piece = { age = 0, life = math.max(life, FRAME), step = step, stop = stop }
	table.insert(pieces, piece)
	return piece
end

function StyleKit.update(dt: number)
	for i = #pieces, 1, -1 do
		local piece = pieces[i]
		piece.age += dt
		local u = piece.age / piece.life
		if u >= 1 then
			table.remove(pieces, i)
			if piece.stop then
				piece.stop(piece)
			end
		else
			piece.step(piece, u, dt)
		end
	end
end

local function holder(): Instance
	return Workspace:FindFirstChild("Effects") or Workspace
end

local function part(props: { [string]: any }): BasePart
	local p = LegendFx.part(props)
	p.Parent = holder()
	return p
end

local function reduced(): boolean
	return FeelTuning.settings.flashReduction == true
end

local function calm(): boolean
	return FeelTuning.settings.reduceMotion == true
end

local function screen(name: string, order: number): ScreenGui?
	local player = Players.LocalPlayer
	local gui = player and player:FindFirstChildOfClass("PlayerGui")
	if gui == nil then
		return nil
	end
	local s = Instance.new("ScreenGui")
	s.Name = name
	s.IgnoreGuiInset = true
	s.ResetOnSpawn = false
	s.DisplayOrder = order
	s.Parent = gui
	Debris:AddItem(s, LONGEST)
	return s
end

-- Is this screen's camera close enough to `position` to be part of the moment?
function StyleKit.near(position: Vector3, within: number?): boolean
	local camera = Workspace.CurrentCamera
	return camera ~= nil and (camera.CFrame.Position - position).Magnitude <= (within or NEAR)
end

-- Is the local player's character one of `models`?
function StyleKit.involves(models: { Model? }): boolean
	local character = Players.LocalPlayer and Players.LocalPlayer.Character
	if character == nil then
		return false
	end
	for _, model in models do
		if model == character then
			return true
		end
	end
	return false
end

-- Screen --------------------------------------------------------------------

function StyleKit.grade(props: { [string]: any })
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Name = "StyleGrade"
	for key, value in props do
		(cc :: any)[key] = value
	end
	cc.Parent = Lighting
	Debris:AddItem(cc, LONGEST)
	return {
		set = function(more: { [string]: any })
			for key, value in more do
				(cc :: any)[key] = value
			end
		end,
		stop = function()
			cc:Destroy()
		end,
	}
end

function StyleKit.letterbox(share: number?)
	local goal = share or 0.12
	local gui = screen("StyleLetterbox", 4)
	local bars: { Frame } = {}
	if gui then
		for i, anchor in { 0, 1 } do
			local bar = Instance.new("Frame")
			bar.Name = "Bar"
			bar.BorderSizePixel = 0
			bar.BackgroundColor3 = Color3.new(0, 0, 0)
			bar.AnchorPoint = Vector2.new(0, anchor)
			bar.Position = UDim2.fromScale(0, anchor)
			bar.Size = UDim2.fromScale(1, 0)
			bar.Parent = gui
			bars[i] = bar
		end
	end
	local open = true
	local piece = add(LONGEST, function(p, _u, dt)
		local target = if open then goal else 0
		local h = p.h :: number
		local stepBy = dt / 0.12 * goal
		h = if h < target then math.min(target, h + stepBy) else math.max(target, h - stepBy)
		p.h = h
		for _, bar in bars do
			bar.Size = UDim2.fromScale(1, h)
		end
		if not open and h <= 0 then
			p.age = p.life
		end
	end, function()
		if gui then
			gui:Destroy()
		end
	end)
	piece.h = 0
	return {
		close = function()
			open = false
		end,
	}
end

function StyleKit.silhouettes(models: { Model? }, fill: Color3, rim: Color3?)
	local list: { Highlight } = {}
	for _, model in models do
		if model and model.Parent then
			local h = Instance.new("Highlight")
			h.Name = "StyleSilhouette"
			h.FillColor = fill
			h.FillTransparency = 0
			h.OutlineColor = rim or fill
			h.OutlineTransparency = if rim then 0 else 1
			h.DepthMode = Enum.HighlightDepthMode.Occluded
			h.Adornee = model
			h.Parent = holder()
			Debris:AddItem(h, LONGEST)
			table.insert(list, h)
		end
	end
	return {
		stop = function()
			for _, h in list do
				h:Destroy()
			end
		end,
	}
end

function StyleKit.flash(colour: Color3, frames: number?)
	local gui = screen("StyleFlash", 6)
	if gui == nil then
		return
	end
	local soft = reduced()
	local f = Instance.new("Frame")
	f.BorderSizePixel = 0
	f.BackgroundColor3 = colour
	f.BackgroundTransparency = if soft then 0.75 else 0
	f.Size = UDim2.fromScale(1, 1)
	f.Parent = gui
	add((if soft then 4 else (frames or 2)) * FRAME, function() end, function()
		gui:Destroy()
	end)
end

function StyleKit.word(at: Vector3, text: string, size: number, fill: Color3, stroke: Color3, life: number, font: Enum.Font?)
	local anchor = Instance.new("Attachment")
	anchor.Name = "StyleWord"
	anchor.WorldPosition = at
	anchor.Parent = Workspace.Terrain
	Debris:AddItem(anchor, LONGEST)
	local board = Instance.new("BillboardGui")
	board.Size = UDim2.new(size * math.max(1, (utf8.len(text) or 1) * 0.62), 0, size, 0)
	board.AlwaysOnTop = true
	board.LightInfluence = 0
	board.Adornee = anchor
	board.Parent = anchor
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, 0.5)
	label.Size = UDim2.fromScale(1, 1)
	label.TextScaled = true
	label.Font = font or Enum.Font.Bangers
	label.TextColor3 = fill
	label.Text = text
	label.Rotation = math.random(-9, 9)
	local edge = Instance.new("UIStroke")
	edge.Color = stroke
	edge.Thickness = 4
	edge.Parent = label
	label.Parent = board
	add(life, function(p)
		-- slammed in oversized for two frames, then held with a jitter
		local pop = if p.age < 2 * FRAME then 1.35 else 1
		label.Size = UDim2.fromScale(pop, pop)
		label.Position = UDim2.fromScale(0.5 + (math.random() - 0.5) * 0.03, 0.5 + (math.random() - 0.5) * 0.03)
	end, function()
		anchor:Destroy()
	end)
end

-- Sunset ----------------------------------------------------------------------

local Sunset = {}
StyleKit.Sunset = Sunset

Sunset.SUN = Color3.fromRGB(255, 120, 46)
Sunset.HALO = Color3.fromRGB(255, 214, 140)
Sunset.BAND = Color3.fromRGB(196, 58, 40)
Sunset.SHADOW = Color3.fromRGB(14, 8, 10)
Sunset.GRADE = { TintColor = Color3.fromRGB(255, 176, 120), Saturation = -0.25, Contrast = 0.3, Brightness = -0.04 }

-- A flat two-tone sun with bands across its lower half, facing `facing`.
function Sunset.sun(radius: number)
	local folder = Instance.new("Folder")
	folder.Name = "StyleSun"
	folder.Parent = holder()
	Debris:AddItem(folder, LONGEST)
	local disc = part({ Name = "Sun", Shape = Enum.PartType.Cylinder, Material = Enum.Material.Neon, Color = Sunset.SUN, Size = Vector3.new(0.4, radius * 2, radius * 2) })
	local halo = part({ Name = "Halo", Shape = Enum.PartType.Cylinder, Material = Enum.Material.Neon, Color = Sunset.HALO, Size = Vector3.new(0.3, radius * 2.3, radius * 2.3) })
	disc.Parent = folder
	halo.Parent = folder
	local bands = {}
	for i, y in { -0.15, -0.38, -0.58, -0.76 } do
		local height = radius * (0.06 + 0.025 * i)
		local width = 2 * radius * math.sqrt(math.max(0, 1 - y * y)) * 0.98
		local band = part({ Name = "Band", Material = Enum.Material.Neon, Color = Sunset.BAND, Size = Vector3.new(width, height, 0.2) })
		band.Parent = folder
		table.insert(bands, { part = band, y = y * radius })
	end
	return {
		place = function(centre: Vector3, facing: Vector3)
			local look = CFrame.lookAt(centre, centre + facing)
			local parts, cframes = { disc, halo }, { look * CFrame.Angles(0, math.pi / 2, 0), look * CFrame.new(0, 0, 0.4) * CFrame.Angles(0, math.pi / 2, 0) }
			for _, band in bands do
				table.insert(parts, band.part)
				table.insert(cframes, look * CFrame.new(0, band.y, -0.35))
			end
			Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
		end,
		destroy = function()
			folder:Destroy()
		end,
	}
end

-- A tumbleweed bouncing from `from` to `to` over `seconds`.
function Sunset.tumbleweed(from: Vector3, to: Vector3, seconds: number)
	local ball = part({ Name = "Tumbleweed", Shape = Enum.PartType.Ball, Material = Enum.Material.Fabric, Color = Color3.fromRGB(176, 138, 88), Size = Vector3.new(2.4, 2.4, 2.4) })
	local axis = (to - from).Unit:Cross(Vector3.yAxis)
	add(seconds, function(_p, u)
		local at = from:Lerp(to, u) + Vector3.new(0, 1.2 + math.abs(math.sin(u * 9)) * 1.6, 0)
		ball.CFrame = CFrame.new(at) * CFrame.fromAxisAngle(axis.Magnitude > 1e-3 and axis.Unit or Vector3.xAxis, -u * 24)
	end, function()
		ball:Destroy()
	end)
end

-- Ink -------------------------------------------------------------------------

local Ink = {}
StyleKit.Ink = Ink

Ink.INK = Color3.fromRGB(16, 14, 20)
Ink.TONES = { Color3.fromRGB(30, 28, 36), Color3.fromRGB(8, 8, 12), Color3.fromRGB(82, 80, 92) }
Ink.PAPER = Color3.fromRGB(238, 228, 206)
Ink.SEAL = Color3.fromRGB(200, 36, 36) -- the hanko stamp: a flat red square, never a drop
Ink.GRADE = { Saturation = -1, Contrast = 0.35, Brightness = 0.04, TintColor = Color3.fromRGB(255, 246, 228) }

-- An ink splat flat on the ground, slapped down in three frames.
function Ink.splat(at: Vector3, size: number, life: number)
	local ground = LegendFx.groundY(at)
	local pad = part({ Name = "InkSplat", Transparency = 1, Size = Vector3.new(size * 0.5, 0.05, size * 0.5) })
	local base = CFrame.new(at.X, ground + 0.06, at.Z) * CFrame.Angles(0, math.random() * TAU, 0)
	pad.CFrame = base
	local decal = Instance.new("Decal")
	decal.Face = Enum.NormalId.Top
	decal.Texture = VfxArt.INK.splat
	decal.Color3 = Ink.INK
	decal.Parent = pad
	add(life, function(p)
		local grow = math.min(1, 0.5 + p.age / (3 * FRAME) * 0.5)
		pad.Size = Vector3.new(size * grow, 0.05, size * grow)
		pad.CFrame = base
	end, function()
		pad:Destroy()
	end)
end

-- A dry-brush stroke from `from` to `to`, drawn out in a few frames: the dry
-- tail at `from`, the wet head landing at `to` (the texture lies on its side,
-- head at the right, and a Beam runs it from Attachment0 to Attachment1).
function Ink.flick(from: Vector3, to: Vector3, width: number, life: number)
	local a0 = Instance.new("Attachment")
	a0.WorldPosition = from
	a0.Parent = Workspace.Terrain
	local a1 = Instance.new("Attachment")
	a1.WorldPosition = from
	a1.Parent = Workspace.Terrain
	Debris:AddItem(a0, LONGEST)
	Debris:AddItem(a1, LONGEST)
	local beam = Instance.new("Beam")
	beam.Attachment0 = a0
	beam.Attachment1 = a1
	beam.Texture = VfxArt.INK.stroke
	beam.TextureMode = Enum.TextureMode.Stretch
	beam.TextureLength = 1
	beam.Color = ColorSequence.new(Ink.INK)
	beam.Transparency = NumberSequence.new(0)
	beam.LightEmission = 0
	beam.LightInfluence = 0
	beam.FaceCamera = true
	beam.Segments = 1
	beam.Width0 = width * 0.45
	beam.Width1 = width
	beam.Parent = a0
	add(life, function(p)
		a1.WorldPosition = from:Lerp(to, math.min(1, p.age / (4 * FRAME)))
	end, function()
		a0:Destroy()
		a1:Destroy()
	end)
end

-- Ink blades out of the ground round `at`: up in a few frames, held, then
-- shrunk back to points.
function Ink.spikes(at: Vector3, count: number, radius: number, height: number, life: number)
	local ground = LegendFx.groundY(at)
	local list = {}
	for i = 1, count do
		local a = (i / count) * TAU + math.random() * 0.5
		local d = radius * math.sqrt(math.random())
		local root = Vector3.new(at.X + math.cos(a) * d, ground, at.Z + math.sin(a) * d)
		local tilt = CFrame.Angles(math.rad(math.random(-25, 25)), math.random() * TAU, math.rad(math.random(-25, 25)))
		local w = height * (0.16 + math.random() * 0.1)
		local h = height * (0.6 + math.random() * 0.6)
		local a1 = part({ ClassName = "WedgePart", Name = "InkSpike", Color = Ink.INK, Size = Vector3.new(w * 0.45, 0.1, w * 0.5) })
		local a2 = part({ ClassName = "WedgePart", Name = "InkSpike", Color = Ink.INK, Size = Vector3.new(w * 0.45, 0.1, w * 0.5) })
		table.insert(list, { a1 = a1, a2 = a2, base = CFrame.new(root) * tilt, w = w, h = h, delay = math.random() * 0.08 })
	end
	add(life, function(p, u)
		local parts, cframes = {}, {}
		for _, s in list do
			local t = math.max(0, p.age - s.delay)
			local up = math.min(1, t / 0.07)
			local down = math.clamp((u - 0.7) / 0.3, 0, 1)
			local h = math.max(0.1, s.h * up * (1 - down))
			s.a1.Size = Vector3.new(s.w * 0.45 * (1 - down * 0.8), h, s.w * 0.5)
			s.a2.Size = s.a1.Size
			table.insert(parts, s.a1)
			table.insert(cframes, s.base * CFrame.new(0, h / 2, -s.w * 0.25))
			table.insert(parts, s.a2)
			table.insert(cframes, s.base * CFrame.Angles(0, math.pi, 0) * CFrame.new(0, h / 2, -s.w * 0.25))
		end
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end, function()
		for _, s in list do
			s.a1:Destroy()
			s.a2:Destroy()
		end
	end)
end

function Ink.cloud(at: Vector3, size: number, life: number?)
	LegendFx.puff(at, size, Ink.TONES, life)
end

-- Neon --------------------------------------------------------------------------

local Neon = {}
StyleKit.Neon = Neon

Neon.PALETTE = {
	Color3.fromRGB(255, 64, 170), -- hot pink
	Color3.fromRGB(40, 236, 255), -- cyan
	Color3.fromRGB(176, 255, 64), -- lime
	Color3.fromRGB(255, 236, 90), -- lemon
}

local function pick(): Color3
	return Neon.PALETTE[math.random(1, #Neon.PALETTE)]
end

-- Flat triangle shards flung out of `at`, spinning, shrinking to points.
function Neon.shards(at: Vector3, count: number, size: number, speed: number, life: number)
	local list = {}
	for _ = 1, count do
		local dir = Vector3.new(math.random() - 0.5, (math.random() - 0.3) * 0.8, math.random() - 0.5)
		dir = if dir.Magnitude > 1e-3 then dir.Unit else Vector3.yAxis
		local s = size * (0.6 + math.random() * 0.8)
		local shard = part({ ClassName = "WedgePart", Name = "NeonShard", Material = Enum.Material.Neon, Color = pick(), Size = Vector3.new(0.08, s, s * 0.7) })
		table.insert(list, {
			part = shard,
			dir = dir,
			v = speed * (0.6 + math.random() * 0.8),
			s = s,
			spin = Vector3.new(math.random() * 20 - 10, math.random() * 20 - 10, math.random() * 20 - 10),
			turn = CFrame.Angles(math.random() * TAU, math.random() * TAU, 0),
		})
	end
	add(life, function(p, u)
		local parts, cframes = {}, {}
		for _, s in list do
			local k = math.max(0.05, 1 - u)
			s.part.Size = Vector3.new(0.08, s.s * k, s.s * 0.7 * k)
			local at2 = at + s.dir * s.v * p.age * (1 - 0.5 * u)
			table.insert(parts, s.part)
			table.insert(cframes, CFrame.new(at2) * s.turn * CFrame.Angles(s.spin.X * p.age, s.spin.Y * p.age, s.spin.Z * p.age))
		end
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end, function()
		for _, s in list do
			s.part:Destroy()
		end
	end)
end

-- A hexagon ring in the plane square to `normal`, widening and turning.
function Neon.hex(at: Vector3, radius: number, colour: Color3, normal: Vector3, life: number)
	local bars = {}
	for _ = 1, 6 do
		table.insert(bars, part({ Name = "NeonHex", Material = Enum.Material.Neon, Color = colour, Size = Vector3.new(0.3, 0.3, 1) }))
	end
	local frame = CFrame.lookAt(at, at + (if normal.Magnitude > 1e-3 then normal.Unit else Vector3.yAxis))
	add(life, function(p, u)
		local r = radius * (0.35 + 0.95 * math.sqrt(u))
		local side = r -- a regular hexagon's side is its radius
		local thick = 0.3 * (1 - 0.6 * u)
		local parts, cframes = {}, {}
		for i, bar in bars do
			local a = (i - 0.5) / 6 * TAU + p.age * 2.5
			local mid = Vector3.new(math.cos(a), math.sin(a), 0) * r * math.cos(math.pi / 6)
			bar.Size = Vector3.new(thick, thick, side)
			table.insert(parts, bar)
			table.insert(cframes, frame * CFrame.new(mid) * CFrame.Angles(0, 0, a) * CFrame.Angles(math.pi / 2, 0, 0))
		end
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end, function()
		for _, bar in bars do
			bar:Destroy()
		end
	end)
end

-- Long thin triangles bursting out of `at` in the plane facing the camera.
function Neon.star(at: Vector3, rays: number, length: number, life: number)
	local camera = Workspace.CurrentCamera
	local toward = if camera then (camera.CFrame.Position - at) else Vector3.zAxis
	local frame = CFrame.lookAt(at, at + (if toward.Magnitude > 1e-3 then toward.Unit else Vector3.zAxis))
	local list = {}
	for i = 1, rays do
		local a = i / rays * TAU + math.random() * 0.2
		local l = length * (0.6 + math.random() * 0.6)
		local ray = part({ ClassName = "WedgePart", Name = "NeonRay", Material = Enum.Material.Neon, Color = pick(), Size = Vector3.new(0.06, 0.1, 0.1) })
		table.insert(list, { part = ray, a = a, l = l })
	end
	add(life, function(_p, u)
		local out = math.min(1, u / 0.25)
		local gone = math.clamp((u - 0.6) / 0.4, 0, 1)
		local parts, cframes = {}, {}
		for _, r in list do
			local l = math.max(0.05, r.l * out)
			local w = math.max(0.05, r.l * 0.12 * (1 - gone))
			r.part.Size = Vector3.new(0.06, w, l)
			-- the triangle (a wedge's YZ face) square to the camera: thin X
			-- toward it, the wide back (+Z) at the centre, the point outward
			local ray = frame:VectorToWorldSpace(Vector3.new(math.cos(r.a), math.sin(r.a), 0))
			local x = frame.LookVector
			local z = -ray
			table.insert(parts, r.part)
			table.insert(cframes, CFrame.fromMatrix(at + ray * (l / 2), x, z:Cross(x), z))
		end
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end, function()
		for _, r in list do
			r.part:Destroy()
		end
	end)
end

-- Manga ---------------------------------------------------------------------------

local Manga = {}
StyleKit.Manga = Manga

Manga.BLACK = Color3.fromRGB(10, 10, 12)
Manga.WHITE = Color3.fromRGB(255, 255, 255)
Manga.RED = Color3.fromRGB(232, 30, 44) -- sparks only, never drops

local impactFrame: any = nil
do
	local controllers = script.Parent.Parent
	local feel = controllers:FindFirstChild("Feel")
	local module = feel and feel:FindFirstChild("ImpactFrame")
	if module and module:IsA("ModuleScript") then
		local ok, loaded = pcall(require, module)
		if ok then
			impactFrame = loaded
		end
	end
end

-- Feel's stark black-and-white impact frame, for the shooter and the target
-- only (Feel.ImpactFrame's own rule); rationed there.
function Manga.impact(models: { Model? })
	if impactFrame == nil or not StyleKit.involves(models) then
		return
	end
	local list = {}
	for _, model in models do
		if model then
			table.insert(list, model)
		end
	end
	impactFrame.play(list)
end

-- Speed lines along from -> to: streaks offset round the path, racing along it.
function Manga.speedLines(from: Vector3, to: Vector3, count: number, spread: number, life: number)
	if calm() then
		return
	end
	local along = to - from
	local length = along.Magnitude
	if length < 0.5 then
		return
	end
	local dir = along.Unit
	local side = dir:Cross(Vector3.yAxis)
	side = if side.Magnitude > 1e-3 then side.Unit else Vector3.xAxis
	local up = side:Cross(dir).Unit
	local list = {}
	for i = 1, count do
		local a = math.random() * TAU
		local off = (side * math.cos(a) + up * math.sin(a)) * spread * (0.3 + math.random() * 0.7)
		local l = length * (0.25 + math.random() * 0.35)
		local w = 0.06 + math.random() * 0.1
		local line = part({ Name = "SpeedLine", Material = Enum.Material.Neon, Color = if i % 3 == 0 then Manga.WHITE else Manga.BLACK, Size = Vector3.new(w, w, l) })
		table.insert(list, { part = line, off = off, l = l, start = math.random() * 0.3 })
	end
	add(life, function(_p, u)
		local parts, cframes = {}, {}
		for _, s in list do
			local t = (s.start + u * 1.3) % 1
			local centre = from + s.off + dir * (length * t)
			table.insert(parts, s.part)
			table.insert(cframes, CFrame.lookAt(centre, centre + dir))
		end
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end, function()
		for _, s in list do
			s.part:Destroy()
		end
	end)
end

-- Crackling lightning from -> to: a new zigzag every two frames.
function Manga.bolt(from: Vector3, to: Vector3, colour: Color3, width: number, life: number)
	local n = 7
	local segs = {}
	for _ = 1, n do
		table.insert(segs, part({ Name = "Bolt", Material = Enum.Material.Neon, Color = colour, Size = Vector3.new(width, width, 1) }))
	end
	local dir = to - from
	local side = dir:Cross(Vector3.yAxis)
	side = if side.Magnitude > 1e-3 then side.Unit else Vector3.xAxis
	local up = if dir.Magnitude > 1e-3 then side:Cross(dir.Unit).Unit else Vector3.yAxis
	local jag = math.max(0.4, dir.Magnitude * 0.12)
	local nextAt = -1
	add(life, function(p)
		if p.age < nextAt then
			return
		end
		nextAt = p.age + 2 * FRAME
		local points = { from }
		for k = 1, n - 1 do
			local a = math.random() * TAU
			table.insert(points, from + dir * (k / n) + (side * math.cos(a) + up * math.sin(a)) * jag * math.random())
		end
		table.insert(points, to)
		local parts, cframes = {}, {}
		for k, seg in segs do
			local a, b = points[k], points[k + 1]
			local l = math.max(0.05, (b - a).Magnitude)
			seg.Size = Vector3.new(width, width, l)
			table.insert(parts, seg)
			table.insert(cframes, CFrame.lookAt((a + b) / 2, b))
		end
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end, function()
		for _, seg in segs do
			seg:Destroy()
		end
	end)
end

-- Short straight sparks flung out of `at`.
function Manga.sparks(at: Vector3, count: number, colour: Color3, life: number)
	local list = {}
	for _ = 1, count do
		local dir = Vector3.new(math.random() - 0.5, math.random() - 0.3, math.random() - 0.5)
		dir = if dir.Magnitude > 1e-3 then dir.Unit else Vector3.yAxis
		local spark = part({ Name = "Spark", Material = Enum.Material.Neon, Color = colour, Size = Vector3.new(0.08, 0.08, 0.9 + math.random()) })
		table.insert(list, { part = spark, dir = dir, v = 25 + math.random() * 25 })
	end
	add(life, function(p)
		local parts, cframes = {}, {}
		for _, s in list do
			local centre = at + s.dir * s.v * p.age
			table.insert(parts, s.part)
			table.insert(cframes, CFrame.lookAt(centre, centre + s.dir))
		end
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end, function()
		for _, s in list do
			s.part:Destroy()
		end
	end)
end

return StyleKit
