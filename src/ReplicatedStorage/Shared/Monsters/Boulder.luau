--!strict
--[[
	Boulder: one low-poly sandstone rock, built the same from the same seed
	on the server (rocks lying in a scorpion's den: real cover) and on each
	device (the rock in the scorpion's claws and in flight), so the one it
	picks up is the one it throws.

	Three overlapping turned blocks in two flat sand tones. Centred on the
	origin, about Scorpion.BOULDER_RADIUS across each way.

	Once the Blender boulders have loaded (tools/vfx/boulder.py,
	ReplicatedStorage.Art.boulder; user 2026-12-02: "lets create a boulder
	in blender that it will throw") one of them, picked by the seed, is what
	shows (a MeshPart named "Look"): the server's copy keeps the blocks,
	hidden, as the solid shape that blocks players and bullets; a device's
	copy drops them. Boulder.dress puts the look on a rock built before the
	art arrived.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Scorpion = require(script.Parent.Scorpion)

local Boulder = {}

local TONES = {
	Color3.fromRGB(196, 138, 86),
	Color3.fromRGB(168, 110, 66),
	Color3.fromRGB(214, 164, 108),
}

-- A rock for `seed`, `radius` studs (default Scorpion.BOULDER_RADIUS).
-- `solid`: collides and blocks bullets (the server's); otherwise it is only
-- looked at (a device's copy).
function Boulder.build(seed: number, solid: boolean, radius: number?): Model
	local roll = Random.new(seed)
	local r = radius or Scorpion.BOULDER_RADIUS
	local model = Instance.new("Model")
	model.Name = "Boulder"
	local shapes = {
		{ size = Vector3.new(2.0, 1.55, 1.8), turn = 0.25 },
		{ size = Vector3.new(1.6, 1.7, 1.5), turn = 0.8 },
		{ size = Vector3.new(1.5, 1.2, 1.9), turn = 0.8 },
	}
	for i, shape in shapes do
		local part = Instance.new("Part")
		part.Name = if i == 1 then "Core" else `Chunk{i}`
		part.Size = shape.size * r * roll:NextNumber(0.92, 1.08)
		part.CFrame = CFrame.new(roll:NextNumber(-0.12, 0.12) * r, 0, roll:NextNumber(-0.12, 0.12) * r)
			* CFrame.Angles(
				roll:NextNumber(-shape.turn, shape.turn),
				roll:NextNumber(0, math.pi),
				roll:NextNumber(-shape.turn, shape.turn)
			)
		part.Color = TONES[(i + seed) % #TONES + 1]
		part.Material = Enum.Material.SmoothPlastic
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Anchored = true
		part.CanCollide = solid
		part.CanQuery = solid
		part.CanTouch = false
		part.CastShadow = true
		part.Parent = model
	end
	model.WorldPivot = CFrame.new() -- PivotTo places the rock's centre
	model:SetAttribute("Seed", seed)
	Boulder.dress(model, seed, r)
	return model
end

-- Put the Blender boulder on a rock (true once it has it).
function Boulder.dress(model: Model, seed: number, radius: number?): boolean
	if model:FindFirstChild("Look") then
		return true
	end
	local art = ReplicatedStorage:FindFirstChild("Art")
	local set = art and art:FindFirstChild("boulder")
	local roll = Random.new(seed + 7)
	local template = set and set:FindFirstChild(if roll:NextNumber() < 0.5 then "Boulder1" else "Boulder2")
	if template == nil or not template:IsA("MeshPart") then
		return false
	end
	local r = radius or Scorpion.BOULDER_RADIUS
	local look = template:Clone()
	look.Name = "Look"
	local size = template.Size
	look.Size = size * (2.15 * r / math.max(size.X, size.Z, 1e-3))
	look.CFrame = model:GetPivot()
		* CFrame.Angles(roll:NextNumber(-0.15, 0.15), roll:NextNumber(0, 2 * math.pi), roll:NextNumber(-0.15, 0.15))
	look.Color = Color3.new(1, 1, 1) -- its colours are the mesh's own (vertex colours)
	look.Material = Enum.Material.SmoothPlastic
	look.Anchored = true
	look.CanCollide = false
	look.CanQuery = false
	look.CanTouch = false
	look.CastShadow = true
	look.Massless = true
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") and part ~= look then
			if part.CanCollide then
				part.Transparency = 1
				part.CastShadow = false
			else
				part:Destroy()
			end
		end
	end
	look.Parent = model
	return true
end

return Boulder
