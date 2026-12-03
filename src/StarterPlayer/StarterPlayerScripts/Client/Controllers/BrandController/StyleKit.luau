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

	The ranged Wild West set (2026-12-02) adds four:
	Omen     the Western omen in flat black cut-outs and bone-white light:
	         bird (a buzzard to place each frame), shadow, feathers, talons
	         (three bone-white rakes)
	Forge    white-hot iron cooling in hard steps to char: heat(u), GLYPH
	         (the Rocking M ranch brand), brand (burned in the ground), iron
	         (the giant branding iron), cracks, embers
	Boomtown an oil strike: glossy black crude with a rainbow sheen, then
	         flat anime fire: splat, gob (a thrown gob, or lit a fireball),
	         pool (the slick), fire (triangle tongues re-cut every other frame)
	Morse    the frontier telegraph: pole, wire (lay, flare, snap), pulse (a
	         dot or dash of cyan light running it), ticker (the code and its
	         letters printed over it)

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

-- An ink splat flat on the ground, slapped down in three frames (`colour`
-- for something other than ink: Boomtown's crude).
function Ink.splat(at: Vector3, size: number, life: number, colour: Color3?)
	local ground = LegendFx.groundY(at)
	local pad = part({ Name = "InkSplat", Transparency = 1, Size = Vector3.new(size * 0.5, 0.05, size * 0.5) })
	local base = CFrame.new(at.X, ground + 0.06, at.Z) * CFrame.Angles(0, math.random() * TAU, 0)
	pad.CFrame = base
	local decal = Instance.new("Decal")
	decal.Face = Enum.NormalId.Top
	decal.Texture = VfxArt.INK.splat
	decal.Color3 = colour or Ink.INK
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

-- Omen ----------------------------------------------------------------------------
-- The Western omen (buzzards wheeling over a doomed man), in flat black
-- cut-outs and bone-white light: Buzzard Circle.

local Omen = {}
StyleKit.Omen = Omen

Omen.BLACK = Color3.fromRGB(14, 12, 16)
Omen.BONE = Color3.fromRGB(242, 234, 216)
Omen.HEAD = Color3.fromRGB(150, 74, 66) -- the small bald head, a turkey vulture's dull red (pale read as a bald eagle in Studio)
Omen.SHADOW = Color3.fromRGB(20, 18, 22)
Omen.DUST = { Color3.fromRGB(200, 188, 164), Color3.fromRGB(136, 124, 106), Color3.fromRGB(236, 228, 208) }
Omen.GRADE = { Saturation = -0.75, Contrast = 0.35, Brightness = -0.05, TintColor = Color3.fromRGB(228, 232, 216) }

-- A buzzard cut out of flat black, `span` studs wingtip to wingtip: wings held
-- in the soaring V with fingered tips, a pale bald head. bird.place(cframe,
-- flap, tuck) each frame (-Z ahead): flap -1..1 beats the wings, tuck 0..1
-- folds them back for a dive.
function Omen.bird(span: number)
	local S = span
	local parts: { BasePart } = {}
	local function new(props: { [string]: any }): BasePart
		props.Color = props.Color or Omen.BLACK
		local p = part(props)
		table.insert(parts, p)
		return p
	end
	local body = new({ Name = "Buzzard", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.34 * S, 0.12 * S, 0.12 * S) })
	local ruff = new({ Name = "Buzzard", Shape = Enum.PartType.Ball, Size = Vector3.one * 0.14 * S })
	local head = new({ Name = "Buzzard", Shape = Enum.PartType.Ball, Color = Omen.HEAD, Size = Vector3.one * 0.075 * S })
	local beak = new({ Name = "Buzzard", ClassName = "WedgePart", Color = Omen.BONE, Size = Vector3.new(0.03 * S, 0.04 * S, 0.06 * S) })
	local tail = new({ Name = "Buzzard", ClassName = "WedgePart", Size = Vector3.new(0.14 * S, 0.02 * S, 0.12 * S) })
	local wings = {}
	for _, side in { 1, -1 } do
		local fingers = {}
		for k = 1, 4 do
			fingers[k] = new({ Name = "Buzzard", Size = Vector3.new(0.12 * S, 0.015 * S, 0.028 * S) })
		end
		table.insert(wings, {
			side = side,
			inner = new({ Name = "Buzzard", Size = Vector3.new(0.24 * S, 0.025 * S, 0.17 * S) }),
			outer = new({ Name = "Buzzard", Size = Vector3.new(0.24 * S, 0.02 * S, 0.14 * S) }),
			fingers = fingers,
		})
	end
	local bird = {}
	function bird.place(cf: CFrame, flap: number, tuck: number)
		local list, cframes = {}, {}
		local function put(p: BasePart, c: CFrame)
			table.insert(list, p)
			table.insert(cframes, c)
		end
		put(body, cf * CFrame.Angles(0, math.pi / 2, 0))
		put(ruff, cf * CFrame.new(0, 0.015 * S, -0.15 * S))
		put(head, cf * CFrame.new(0, 0.035 * S, -0.23 * S))
		put(beak, cf * CFrame.new(0, 0.02 * S, -0.28 * S))
		put(tail, cf * CFrame.new(0, 0, 0.22 * S) * CFrame.Angles(0, math.pi, 0))
		local lift = math.rad(12 + 28 * flap) * (1 - tuck) -- the soaring V, and the beat
		local back = math.rad(70) * tuck
		local bend = math.rad(-6 + 14 * flap) * (1 - tuck)
		for _, w in wings do
			local s = w.side
			local shoulder = cf * CFrame.new(s * 0.04 * S, 0.02 * S, -0.04 * S) * CFrame.Angles(0, -s * back, 0) * CFrame.Angles(0, 0, s * lift)
			put(w.inner, shoulder * CFrame.new(s * 0.12 * S, 0, 0))
			local elbow = shoulder * CFrame.new(s * 0.24 * S, 0, 0) * CFrame.Angles(0, -s * back * 0.9, 0) * CFrame.Angles(0, 0, s * bend)
			put(w.outer, elbow * CFrame.new(s * 0.12 * S, 0, 0.01 * S))
			for k, finger in w.fingers do
				local spread = (k - 2.5) * 0.22 * (1 - tuck)
				put(finger, elbow * CFrame.new(s * 0.24 * S, 0, (k - 2.5) * 0.03 * S) * CFrame.Angles(0, -s * spread, 0) * CFrame.new(s * 0.05 * S, 0, 0))
			end
		end
		Workspace:BulkMoveTo(list, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end
	function bird.destroy()
		for _, p in parts do
			p:Destroy()
		end
	end
	return bird
end

-- A bird's shadow flat on the ground: shadow.place(at, yaw, tuck).
function Omen.shadow(span: number)
	local wing = part({ Name = "BuzzardShadow", Color = Omen.SHADOW, Transparency = 0.25, Size = Vector3.new(span * 0.95, 0.05, span * 0.14) })
	local body = part({ Name = "BuzzardShadow", Color = Omen.SHADOW, Transparency = 0.25, Size = Vector3.new(span * 0.11, 0.06, span * 0.42) })
	return {
		place = function(at: Vector3, yaw: number, tuck: number)
			wing.Size = Vector3.new(span * 0.95 * (1 - 0.6 * tuck), 0.05, span * 0.14)
			local c = CFrame.new(at) * CFrame.Angles(0, yaw, 0)
			Workspace:BulkMoveTo({ wing, body }, { c * CFrame.new(0, 0, -0.04 * span), c }, Enum.BulkMoveMode.FireCFrameChanged)
		end,
		destroy = function()
			wing:Destroy()
			body:Destroy()
		end,
	}
end

-- Black feathers knocked loose: flung out for a beat, then see-sawing down.
function Omen.feathers(at: Vector3, count: number, life: number)
	if calm() then
		count = math.ceil(count / 2)
	end
	local list = {}
	for _ = 1, count do
		local dir = Vector3.new(math.random() - 0.5, math.random() * 0.8, math.random() - 0.5)
		dir = if dir.Magnitude > 1e-3 then dir.Unit else Vector3.yAxis
		local colour = if math.random() < 0.2 then Omen.BONE else Omen.BLACK
		local feather = part({ ClassName = "WedgePart", Name = "Feather", Color = colour, Size = Vector3.new(0.05, 0.22, 0.9 + math.random() * 0.5) })
		table.insert(list, { part = feather, dir = dir, v = 14 + math.random() * 14, phase = math.random() * TAU, yaw = math.random() * TAU })
	end
	add(life, function(p)
		local t = p.age
		local parts, cframes = {}, {}
		for _, f in list do
			local sway = math.sin(t * 5 + f.phase)
			local pos = at + f.dir * f.v * math.min(t, 0.15) + Vector3.new(sway * 0.8, -3.5 * math.max(0, t - 0.15), 0)
			table.insert(parts, f.part)
			table.insert(cframes, CFrame.new(pos) * CFrame.Angles(0, f.yaw + t * 2, sway * 0.7))
		end
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end, function()
		for _, f in list do
			f.part:Destroy()
		end
	end)
end

-- Three bone-white talon rakes across `at`, square to the camera: slashed in
-- over two frames (thick at the end the claw finishes), held, cut.
function Omen.talons(at: Vector3, size: number, life: number)
	local camera = Workspace.CurrentCamera
	local toward = if camera then camera.CFrame.Position - at else Vector3.zAxis
	local frame = CFrame.lookAt(at, at + (if toward.Magnitude > 1e-3 then toward.Unit else Vector3.zAxis))
	local tilt = math.rad(math.random(30, 60)) * (if math.random() < 0.5 then 1 else -1)
	local dir = frame:VectorToWorldSpace(Vector3.new(math.cos(tilt), math.sin(tilt), 0))
	local across = frame:VectorToWorldSpace(Vector3.new(-math.sin(tilt), math.cos(tilt), 0))
	local rakes = {}
	for k = -1, 1 do
		local rake = part({ ClassName = "WedgePart", Name = "Talon", Material = Enum.Material.Neon, Color = Omen.BONE, Size = Vector3.new(0.06, 0.1, 0.1) })
		table.insert(rakes, { part = rake, off = k * size * 0.22, l = size * (0.85 + 0.15 * (1 - math.abs(k))) })
	end
	add(life, function(p)
		local grow = math.min(1, (p.age + FRAME) / (2 * FRAME))
		local parts, cframes = {}, {}
		local x = frame.LookVector
		for _, r in rakes do
			local l = math.max(0.1, r.l * grow)
			r.part.Size = Vector3.new(0.06, r.l * 0.09, l)
			local start = at + across * r.off - dir * (r.l / 2)
			local centre = start + dir * (l / 2)
			table.insert(parts, r.part)
			table.insert(cframes, CFrame.fromMatrix(centre, x, dir:Cross(x), dir))
		end
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end, function()
		for _, r in rakes do
			r.part:Destroy()
		end
	end)
end

-- Forge ---------------------------------------------------------------------------
-- The smithy: iron at white heat cooling in hard steps to char, steam boiling
-- off it: Hot Iron.

local Forge = {}
StyleKit.Forge = Forge

Forge.HEAT = {
	Color3.fromRGB(255, 252, 236), -- white-hot
	Color3.fromRGB(255, 226, 96), -- yellow
	Color3.fromRGB(255, 140, 34), -- orange
	Color3.fromRGB(214, 52, 24), -- cherry
	Color3.fromRGB(110, 34, 22), -- the last dull glow
}
Forge.CHAR = Color3.fromRGB(30, 24, 22)
Forge.IRON = Color3.fromRGB(52, 48, 50)
Forge.WOOD = Color3.fromRGB(116, 74, 42)
Forge.STEAM = { Color3.fromRGB(236, 234, 230), Color3.fromRGB(184, 182, 180), Color3.fromRGB(255, 255, 255) }
Forge.SOOT = { Color3.fromRGB(72, 62, 58), Color3.fromRGB(38, 32, 30), Color3.fromRGB(122, 110, 102) }
Forge.DUST = { Color3.fromRGB(222, 190, 136), Color3.fromRGB(156, 116, 72), Color3.fromRGB(250, 232, 190) }
Forge.GRADE = { TintColor = Color3.fromRGB(255, 228, 200), Contrast = 0.3, Saturation = 0.15, Brightness = -0.02 }

-- The colour a cooling iron shows `u` of the way from white-hot (0) to cold
-- (1), in hard steps (cel colour, never a smooth blend), and whether it
-- still glows.
function Forge.heat(u: number): (Color3, boolean)
	local i = math.floor(math.clamp(u, 0, 1) * (#Forge.HEAT + 1)) + 1
	if i > #Forge.HEAT then
		return Forge.CHAR, false
	end
	return Forge.HEAT[i], true
end

-- The ranch brand, a Rocking M (an M riding a rocker), as bars from a to b in
-- the brand's own plane: x across, y away from whoever reads it; about 5
-- studs from its middle to its corners at size 1.
Forge.GLYPH = (function()
	local bars = {
		{ Vector2.new(-2.6, 0.4), Vector2.new(-2.6, 4.6) },
		{ Vector2.new(-2.6, 4.6), Vector2.new(0, 1.8) },
		{ Vector2.new(0, 1.8), Vector2.new(2.6, 4.6) },
		{ Vector2.new(2.6, 4.6), Vector2.new(2.6, 0.4) },
	}
	local previous: Vector2? = nil
	for k = 0, 6 do
		local a = -0.7 + 1.4 * k / 6
		local point = Vector2.new(math.sin(a) * 6, 4.4 - math.cos(a) * 6)
		if previous then
			table.insert(bars, { previous, point })
		end
		previous = point
	end
	local middle = Vector2.new(0, 1.5)
	for _, bar in bars do
		bar[1] -= middle
		bar[2] -= middle
	end
	return bars
end)()

-- One glyph bar's two ends in `frame`'s space (y up), `size` times over.
local function glyphEnds(bar: { Vector2 }, size: number, y: number): (Vector3, Vector3)
	return Vector3.new(bar[1].X * size, y, -bar[1].Y * size), Vector3.new(bar[2].X * size, y, -bar[2].Y * size)
end

-- The brand burned into the ground at `frame` (its -Z away from the reader):
-- brand.heat(colour, glow) recolours it.
function Forge.brand(frame: CFrame, size: number)
	local w = 0.7 * size
	local bars: { BasePart } = {}
	for _, bar in Forge.GLYPH do
		local a, b = glyphEnds(bar, size, 0.07)
		local wa, wb = frame:PointToWorldSpace(a), frame:PointToWorldSpace(b)
		local p = part({ Name = "Brand", Material = Enum.Material.Neon, Color = Forge.HEAT[1], Size = Vector3.new(w, 0.14, (b - a).Magnitude + w) })
		p.CFrame = CFrame.lookAt((wa + wb) / 2, wb, frame.UpVector)
		table.insert(bars, p)
	end
	return {
		heat = function(colour: Color3, glow: boolean)
			for _, p in bars do
				p.Color = colour
				p.Material = if glow then Enum.Material.Neon else Enum.Material.SmoothPlastic
			end
		end,
		-- a point on one of the bars, for steam and embers
		somewhere = function(): Vector3
			return bars[math.random(1, #bars)].Position
		end,
		destroy = function()
			for _, p in bars do
				p:Destroy()
			end
		end,
	}
end

-- The giant branding iron: the brand in thick bars at the foot of a long
-- shaft, braced across the back, a wooden grip and a knob on top.
-- iron.place(frame) puts the middle of the brand's face at `frame` (-Z away
-- from the reader, the shaft up +Y); iron.heat(colour) colours the bars.
function Forge.iron(size: number, shaft: number)
	local w, h = 0.7 * size, 1.1 * size
	local pieces = {}
	local bars: { BasePart } = {}
	for _, bar in Forge.GLYPH do
		local a, b = glyphEnds(bar, size, h / 2)
		-- cherry: Neon blooms a colour lighter, so orange read yellow in Studio
		local p = part({ Name = "HotIron", Material = Enum.Material.Neon, Color = Forge.HEAT[4], Size = Vector3.new(w, h, (b - a).Magnitude + w) })
		table.insert(bars, p)
		table.insert(pieces, { part = p, offset = CFrame.lookAt((a + b) / 2, b) })
	end
	local brace = h + 0.25 * size
	local function strut(name: string, a: Vector3, b: Vector3, thick: number, colour: Color3)
		local p = part({ Name = name, Color = colour, Size = Vector3.new(thick, thick, (b - a).Magnitude + thick) })
		table.insert(pieces, { part = p, offset = CFrame.lookAt((a + b) / 2, b) })
	end
	strut("HotIron", Vector3.new(-2.6 * size, brace, -0.8 * size), Vector3.new(2.6 * size, brace, -0.8 * size), 0.6 * size, Forge.IRON)
	strut("HotIron", Vector3.new(0, brace, -0.8 * size), Vector3.new(0, brace, 3.1 * size), 0.6 * size, Forge.IRON)
	local foot = Vector3.new(0, brace, 0)
	local top = foot + Vector3.new(0, shaft, 0)
	local grip = top - Vector3.new(0, shaft * 0.22, 0)
	local stem = part({ Name = "HotIron", Shape = Enum.PartType.Cylinder, Color = Forge.IRON, Size = Vector3.new(shaft, 0.7 * size, 0.7 * size) })
	table.insert(pieces, { part = stem, offset = CFrame.new((foot + top) / 2) * CFrame.Angles(0, 0, math.pi / 2) })
	local handle = part({ Name = "HotIron", Shape = Enum.PartType.Cylinder, Color = Forge.WOOD, Size = Vector3.new(shaft * 0.22, 1.1 * size, 1.1 * size) })
	table.insert(pieces, { part = handle, offset = CFrame.new((grip + top) / 2) * CFrame.Angles(0, 0, math.pi / 2) })
	local knob = part({ Name = "HotIron", Shape = Enum.PartType.Ball, Color = Forge.IRON, Size = Vector3.one * 1.4 * size })
	table.insert(pieces, { part = knob, offset = CFrame.new(top) })
	return {
		place = function(frame: CFrame)
			local list, cframes = {}, {}
			for _, piece in pieces do
				table.insert(list, piece.part)
				table.insert(cframes, frame * piece.offset)
			end
			Workspace:BulkMoveTo(list, cframes, Enum.BulkMoveMode.FireCFrameChanged)
		end,
		heat = function(colour: Color3)
			for _, p in bars do
				p.Color = colour
			end
		end,
		destroy = function()
			for _, piece in pieces do
				piece.part:Destroy()
			end
		end,
	}
end

-- Cracks out of the ground round `at`, each kinked once. Gone on :destroy().
function Forge.cracks(at: Vector3, radius: number)
	local list: { BasePart } = {}
	local n = 9
	for i = 1, n do
		local a = i / n * TAU + math.random() * 0.4
		local l = radius * (0.6 + math.random() * 0.6)
		local kink = a + (math.random() - 0.5) * 0.7
		local p0 = at + Vector3.new(math.cos(a), 0, math.sin(a)) * radius * 0.25
		local p1 = p0 + Vector3.new(math.cos(a), 0, math.sin(a)) * l * 0.5
		local p2 = p1 + Vector3.new(math.cos(kink), 0, math.sin(kink)) * l * 0.5
		for _, seg in { { p0, p1, 0.5 }, { p1, p2, 0.3 } } do
			local s, e = seg[1] + Vector3.new(0, 0.05, 0), seg[2] + Vector3.new(0, 0.05, 0)
			local crack = part({ Name = "Crack", Color = Forge.CHAR, Size = Vector3.new(seg[3], 0.1, (e - s).Magnitude) })
			crack.CFrame = CFrame.lookAt((s + e) / 2, e)
			table.insert(list, crack)
		end
	end
	return {
		destroy = function()
			for _, p in list do
				p:Destroy()
			end
		end,
	}
end

-- Embers spat up out of `at`, flickering yellow and orange as they climb and
-- drop.
function Forge.embers(at: Vector3, count: number, life: number)
	if calm() then
		count = math.ceil(count / 2)
	end
	local list = {}
	for _ = 1, count do
		local ember = part({ Name = "Ember", Material = Enum.Material.Neon, Color = Forge.HEAT[2], Size = Vector3.one * (0.18 + math.random() * 0.15) })
		table.insert(list, { part = ember, v = Vector3.new((math.random() - 0.5) * 9, 10 + math.random() * 12, (math.random() - 0.5) * 9), phase = math.random() * TAU })
	end
	add(life, function(p)
		local t = p.age
		local flick = math.floor(t / (3 * FRAME)) % 2 == 0
		local parts, cframes = {}, {}
		for _, e in list do
			local pos = at + e.v * t + Vector3.new(math.sin(t * 7 + e.phase) * 0.6, -9 * t * t, 0)
			e.part.Color = if flick then Forge.HEAT[2] else Forge.HEAT[3]
			table.insert(parts, e.part)
			table.insert(cframes, CFrame.new(pos))
		end
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end, function()
		for _, e in list do
			e.part:Destroy()
		end
	end)
end

-- Boomtown --------------------------------------------------------------------------
-- An oil strike: glossy black crude with a rainbow sheen, then flat anime
-- fire: Black Gold.

local Boomtown = {}
StyleKit.Boomtown = Boomtown

Boomtown.OIL = Color3.fromRGB(16, 14, 20)
Boomtown.GLOSS = Color3.fromRGB(236, 236, 255) -- the white catch-light
Boomtown.SHEEN = { Color3.fromRGB(150, 90, 220), Color3.fromRGB(60, 200, 210), Color3.fromRGB(240, 210, 90) }
Boomtown.FIRE = {
	Color3.fromRGB(255, 248, 208), -- core
	Color3.fromRGB(255, 196, 46), -- body
	Color3.fromRGB(246, 104, 26), -- rim
	Color3.fromRGB(168, 36, 22), -- tips
}
Boomtown.SCORCH = Color3.fromRGB(44, 34, 30)
Boomtown.SMOKE = { Color3.fromRGB(46, 42, 46), Color3.fromRGB(22, 20, 24), Color3.fromRGB(92, 86, 90) }
Boomtown.GRADE = { Contrast = 0.3, Saturation = -0.15, Brightness = -0.04, TintColor = Color3.fromRGB(232, 228, 222) }
Boomtown.BLAZE = { Contrast = 0.35, Saturation = 0.2, Brightness = 0.06, TintColor = Color3.fromRGB(255, 214, 170) }

-- An oil splat on the ground (Ink's splat in crude).
function Boomtown.splat(at: Vector3, size: number, life: number)
	Ink.splat(at, size, life, Boomtown.OIL)
end

-- A glossy gob of crude (or, lit, a fireball with a flame tail) thrown from
-- `from` at `velocity`, falling until it reaches height `floor`; then
-- onLand(where).
function Boomtown.gob(from: Vector3, velocity: Vector3, size: number, floor: number, lit: boolean, onLand: ((Vector3) -> ())?)
	local body = part({
		Name = "Gob",
		Shape = Enum.PartType.Ball,
		Material = if lit then Enum.Material.Neon else Enum.Material.SmoothPlastic,
		Color = if lit then Boomtown.FIRE[2] else Boomtown.OIL,
		Reflectance = if lit then 0 else 0.3,
		Size = Vector3.one * size,
	})
	local shine = part({ Name = "Gob", Shape = Enum.PartType.Ball, Material = Enum.Material.Neon, Color = if lit then Boomtown.FIRE[1] else Boomtown.GLOSS, Size = Vector3.one * size * 0.3 })
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, size * 0.4, 0)
	a0.Parent = body
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -size * 0.4, 0)
	a1.Parent = body
	local tail = Instance.new("Trail")
	tail.Attachment0 = a0
	tail.Attachment1 = a1
	tail.Lifetime = if lit then 0.16 else 0.08
	tail.Color = if lit then ColorSequence.new(Boomtown.FIRE[3], Boomtown.FIRE[4]) else ColorSequence.new(Boomtown.OIL)
	tail.Transparency = NumberSequence.new(0)
	tail.WidthScale = NumberSequence.new(1, 0)
	tail.LightEmission = if lit then 0.4 else 0
	tail.LightInfluence = if lit then 0 else 1
	tail.FaceCamera = true
	tail.Parent = body
	local gravity = 70
	add(4, function(p)
		local t = p.age
		local pos = from + velocity * t - Vector3.new(0, 0.5 * gravity * t * t, 0)
		if pos.Y <= floor and velocity.Y - gravity * t < 0 then
			p.age = p.life -- ends it on the next step
			if onLand then
				onLand(Vector3.new(pos.X, floor, pos.Z))
			end
			return
		end
		local camera = Workspace.CurrentCamera
		local toward = if camera then camera.CFrame.Position - pos else Vector3.zAxis
		toward = if toward.Magnitude > 1e-3 then toward.Unit else Vector3.zAxis
		local light = (toward + Vector3.new(0, 0.7, 0)).Unit -- the catch-light up and toward the eye
		Workspace:BulkMoveTo({ body, shine }, { CFrame.new(pos), CFrame.new(pos + light * size * 0.32) }, Enum.BulkMoveMode.FireCFrameChanged)
	end, function()
		body:Destroy()
		shine:Destroy()
	end)
end

-- The slick round `centre`: a glossy black disc, three rainbow sheen streaks
-- drifting round on it. pool.grow(radius); pool.scorch() burns it dull and
-- takes the sheen; pool.destroy().
function Boomtown.pool(centre: Vector3)
	local disc = part({ Name = "Slick", Shape = Enum.PartType.Cylinder, Color = Boomtown.OIL, Reflectance = 0.3, Size = Vector3.new(0.1, 1, 1) })
	local bands = {}
	for i, colour in Boomtown.SHEEN do
		table.insert(bands, { part = part({ Name = "Sheen", Material = Enum.Material.Neon, Color = colour, Size = Vector3.new(0.22, 0.03, 1) }), a = i * 2.1, r = 0.2 + 0.22 * i })
	end
	local radius = 0.5
	local burnt = false
	local piece = add(LONGEST, function(p)
		disc.Size = Vector3.new(0.1, radius * 2, radius * 2)
		local parts, cframes = { disc }, { CFrame.new(centre + Vector3.new(0, 0.06, 0)) * CFrame.Angles(0, 0, math.pi / 2) }
		if not burnt then
			for _, band in bands do
				local a = band.a + p.age * 0.6
				local r = band.r * radius
				local at = centre + Vector3.new(math.cos(a) * r, 0.13, math.sin(a) * r)
				band.part.Size = Vector3.new(0.22, 0.03, math.max(0.2, r * 0.9))
				table.insert(parts, band.part)
				table.insert(cframes, CFrame.lookAt(at, at + Vector3.new(-math.sin(a), 0, math.cos(a))))
			end
		end
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end, function()
		disc:Destroy()
		for _, band in bands do
			band.part:Destroy()
		end
	end)
	return {
		grow = function(r: number)
			radius = math.max(0.5, r)
		end,
		scorch = function()
			burnt = true
			disc.Color = Boomtown.SCORCH
			disc.Reflectance = 0
			for _, band in bands do
				band.part:Destroy()
			end
		end,
		destroy = function()
			piece.age = piece.life
		end,
	}
end

-- Flat anime fire: `count` tongues, each three flat triangles (rim, body,
-- core) turned to the camera, all re-cut to a new shape every other frame
-- (a flash, never a smooth bounce). fire.set(centre, radius, height) any
-- frame; fire.stop() cuts it out.
function Boomtown.fire(count: number)
	if calm() then
		count = math.ceil(count * 0.6)
	end
	local tongues = {}
	for _ = 1, count do
		local layers = {}
		for k = 1, 3 do
			local colour = Boomtown.FIRE[4 - k] -- rim, body, core
			local function wedge()
				return part({ ClassName = "WedgePart", Name = "Fire", Material = Enum.Material.Neon, Color = colour, Size = Vector3.new(0.05, 1, 1) })
			end
			layers[k] = { wedge(), wedge() }
		end
		table.insert(tongues, { layers = layers, off = Vector2.zero, h = 1, w = 0.3 })
	end
	local centre, radius, height = Vector3.zero, 1, 1
	local nextCut = -1
	local scale = { 1, 0.72, 0.42 }
	local piece = add(LONGEST, function(p)
		if p.age >= nextCut then
			nextCut = p.age + 2 * FRAME
			for _, t in tongues do
				local a = math.random() * TAU
				t.off = Vector2.new(math.cos(a), math.sin(a)) * math.sqrt(math.random())
				t.h = 0.5 + math.random() * 0.7
				t.w = 0.22 + math.random() * 0.2
			end
		end
		local camera = Workspace.CurrentCamera
		local eye = if camera then camera.CFrame.Position else centre + Vector3.zAxis * 10
		local parts, cframes = {}, {}
		for _, t in tongues do
			local base = centre + Vector3.new(t.off.X * radius, 0, t.off.Y * radius)
			local x = Vector3.new(eye.X - base.X, 0, eye.Z - base.Z)
			x = if x.Magnitude > 1e-3 then x.Unit else Vector3.xAxis
			local tall = height * t.h * (1 - 0.55 * t.off.Magnitude)
			for k, pair in t.layers do
				local h = math.max(0.2, tall * scale[k])
				local d = math.max(0.1, tall * t.w * scale[k])
				local frame = CFrame.fromMatrix(base + x * (0.08 * k) + Vector3.new(0, h / 2, 0), x, Vector3.yAxis)
				pair[1].Size = Vector3.new(0.05, h, d)
				pair[2].Size = pair[1].Size
				table.insert(parts, pair[1])
				table.insert(cframes, frame * CFrame.new(0, 0, -d / 2))
				table.insert(parts, pair[2])
				table.insert(cframes, frame * CFrame.new(0, 0, d / 2) * CFrame.Angles(0, math.pi, 0))
			end
		end
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end, function()
		for _, t in tongues do
			for _, pair in t.layers do
				pair[1]:Destroy()
				pair[2]:Destroy()
			end
		end
	end)
	return {
		set = function(c: Vector3, r: number, h: number)
			centre, radius, height = c, r, h
		end,
		stop = function()
			piece.age = piece.life
		end,
	}
end

-- Morse -------------------------------------------------------------------------------
-- The frontier telegraph: cyan electric dots and dashes running a wire
-- between wooden poles: Telegraph Line.

local Morse = {}
StyleKit.Morse = Morse

Morse.CYAN = Color3.fromRGB(64, 232, 255)
Morse.WHITE = Color3.fromRGB(232, 254, 255)
Morse.DEEP = Color3.fromRGB(16, 64, 120)
Morse.WOOD = Color3.fromRGB(110, 76, 48)
Morse.WOOD_DARK = Color3.fromRGB(72, 48, 32)
Morse.GLASS = Color3.fromRGB(110, 210, 190)
Morse.WIRE = Color3.fromRGB(26, 26, 30)
Morse.DUST = { Color3.fromRGB(222, 190, 136), Color3.fromRGB(156, 116, 72), Color3.fromRGB(250, 232, 190) }
Morse.GRADE = { TintColor = Color3.fromRGB(214, 236, 255), Contrast = 0.3, Saturation = -0.35, Brightness = -0.04 }

-- A telegraph pole `height` tall: a post, a crossarm across the line with a
-- glass insulator at each end and one on top where the wire hangs.
-- pole.place(base, along, rise) stands it at `base` (rise 0..1 up out of the
-- ground); pole.top(base, along) is where the wire hangs from;
-- pole.glow(on) lights the glass.
function Morse.pole(height: number)
	local post = part({ Name = "Pole", Shape = Enum.PartType.Cylinder, Color = Morse.WOOD, Size = Vector3.new(height, 0.9, 0.9) })
	local arm = part({ Name = "Pole", Color = Morse.WOOD_DARK, Size = Vector3.new(4.4, 0.45, 0.5) })
	local glass = {}
	for _, x in { -1.8, 0, 1.8 } do
		table.insert(glass, { part = part({ Name = "Insulator", Shape = Enum.PartType.Ball, Color = Morse.GLASS, Size = Vector3.one * 0.6 }), x = x })
	end
	local pole = {}
	function pole.top(base: Vector3, _along: Vector3): Vector3
		return base + Vector3.new(0, height + 0.3, 0)
	end
	function pole.place(base: Vector3, along: Vector3, rise: number)
		local flat = Vector3.new(along.X, 0, along.Z)
		flat = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.zAxis
		local sunk = (1 - rise) * (height + 1)
		local frame = CFrame.lookAt(base, base + flat) - Vector3.new(0, sunk, 0)
		local list = { post, arm }
		local cframes = {
			frame * CFrame.new(0, height / 2, 0) * CFrame.Angles(0, 0, math.pi / 2),
			frame * CFrame.new(0, height - 1.2, 0), -- the arm runs across the line (frame X)
		}
		for _, g in glass do
			table.insert(list, g.part)
			table.insert(cframes, if g.x == 0 then frame * CFrame.new(0, height + 0.3, 0) else frame * CFrame.new(g.x, height - 0.75, 0))
		end
		Workspace:BulkMoveTo(list, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end
	function pole.glow(on: boolean)
		for _, g in glass do
			g.part.Material = if on then Enum.Material.Neon else Enum.Material.SmoothPlastic
			g.part.Color = if on then Morse.CYAN else Morse.GLASS
		end
	end
	function pole.destroy()
		post:Destroy()
		arm:Destroy()
		for _, g in glass do
			g.part:Destroy()
		end
	end
	return pole
end

-- The wire from `a` to `b`. wire.lay(sag) hangs it sagging that far at the
-- middle; wire.point(t) is on it (0 at a, 1 at b); wire.flare(on) lights
-- it white; wire.snap(life) breaks it in the middle and whips both halves
-- down from their poles (it is gone after `life`).
function Morse.wire(a: Vector3, b: Vector3)
	local n = 14
	local segs: { BasePart } = {}
	for i = 1, n do
		segs[i] = part({ Name = "Wire", Color = Morse.WIRE, Size = Vector3.new(0.14, 0.14, 1) })
	end
	local sag = 1.2
	local snapped = false
	local wire = {}
	function wire.point(t: number): Vector3
		return a:Lerp(b, t) - Vector3.new(0, 4 * sag * t * (1 - t), 0)
	end
	local function layPoints(points: { Vector3 })
		local cframes = {}
		for i, seg in segs do
			local s, e = points[i], points[i + 1]
			seg.Size = Vector3.new(0.14, 0.14, math.max(0.05, (e - s).Magnitude + 0.05))
			cframes[i] = CFrame.lookAt((s + e) / 2, e)
		end
		Workspace:BulkMoveTo(segs, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end
	function wire.lay(newSag: number)
		if snapped then
			return
		end
		sag = newSag
		local points = {}
		for i = 0, n do
			points[i + 1] = wire.point(i / n)
		end
		layPoints(points)
	end
	function wire.flare(on: boolean)
		for _, seg in segs do
			seg.Material = if on then Enum.Material.Neon else Enum.Material.SmoothPlastic
			seg.Color = if on then Morse.WHITE else Morse.WIRE
		end
	end
	function wire.snap(life: number)
		snapped = true
		local along = Vector3.new(b.X - a.X, 0, b.Z - a.Z)
		along = if along.Magnitude > 1e-3 then along.Unit else Vector3.xAxis
		local axis = Vector3.yAxis:Cross(along) -- turns `along` down toward -Y
		local rest = {}
		for i = 0, n do
			rest[i + 1] = wire.point(i / n)
		end
		local half = n / 2
		segs[half + 1].Transparency = 1 -- the break: the segment across the middle is gone
		add(life, function(p)
			-- the halves fall like pendulums, overshoot and swing back once
			local u = math.min(1, p.age / 0.35)
			local angle = math.rad(82) * u * u + math.sin(math.max(0, p.age - 0.35) * 14) * math.rad(10) * math.max(0, 1 - (p.age - 0.35) * 2)
			local left = CFrame.fromAxisAngle(axis, angle)
			local right = CFrame.fromAxisAngle(-axis, angle)
			local points = {}
			for i = 0, n do
				local point = rest[i + 1]
				if i <= half then
					points[i + 1] = a + left:VectorToWorldSpace(point - a)
				else
					points[i + 1] = b + right:VectorToWorldSpace(point - b)
				end
			end
			layPoints(points)
		end, function()
			for _, seg in segs do
				seg:Destroy()
			end
		end)
	end
	function wire.destroy()
		if not snapped then
			for _, seg in segs do
				seg:Destroy()
			end
		end
	end
	wire.lay(sag)
	return wire
end

-- One Morse pulse running `wire` from a to b in `seconds`: a dot a short bead,
-- a dash a long bar, cyan round a white core; it crackles small arcs off its
-- head.
function Morse.pulse(wire: any, long: boolean, seconds: number)
	local share = if long then 0.28 else 0.07 -- of the wire
	local k = if long then 3 else 1
	local glows, cores = {}, {}
	for i = 1, k do
		glows[i] = part({ Name = "Pulse", Material = Enum.Material.Neon, Color = Morse.CYAN, Size = Vector3.new(0.55, 0.55, 1) })
		cores[i] = part({ Name = "Pulse", Material = Enum.Material.Neon, Color = Morse.WHITE, Size = Vector3.new(0.24, 0.24, 1) })
	end
	local arcAt = 0
	add(seconds * (1 + share), function(p, u)
		local head = u * (1 + share)
		local tail = head - share
		local t0, t1 = math.clamp(tail, 0, 1), math.clamp(head, 0, 1)
		local parts, cframes = {}, {}
		for i = 1, k do
			local s = wire.point(t0 + (t1 - t0) * (i - 1) / k)
			local e = wire.point(t0 + (t1 - t0) * i / k)
			local l = math.max(0.05, (e - s).Magnitude)
			glows[i].Size = Vector3.new(0.55, 0.55, l + 0.35)
			cores[i].Size = Vector3.new(0.24, 0.24, l + 0.15)
			local c = if l > 0.06 then CFrame.lookAt((s + e) / 2, e) else CFrame.new(s)
			table.insert(parts, glows[i])
			table.insert(cframes, c)
			table.insert(parts, cores[i])
			table.insert(cframes, c)
		end
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
		if p.age >= arcAt and head <= 1 and not calm() then
			arcAt = p.age + 3 * FRAME
			local at = wire.point(t1)
			local off = Vector3.new(math.random() - 0.5, math.random() - 0.7, math.random() - 0.5) * 2.4
			Manga.bolt(at, at + off, Morse.CYAN, 0.08, 2 * FRAME)
		end
	end, function()
		for i = 1, k do
			glows[i]:Destroy()
			cores[i]:Destroy()
		end
	end)
end

-- A telegraph tape over `at`: the code printed as it is tapped
-- (ticker.tap(long)), each letter under it as it completes
-- (ticker.letter(text)); ticker.close().
function Morse.ticker(at: Vector3)
	local anchor = Instance.new("Attachment")
	anchor.Name = "MorseTape"
	anchor.WorldPosition = at
	anchor.Parent = Workspace.Terrain
	Debris:AddItem(anchor, LONGEST)
	local board = Instance.new("BillboardGui")
	board.Size = UDim2.new(18, 0, 5, 0)
	board.LightInfluence = 0
	board.AlwaysOnTop = true
	board.Adornee = anchor
	board.Parent = anchor
	local function line(y: number, h: number, font: Enum.Font, colour: Color3): TextLabel
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Position = UDim2.fromScale(0, y)
		label.Size = UDim2.fromScale(1, h)
		label.TextScaled = true
		label.Font = font
		label.TextColor3 = colour
		label.Text = ""
		local edge = Instance.new("UIStroke")
		edge.Color = Morse.DEEP
		edge.Thickness = 3
		edge.Parent = label
		label.Parent = board
		return label
	end
	local code = line(0, 0.42, Enum.Font.GothamBlack, Morse.CYAN)
	local letters = line(0.48, 0.52, Enum.Font.SpecialElite, Morse.WHITE)
	return {
		tap = function(long: boolean, gap: boolean)
			code.Text ..= (if long then "—" else "•") .. (if gap then "   " else " ")
		end,
		letter = function(text: string)
			letters.Text ..= text
		end,
		close = function()
			anchor:Destroy()
		end,
	}
end

return StyleKit
