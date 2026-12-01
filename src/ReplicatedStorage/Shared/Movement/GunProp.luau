--!strict
--[[
	GunProp: a placeholder revolver in each hand and another in a holster on
	each hip, on a gun belt. A few flat-coloured blocks; the real guns come with
	the Gear system (Tables.Guns, Inventory).

	A revolver is built in "grip space": the origin is where the hand holds
	it, -Z is the muzzle direction and +Y is up. The hand ones are welded to the
	hand's RightGripAttachment / LeftGripAttachment, the same spot Roblox tools
	use.

	Each holstered revolver is welded to the LowerTorso exactly where the hand
	holds its pistol in Config.Equip.gripPose (the draw and holster clips'
	GRIP pose), worked out from the character's own joints. So when the hand
	reaches the grip, the hand pistol and the holstered one are in the same
	place, and showing one instead of the other doesn't jump.

	The holster is a back plate, flat on the side of the hip, with a pocket
	for the muzzle: cut low enough that a pistol pulled POUCH_CLEAR studs
	along its barrel has its muzzle out of the leather. The DrawPistol clip
	pulls it a little further than that before turning it (PISTOL_PULL in
	make_clips.py). The pull is short because the holster sits high, at the
	waist, where the arm has little room left to lift.

	  attach(character)        server, once per character (and again once the
	                           avatar's own body parts load)
	  show(character, inHands, both)
	                           client, each frame: pistols in the hands, or in
	                           the holsters (Equip.gunsInHands decides). With
	                           Config.Equip.pistols at 1 the left pistol stays
	                           in its holster, unless `both` (during a Brand).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(script.Parent.Config)
local Dress = require(ReplicatedStorage.Shared.Avatar.Dress)
local GearMesh = require(ReplicatedStorage.Shared.Tables.GearMesh)

local GunProp = {}

local WOOD = Color3.fromRGB(104, 66, 42)
local STEEL = Color3.fromRGB(72, 74, 82)
local LEATHER = Color3.fromRGB(78, 50, 32)
local BRASS = Color3.fromRGB(196, 158, 82)

-- Grip space: the barrel's tip is this far along -Z, and the pouch lets it
-- go after the pistol has come out this far.
local BARREL_TIP = 1.275
local POUCH_CLEAR = 0.38
local POUCH_BOTTOM = 1.37

local function block(name: string, size: Vector3, color: Color3, cframe: CFrame, parent: Instance): Part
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
	part.Parent = parent
	return part
end

-- part1 rides on part0 at `offset` (part0's space).
local function weld(part0: BasePart, part1: BasePart, offset: CFrame)
	local w = Instance.new("Weld")
	w.Part0 = part0
	w.Part1 = part1
	w.C0 = offset
	w.Parent = part1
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
		local w = Instance.new("WeldConstraint")
		w.Part0 = handle
		w.Part1 = piece
		w.Parent = piece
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

	local w = Instance.new("Weld")
	w.Name = "GripWeld"
	w.Part0 = hand
	w.Part1 = handle
	w.C0 = grip.CFrame
	w.Parent = handle

	model.Parent = character
	return model
end

local function attachment(character: Model, partName: string, name: string): Attachment?
	local part = character:FindFirstChild(partName)
	local found = part and part:FindFirstChild(name)
	return if found and found:IsA("Attachment") then found else nil
end

-- Where a hand in Config.Equip.gripPose holds its pistol, in LowerTorso space:
-- each joint is Part1 = Part0 * attachment0 * pose * attachment1:Inverse().
local function gripInLowerTorso(character: Model, side: string): CFrame?
	local pose = Config.Equip.gripPose :: { [string]: { number } }
	local chain = {
		{ "LowerTorso", "UpperTorso", "WaistRigAttachment" },
		{ "UpperTorso", side .. "UpperArm", side .. "ShoulderRigAttachment" },
		{ side .. "UpperArm", side .. "LowerArm", side .. "ElbowRigAttachment" },
		{ side .. "LowerArm", side .. "Hand", side .. "WristRigAttachment" },
	}
	local cf = CFrame.identity
	for _, link in chain do
		local a0 = attachment(character, link[1], link[3])
		local a1 = attachment(character, link[2], link[3])
		local angles = pose[link[2]]
		if a0 == nil or a1 == nil or angles == nil then
			return nil
		end
		local turn = CFrame.Angles(math.rad(angles[1]), math.rad(angles[2]), math.rad(angles[3]))
		cf = cf * a0.CFrame * turn * a1.CFrame:Inverse()
	end
	local grip = attachment(character, side .. "Hand", side .. "GripAttachment")
	return if grip then cf * grip.CFrame else nil
end

local function attachHolster(character: Model, lowerTorso: BasePart, side: string)
	local spot = gripInLowerTorso(character, side)
	if spot == nil then
		return
	end
	local name = "Holster" .. side
	local existing = character:FindFirstChild(name)
	if existing then
		existing:Destroy()
	end
	local model = Instance.new("Model")
	model.Name = name

	-- The pistol, where the hand holds it in the grip pose.
	local gun = GunProp.build()
	gun.Name = "Gun"
	local handle = gun.PrimaryPart :: BasePart
	gun:PivotTo(lowerTorso.CFrame * spot)
	weld(lowerTorso, handle, spot)
	gun.Parent = model

	-- Leather, in grip space (-Z along the barrel, +Y toward the sights, and
	-- X out to the character's right for both holsters). A pouch around the
	-- lower barrel, and a back plate on the body side from the pouch up past
	-- the frame, so the grip, hammer and frame stay out for the hand.
	-- The plate fills the space between the pistol and the hip: Config's grip
	-- pose puts the pistol 0.26 studs out from the side of the leg, so the
	-- plate's inner face lies on it. Both are the gear meshes (tools/gear/
	-- gear.py builds them in this grip space) once the art has loaded, and
	-- plain blocks of the same size until then.
	local sign = if side == "Right" then 1 else -1
	local pouchMesh = Dress.piece("HolsterPouch")
	local plateMesh = Dress.piece("HolsterPlate")
	if pouchMesh and plateMesh then
		local pieces = GearMesh.pieces
		pouchMesh.Color = LEATHER
		pouchMesh.Parent = model
		weld(lowerTorso, pouchMesh, spot * CFrame.new(pieces.HolsterPouch.at))
		pouchMesh.CFrame = lowerTorso.CFrame * spot * CFrame.new(pieces.HolsterPouch.at)
		plateMesh.Color = LEATHER
		plateMesh.Parent = model
		local plateAt = spot * CFrame.new(pieces.HolsterPlate.at + Vector3.new(-sign * 0.2, 0, 0))
		weld(lowerTorso, plateMesh, plateAt)
		plateMesh.CFrame = lowerTorso.CFrame * plateAt
	else
		if pouchMesh then
			pouchMesh:Destroy()
		end
		if plateMesh then
			plateMesh:Destroy()
		end
		local mouth = BARREL_TIP - POUCH_CLEAR
		local pouch = spot * CFrame.new(0, 0.31, -(mouth + POUCH_BOTTOM) / 2)
		weld(
			lowerTorso,
			block("Leather", Vector3.new(0.38, 0.48, POUCH_BOTTOM - mouth), LEATHER, lowerTorso.CFrame * pouch, model),
			pouch
		)
		local plateTop = 0.2 -- above the grip's origin, behind the hammer
		local plate = spot * CFrame.new(-sign * 0.2, 0.3, (plateTop - POUCH_BOTTOM) / 2)
		weld(
			lowerTorso,
			block("Plate", Vector3.new(0.1, 0.6, plateTop + POUCH_BOTTOM), LEATHER, lowerTorso.CFrame * plate, model),
			plate
		)
	end

	-- A strap from the side of the belt to the top of the back plate.
	local from = Vector3.new(sign * lowerTorso.Size.X / 2, 0, 0)
	local to = (spot * CFrame.new(-sign * 0.2, 0.3, 0.05)).Position
	local strap = CFrame.lookAt((from + to) / 2, to)
	weld(lowerTorso, block("Strap", Vector3.new(0.3, 0.06, (to - from).Magnitude), LEATHER, lowerTorso.CFrame * strap, model), strap)

	model.Parent = character
end

local function attachBelt(character: Model, lowerTorso: BasePart)
	local existing = character:FindFirstChild("GunBelt")
	if existing then
		existing:Destroy()
	end
	local model = Instance.new("Model")
	model.Name = "GunBelt"
	-- The gear meshes (belt, cartridge loops, buckle) fitted to this
	-- LowerTorso, or blocks until the art has loaded.
	local belt = Dress.attach("GunBelt", lowerTorso, LEATHER, model)
	if belt then
		Dress.attach("Cartridges", lowerTorso, BRASS, model)
		Dress.attach("Buckle", lowerTorso, BRASS, model)
		model.Parent = character
		return
	end
	local size = lowerTorso.Size
	local band = CFrame.new(0, size.Y * 0.15, 0)
	weld(lowerTorso, block("Belt", Vector3.new(size.X + 0.08, 0.26, size.Z + 0.08), LEATHER, lowerTorso.CFrame * band, model), band)
	local buckle = CFrame.new(0, size.Y * 0.15, -size.Z / 2 - 0.05)
	weld(lowerTorso, block("Buckle", Vector3.new(0.34, 0.24, 0.06), BRASS, lowerTorso.CFrame * buckle, model), buckle)
	model.Parent = character
end

-- Puts a revolver in each hand and one in each holster, on a gun belt.
-- Returns the right-hand one, or nil if that hand or its grip is missing.
function GunProp.attach(character: Model): Model?
	local right = attachTo(character, HANDS[1])
	attachTo(character, HANDS[2])
	local lowerTorso = character:FindFirstChild("LowerTorso")
	if lowerTorso and lowerTorso:IsA("BasePart") then
		attachBelt(character, lowerTorso)
		attachHolster(character, lowerTorso, "Right")
		attachHolster(character, lowerTorso, "Left")
		-- Spawned before the gear art loaded (the first seconds of a server):
		-- leather blocks now, the meshes once the art is in.
		if not Dress.loaded() then
			task.spawn(function()
				if Dress.ready(60) and character.Parent and character:FindFirstChild("LowerTorso") == lowerTorso then
					attachBelt(character, lowerTorso)
					attachHolster(character, lowerTorso, "Right")
					attachHolster(character, lowerTorso, "Left")
				end
			end)
		end
	end
	return right
end

-- Client: which way each prop was last shown, so parts are only touched on a
-- change (a prop rebuilt by attach() is a new model and gets set again).
local shown: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function setShown(model: Instance?, visible: boolean)
	if model == nil or shown[model] == visible then
		return
	end
	shown[model] = visible
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part.Name ~= "Handle" then
			part.Transparency = if visible then 0 else 1
		end
	end
end

-- Client: the pistols in the hands (true) or in the holsters (false). With one
-- pistol (Config.Equip.pistols) only the right one is ever drawn, unless
-- `both` is set (a Brand that fires the pair).
function GunProp.show(character: Model, inHands: boolean, both: boolean?)
	local leftInHand = inHands and (Config.Equip.pistols == 2 or both == true)
	setShown(character:FindFirstChild("GunProp"), inHands)
	setShown(character:FindFirstChild("GunPropLeft"), leftInHand)
	local right = character:FindFirstChild("HolsterRight")
	setShown(right and right:FindFirstChild("Gun"), not inHands)
	local left = character:FindFirstChild("HolsterLeft")
	setShown(left and left:FindFirstChild("Gun"), not leftInHand)
end

return GunProp
