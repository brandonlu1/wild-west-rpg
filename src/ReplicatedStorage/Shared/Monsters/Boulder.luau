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

	Looks (`look`, also kept as the model's Look attribute):
	  "Boulder"    (the default) Boulder1 or Boulder2 from ReplicatedStorage.Art
	               .boulder, vertex colours, so Part.Color tints it (the Judge's
	               dark starsteel rocks rely on that)
	  "ThrowRock"  Boulder.THROW_LOOK, the Mother Scorpion's rock (user
	               2026-12-03: "a single boulder that would be thrown by the
	               scorpion", then "make it break where the cracks are"):
	               ReplicatedStorage.Art.breakables.ThrowRock, hand painted (a
	               colour + normal map that Color can't tint), turned only about
	               the vertical. Its centre of mass sits on the model's pivot,
	               so it tumbles about it in flight, and the Look part carries
	               Scale and Offset attributes (Boulder.origin) so
	               ScorpionRenderer.RockBreak can put its broken pieces exactly
	               where they were in it.
	Both are sized so the rock is 2.15 x radius across at its widest.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Scorpion = require(script.Parent.Scorpion)

local Boulder = {}

Boulder.THROW_LOOK = "ThrowRock"

-- The ReplicatedStorage.Art set each look comes from.
local SETS = { Boulder = "boulder", ThrowRock = "breakables" }

local TONES = {
	Color3.fromRGB(196, 138, 86),
	Color3.fromRGB(168, 110, 66),
	Color3.fromRGB(214, 164, 108),
}

-- A rock for `seed`, `radius` studs (default Scorpion.BOULDER_RADIUS).
-- `solid`: collides and blocks bullets (the server's); otherwise it is only
-- looked at (a device's copy). `look`: "Boulder" (default) or "ThrowRock".
function Boulder.build(seed: number, solid: boolean, radius: number?, look: string?): Model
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
	model:SetAttribute("Look", look or "Boulder")
	Boulder.dress(model, seed, r)
	return model
end

-- The Art set a look needs (wait for this child of ReplicatedStorage.Art
-- before dressing rocks built early).
function Boulder.setFor(look: string?): string
	return SETS[look or "Boulder"] or SETS.Boulder
end

-- A ThrowRock look's own origin (its centre of mass, turned as the rock is)
-- and its scale against the Blender model; nil for any other look.
function Boulder.origin(model: Model): (CFrame?, number?)
	local look = model:FindFirstChild("Look")
	local scale = look and look:GetAttribute("Scale")
	local offset = look and look:GetAttribute("Offset")
	if look == nil or not look:IsA("BasePart") or type(scale) ~= "number" or typeof(offset) ~= "Vector3" then
		return nil, nil
	end
	return look.CFrame * CFrame.new(-offset), scale
end

-- Put the Blender boulder on a rock (true once it has it). The look is the
-- model's Look attribute (Boulder.build sets it).
function Boulder.dress(model: Model, seed: number, radius: number?): boolean
	if model:FindFirstChild("Look") then
		return true
	end
	local kind = (model:GetAttribute("Look") :: string?) or "Boulder"
	local art = ReplicatedStorage:FindFirstChild("Art")
	local set = art and art:FindFirstChild(Boulder.setFor(kind))
	local roll = Random.new(seed + 7)
	local name = if kind == Boulder.THROW_LOOK then "ThrowRock" elseif roll:NextNumber() < 0.5 then "Boulder1" else "Boulder2"
	local template = set and set:FindFirstChild(name)
	if template == nil or not template:IsA("MeshPart") then
		return false
	end
	local r = radius or Scorpion.BOULDER_RADIUS
	local look = template:Clone()
	look.Name = "Look"
	local size = template.Size
	local scale = 2.15 * r / math.max(size.X, size.Z, 1e-3)
	look.Size = size * scale
	if kind == Boulder.THROW_LOOK then
		-- Upright (it sits on its flat side), centre of mass on the pivot: the
		-- template sits where the glb put it, so its position is its box
		-- centre measured from that centre of mass.
		local offset = template.Position * scale
		look.CFrame = model:GetPivot() * CFrame.Angles(0, roll:NextNumber(0, 2 * math.pi), 0) * CFrame.new(offset)
		look:SetAttribute("Scale", scale)
		look:SetAttribute("Offset", offset)
	else
		look.CFrame = model:GetPivot()
			* CFrame.Angles(roll:NextNumber(-0.15, 0.15), roll:NextNumber(0, 2 * math.pi), roll:NextNumber(-0.15, 0.15))
	end
	look.Color = Color3.new(1, 1, 1) -- its colours are its own (vertex colours, or ThrowRock's painted maps)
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
