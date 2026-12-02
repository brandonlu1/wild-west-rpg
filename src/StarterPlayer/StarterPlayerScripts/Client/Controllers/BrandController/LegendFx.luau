--[[
	BrandController.LegendFx: the pieces the 2026-12-01 Legendaries' art is
	built from (GhostTrainArt, RoundupArt, DeadMansHandArt, SheriffStarArt).

	Art direction (user, 2026-11-30 and skill vfx-anime-look): flat anime
	colours, three tones lit from one side, light that cuts off instead of
	fading, everything moving, no dark outlines, never red droplets.

	  puff(position, size, tones, life?)   a one-shot cel cloud: three white
	        flipbook layers (VfxArt.LEGENDARY puffBody/Shade/Light) stacked on
	        one spot, each tinted: tones = { body, shade, light } colours
	  burst(position, size, body, core, life?)   a one-shot hit burst, two layers
	  ring(position, size, colour, flat?, life?)   a one-shot torn shock ring;
	        flat lays it on the ground, else it faces the camera
	  dashRing(count, colour, width)   a marching dashed ring on the ground
	        (the warning ring look Hailstorm uses), placed each frame
	  groundY(at)   the ground's height under a point (past characters and effects)
	  part(props)   an anchored, untouchable effect part

	The flipbook emitters copy the vfx-roblox-flipbook-playback stacking: one
	Attachment, one ParticleEmitter per layer, the same flipbook settings on
	every layer so the frames stay in step, ZOffset ordering the layers.
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local VfxArt = require(ReplicatedStorage.Shared.Tables.VfxArt)

local LegendFx = {}

local ART = VfxArt.LEGENDARY
local TAU = 2 * math.pi
local random = Random.new()

-- One emitter of a stacked flipbook. Every layer of one effect gets the same
-- rotation, or the layers come apart.
local function layer(parent: Attachment, texture: string, colour: Color3, size: number, life: number, z: number, rotation: number, flat: boolean, glow: number?)
	local e = Instance.new("ParticleEmitter")
	e.Texture = texture
	e.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
	e.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
	e.FlipbookFramerate = NumberRange.new(math.min(30, 16 / life))
	e.Lifetime = NumberRange.new(life)
	e.Rate = 0
	e.Speed = NumberRange.new(if flat then 0.001 else 0)
	e.EmissionDirection = Enum.NormalId.Top
	e.Size = NumberSequence.new(size)
	e.Color = ColorSequence.new(colour)
	e.Transparency = NumberSequence.new(0)
	e.LightEmission = glow or 0
	e.LightInfluence = 0
	e.ZOffset = z
	e.Rotation = NumberRange.new(rotation)
	e.RotSpeed = NumberRange.new(0)
	e.Orientation = if flat then Enum.ParticleOrientation.VelocityPerpendicular else Enum.ParticleOrientation.FacingCamera
	e.Parent = parent
	return e
end

local function spot(position: Vector3, life: number): Attachment
	local a = Instance.new("Attachment")
	a.Name = "LegendFx"
	a.WorldPosition = position
	a.Parent = Workspace.Terrain
	Debris:AddItem(a, life + 0.3)
	return a
end

-- Shortest flipbook life Roblox can play all 16 frames in (30 fps at most).
local MIN_LIFE = 16 / 30

function LegendFx.puff(position: Vector3, size: number, tones: { Color3 }, life: number?)
	local t = math.max(MIN_LIFE, life or 0.8)
	local a = spot(position, t)
	local r = random:NextNumber(-15, 15) -- the light stays upper left
	local emitters = {
		layer(a, ART.puffBody, tones[1], size, t, 0, r, false),
		layer(a, ART.puffShade, tones[2], size, t, 0.05, r, false),
		layer(a, ART.puffLight, tones[3], size, t, 0.1, r, false),
	}
	for _, e in emitters do
		e:Emit(1)
	end
end

function LegendFx.burst(position: Vector3, size: number, body: Color3, core: Color3, life: number?)
	local t = math.max(MIN_LIFE, life or MIN_LIFE)
	local a = spot(position, t)
	local r = random:NextNumber(0, 360)
	layer(a, ART.burstBody, body, size, t, 0.2, r, false, 0.3):Emit(1)
	layer(a, ART.burstCore, core, size, t, 0.3, r, false, 0.6):Emit(1)
end

function LegendFx.ring(position: Vector3, size: number, colour: Color3, flat: boolean?, life: number?)
	local t = math.max(MIN_LIFE, life or 0.6)
	local a = spot(position, t)
	layer(a, ART.ring, colour, size, t, 0.15, random:NextNumber(0, 360), flat == true, 0.2):Emit(1)
end

-- An anchored effect part nothing can touch, hit or collide with.
function LegendFx.part(props: { [string]: any }): BasePart
	local p = Instance.new(props.ClassName or "Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.SmoothPlastic
	for key, value in props do
		if key ~= "ClassName" then
			(p :: any)[key] = value
		end
	end
	return p :: BasePart
end

-- Raycasts that look for the ground: past characters and every effect.
function LegendFx.groundParams(): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local skip: { Instance } = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(skip, player.Character)
		end
	end
	for _, name in { "Effects", "FeelEffects", "Hitboxes", "PlayerHitboxes" } do
		local folder = Workspace:FindFirstChild(name)
		if folder then
			table.insert(skip, folder)
		end
	end
	params.FilterDescendantsInstances = skip
	return params
end

function LegendFx.groundY(at: Vector3, params: RaycastParams?): number
	local hit = Workspace:Raycast(at + Vector3.new(0, 20, 0), Vector3.new(0, -60, 0), params or LegendFx.groundParams())
	return if hit then hit.Position.Y else at.Y
end

-- A dashed ring on the ground, its dashes marching round (Hailstorm's
-- warning ring look). place(centre, radius, march) every frame it shows.
export type DashRing = {
	place: (self: DashRing, centre: Vector3, radius: number, march: number) -> (),
	show: (self: DashRing, on: boolean) -> (),
	destroy: (self: DashRing) -> (),
}

function LegendFx.dashRing(count: number, colour: Color3, width: number): DashRing
	local dashes = {}
	for _ = 1, count do
		local from = Instance.new("Attachment")
		from.Name = "LegendRing"
		from.Parent = Workspace.Terrain
		local to = Instance.new("Attachment")
		to.Name = "LegendRing"
		to.Parent = Workspace.Terrain
		local line = Instance.new("Beam")
		line.Attachment0 = from
		line.Attachment1 = to
		line.FaceCamera = true
		line.Segments = 1
		line.Width0 = width
		line.Width1 = width
		line.Color = ColorSequence.new(colour)
		line.Transparency = NumberSequence.new(0)
		line.LightEmission = 0
		line.LightInfluence = 0
		line.Enabled = false
		line.Parent = from
		table.insert(dashes, { from = from, to = to, line = line })
	end
	local ring = {}
	function ring.place(_self, centre: Vector3, radius: number, march: number)
		local slot = TAU / count
		for index, dash in dashes do
			local a0 = march + (index - 1) * slot
			local a1 = a0 + slot * 0.6
			dash.from.WorldPosition = centre + Vector3.new(-math.sin(a0) * radius, 0, -math.cos(a0) * radius)
			dash.to.WorldPosition = centre + Vector3.new(-math.sin(a1) * radius, 0, -math.cos(a1) * radius)
		end
	end
	function ring.show(_self, on: boolean)
		for _, dash in dashes do
			dash.line.Enabled = on
		end
	end
	function ring.destroy(_self)
		for _, dash in dashes do
			dash.from:Destroy()
			dash.to:Destroy()
		end
	end
	return ring :: any
end

-- Clones the named MeshPart from ReplicatedStorage.Art.<folder>, or nil
-- while ArtService hasn't loaded it.
function LegendFx.mesh(folder: string, name: string): MeshPart?
	local art = ReplicatedStorage:FindFirstChild("Art")
	local source = art and art:FindFirstChild(folder)
	local found = source and source:FindFirstChild(name)
	if found == nil or not found:IsA("MeshPart") then
		return nil
	end
	local part = found:Clone()
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	return part
end

-- A bullet's line from `from` to `to`, there for `life` seconds (two or three
-- frames by default) and then gone: a cut, never a fade.
function LegendFx.tracer(from: Vector3, to: Vector3, colour: Color3, width: number?, life: number?)
	local length = (to - from).Magnitude
	if length < 0.3 then
		return
	end
	local w = width or 0.18
	local line = LegendFx.part({
		Name = "Tracer",
		Material = Enum.Material.Neon,
		Color = colour,
		Size = Vector3.new(w, w, length),
		CFrame = CFrame.lookAt((from + to) / 2, to),
		Parent = Workspace:FindFirstChild("Effects") or Workspace,
	})
	Debris:AddItem(line, life or 0.07)
end

-- A colour part of the way from `a` to `b` (t clamped to 0..1).
function LegendFx.lerpColor(a: Color3, b: Color3, t: number): Color3
	return a:Lerp(b, math.clamp(t, 0, 1))
end

return LegendFx
