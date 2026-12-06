--[[
	BrandController.LegendFx: flat cel effect pieces, first made for the
	Legendaries' art and now drawn by the Judge fight (JudgeRenderer and
	JudgeRenderer.Moves require it from here).

	Art direction (user, 2026-11-30 and skill vfx-anime-look): flat anime
	colours, three tones lit from one side, light that cuts off instead of
	fading, everything moving, no dark outlines, never red droplets.

	  puff(position, size, tones, life?)   a one-shot cel cloud: three white
	        flipbook layers (VfxArt.LEGENDARY puffBody/Shade/Light) stacked on
	        one spot, each tinted: tones = { body, shade, light } colours
	  burst(position, size, body, core, life?)   a one-shot hit burst, two layers
	  ring(position, size, colour, flat?, life?, facing?)   a one-shot torn shock
	        ring; flat lays it on the ground, facing stands it across that
	        direction (a punch's air ring), else it faces the camera
	  part(props)   an anchored, untouchable effect part
	  groundParams()   raycasts that find the ground past characters and effects
	  mesh(folder, name)   a clone of a MeshPart ArtService loaded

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

function LegendFx.ring(position: Vector3, size: number, colour: Color3, flat: boolean?, life: number?, facing: Vector3?)
	local t = math.max(MIN_LIFE, life or 0.6)
	local a = spot(position, t)
	if facing and facing.Magnitude > 1e-3 then
		-- The flat ring lies across the attachment's Top: point Top along `facing`
		-- (with an up hint that still works when `facing` is straight up or down).
		local hint = if math.abs(facing.Unit.Y) > 0.95 then Vector3.zAxis else Vector3.yAxis
		a.WorldCFrame = CFrame.lookAt(position, position + facing, hint) * CFrame.Angles(-math.pi / 2, 0, 0)
	end
	layer(a, ART.ring, colour, size, t, 0.15, random:NextNumber(0, 360), flat == true or facing ~= nil, 0.2):Emit(1)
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

return LegendFx
