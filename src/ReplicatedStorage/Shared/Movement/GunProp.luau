--!strict
--[[
	GunProp: a placeholder revolver in each hand, so the two-gun aim and
	double-shot clips read as holding pistols. A few flat-coloured blocks; the real guns
	come with the Gear system (Tables.Guns, Inventory).

	Built in "grip space": the origin is where the hand holds it, -Z is the
	muzzle direction and +Y is up. It is welded to the hand's
	RightGripAttachment, the same spot Roblox tools use.

	Server only, called once per character outside the simulation.
]]

local GunProp = {}

local WOOD = Color3.fromRGB(104, 66, 42)
local STEEL = Color3.fromRGB(72, 74, 82)

local function block(name: string, size: Vector3, color: Color3, cframe: CFrame, model: Model): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = color
	part.Material = Enum.Material.SmoothPlastic
	part.CFrame = cframe
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	part.Parent = model
	return part
end

function GunProp.build(): Model
	local model = Instance.new("Model")
	model.Name = "GunProp"

	local handle = block("Handle", Vector3.new(0.1, 0.1, 0.1), STEEL, CFrame.new(), model)
	handle.Transparency = 1
	model.PrimaryPart = handle

	local pieces = {
		block("Grip", Vector3.new(0.2, 0.62, 0.28), WOOD, CFrame.new(0, -0.14, 0.1) * CFrame.Angles(math.rad(-18), 0, 0), model),
		block("Frame", Vector3.new(0.28, 0.34, 0.5), STEEL, CFrame.new(0, 0.26, -0.1), model),
		block("Barrel", Vector3.new(0.14, 0.14, 0.95), STEEL, CFrame.new(0, 0.33, -0.8), model),
		block("Hammer", Vector3.new(0.08, 0.16, 0.1), STEEL, CFrame.new(0, 0.48, 0.17), model),
	}
	for _, piece in pieces do
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = handle
		weld.Part1 = piece
		weld.Parent = piece
	end
	return model
end

-- One prop per hand: the model's name in the character, the hand, its grip.
local HANDS = {
	{ name = "GunProp", hand = "RightHand", grip = "RightGripAttachment" },
	{ name = "GunPropLeft", hand = "LeftHand", grip = "LeftGripAttachment" },
}

local function attachTo(character: Model, side): Model?
	local hand = character:FindFirstChild(side.hand)
	local grip = hand and hand:FindFirstChild(side.grip)
	if hand == nil or not hand:IsA("BasePart") or grip == nil or not grip:IsA("Attachment") then
		return nil
	end
	local existing = character:FindFirstChild(side.name)
	if existing then
		existing:Destroy()
	end

	local model = GunProp.build()
	model.Name = side.name
	local handle = model.PrimaryPart :: BasePart
	model:PivotTo(hand.CFrame * grip.CFrame)

	local weld = Instance.new("Weld")
	weld.Name = "GripWeld"
	weld.Part0 = hand
	weld.Part1 = handle
	weld.C0 = grip.CFrame
	weld.Parent = handle

	model.Parent = character
	return model
end

-- Puts a revolver in each hand (the two-gun set). Returns the right-hand
-- one, or nil if that hand or its grip attachment is missing.
function GunProp.attach(character: Model): Model?
	local right = attachTo(character, HANDS[1])
	attachTo(character, HANDS[2])
	return right
end

return GunProp
