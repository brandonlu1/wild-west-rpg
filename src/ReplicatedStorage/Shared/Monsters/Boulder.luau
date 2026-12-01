--!strict
--[[
	Boulder: one low-poly sandstone rock, built the same from the same seed
	on the server (rocks lying in a scorpion's den: real cover) and on each
	device (the rock in the scorpion's claws and in flight), so the one it
	picks up is the one it throws.

	Three overlapping turned blocks in two flat sand tones. Centred on the
	origin, about Scorpion.BOULDER_RADIUS across each way.
]]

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
	return model
end

return Boulder
