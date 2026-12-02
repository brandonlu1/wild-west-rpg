--!strict
--[[
	BoxProp: builds a prop from Tables.TestKit (boxes in grip space) as a
	Model of plain parts, the same shapes the review reel draws.

	Grip space is Roblox's RightGripAttachment / LeftGripAttachment: -Z out of
	the fist (a muzzle, a blade's point), +Y the item's top. The model's pivot
	is the grip, so model:PivotTo(hand grip) holds it.

	Each box is { size, centre, rotation (degrees, CFrame.Angles order),
	colour (0-255) }.
]]

local BoxProp = {}

export type Shape = {
	boxes: { { any } },
	tip: { number },
	stow: { any }?,
}

-- The look of a box from its colour: dark greys and blues read as metal.
local function material(colour: Color3): Enum.Material
	local h, s, v = colour:ToHSV()
	if s < 0.18 and v < 0.6 then
		return Enum.Material.Metal
	end
	if h > 0.04 and h < 0.12 and s > 0.35 and v < 0.75 then
		return Enum.Material.Wood
	end
	return Enum.Material.SmoothPlastic
end

local function angles(r: { number }): CFrame
	return CFrame.Angles(math.rad(r[1]), math.rad(r[2]), math.rad(r[3]))
end

function BoxProp.angles(r: { number }): CFrame
	return angles(r)
end

-- `scale` shrinks or grows every box about the grip (default 1).
function BoxProp.build(name: string, shape: Shape, scale: number?): Model
	local k = scale or 1
	local model = Instance.new("Model")
	model.Name = name
	for i, box in shape.boxes do
		local size, centre, rotation, rgb = box[1], box[2], box[3], box[4]
		local part = Instance.new("Part")
		part.Name = `{name}{i}`
		part.Size = Vector3.new(math.max(size[1] * k, 0.05), math.max(size[2] * k, 0.05), math.max(size[3] * k, 0.05))
		part.CFrame = CFrame.new(centre[1] * k, centre[2] * k, centre[3] * k) * angles(rotation)
		part.Color = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
		part.Material = material(part.Color)
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.Massless = true
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Parent = model
	end
	model.WorldPivot = CFrame.new()
	return model
end

return BoxProp
