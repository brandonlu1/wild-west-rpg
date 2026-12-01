--!strict
--[[
	GunProp: a placeholder revolver in each hand and another in a holster on
	each hip, on a gun belt. A few flat-coloured blocks; the real guns come with
	the Gear system (Tables.Guns, Inventory).

	A revolver is built in "grip space": the origin is where the hand holds
	it, -Z is the muzzle direction and +Y is up. The hand ones are welded to the
	hand's RightGripAttachment / LeftGripAttachment, the same spot Roblox tools
	use.

	Holsters (v2, 2026-12-01): a slim leather sleeve (tools/gear/gear.py)
	welded to each UpperLeg, flat on the front of the thigh near its outer
	edge and canted, with only the revolver's handle (GunProp.buildHandle)
	standing out of the top, so nothing is inside the leather to clip
	through it (Tables.GearMesh.holster). The user asked for holsters that
	hug the body and said the hand-to-gun match can wait: the draw and
	holster clips still reach for the old spot at the waist
	(Config.Equip.gripPose), so the pistol now jumps between holster and hand.

	Until the gear art has loaded (the first seconds of a server) the old
	holster stands in: a back plate on the side of the hip with a pocket for
	the muzzle, the pistol exactly where the hand holds it in the grip pose,
	worked out from the character's own joints.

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

-- A Model whose PrimaryPart (an invisible "Handle") sits at the grip-space
-- origin, with `pieces(model)` welded to it.
local function assemble(pieces: (Model) -> { BasePart }): Model
	local model = Instance.new("Model")
	model.Name = "GunProp"

	local handle = block("Handle", Vector3.new(0.1, 0.1, 0.1), STEEL, CFrame.new(), model)
	handle.Transparency = 1
	model.PrimaryPart = handle

	for _, piece in pieces(model) do
		local w = Instance.new("WeldConstraint")
		w.Part0 = handle
		w.Part1 = piece
		w.Parent = piece
	end
	return model
end

local function grip(model: Model): BasePart
	return block("Grip", Vector3.new(0.2, 0.62, 0.28), WOOD, CFrame.new(0, -0.14, 0.1) * CFrame.Angles(math.rad(-18), 0, 0), model)
end

local function hammer(model: Model): BasePart
	return block("Hammer", Vector3.new(0.08, 0.16, 0.1), STEEL, CFrame.new(0, 0.48, 0.17), model)
end

function GunProp.build(): Model
	return assemble(function(model)
		return {
			grip(model),
			block("Frame", Vector3.new(0.28, 0.34, 0.5), STEEL, CFrame.new(0, 0.26, -0.1), model),
			block("Barrel", Vector3.new(0.14, 0.14, 0.95), STEEL, CFrame.new(0, 0.33, -0.8), model),
			hammer(model),
		}
	end)
end

-- Only the part of the revolver that shows above a holster: the grip, the
-- hammer and the top of the frame down to the holster's mouth (grip-space
-- z -0.22; the thigh holster's mouth is at -0.2). Nothing sits inside the
-- leather, so nothing can poke through it (user's idea, 2026-12-01). When
-- the real gun models come, split each into barrel and handle and put the
-- handle piece here.
function GunProp.buildHandle(): Model
	return assemble(function(model)
		return {
			grip(model),
			block("Frame", Vector3.new(0.24, 0.34, 0.37), STEEL, CFrame.new(0, 0.26, -0.035), model),
			hammer(model),
		}
	end)
end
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

-- The thigh holster (the gear mesh) and its revolver, welded to the UpperLeg
-- so it rides the leg. False if the leg or the art isn't there yet.
local function attachThighHolster(character: Model, side: string, model: Model): boolean
	local leg = character:FindFirstChild(side .. "UpperLeg")
	if leg == nil or not leg:IsA("BasePart") then
		return false
	end
	local mesh = Dress.piece("Holster" .. side)
	if mesh == nil then
		return false
	end
	local sign = if side == "Right" then 1 else -1
	local size = leg.Size
	local info = GearMesh.holster
	-- The hip frame: on the leg's top front-outer edge, x ahead, y up, z
	-- toward the body's right, leaning by the cant (Tables.GearMesh).
	local hip = CFrame.fromMatrix(
		Vector3.new(sign * size.X / 2, size.Y / 2, -size.Z / 2),
		-Vector3.zAxis,
		Vector3.yAxis,
		Vector3.xAxis
	) * CFrame.Angles(math.rad(-sign * info.cant), 0, 0)

	local leatherAt = hip * CFrame.new(GearMesh.pieces["Holster" .. side].at)
	mesh.Color = LEATHER
	mesh.CFrame = leg.CFrame * leatherAt
	mesh.Parent = model
	weld(leg, mesh, leatherAt)

	-- The revolver barrel down, its grip rising out of the top toward the
	-- leg's outer side (grip space: -Z along the barrel, +Y the sights).
	local gunAt = hip
		* CFrame.fromMatrix(
			Vector3.new(info.gun.X, info.gun.Y, sign * info.gun.Z),
			Vector3.new(sign, 0, 0),
			Vector3.new(0, 0, -sign),
			Vector3.yAxis
		)
	-- Only the handle hangs out of the holster; the barrel isn't there to
	-- poke through the leather.
	local gun = GunProp.buildHandle()
	gun.Name = "Gun"
	gun:PivotTo(leg.CFrame * gunAt)
	weld(leg, gun.PrimaryPart :: BasePart, gunAt)
	gun.Parent = model
	return true
end

local function attachHolster(character: Model, lowerTorso: BasePart, side: string)
	local name = "Holster" .. side
	local existing = character:FindFirstChild(name)
	if existing then
		existing:Destroy()
	end
	local model = Instance.new("Model")
	model.Name = name
	if attachThighHolster(character, side, model) then
		model.Parent = character
		return
	end

	-- Until the art loads: the old holster on the side of the hip, the
	-- pistol where the hand holds it in the grip pose.
	local spot = gripInLowerTorso(character, side)
	if spot == nil then
		model:Destroy()
		return
	end
	local gun = GunProp.build()
	gun.Name = "Gun"
	local handle = gun.PrimaryPart :: BasePart
	gun:PivotTo(lowerTorso.CFrame * spot)
	weld(lowerTorso, handle, spot)
	gun.Parent = model

	-- Leather, in grip space (-Z along the barrel, +Y toward the sights, and
	-- X out to the character's right for both holsters): a pouch round the
	-- lower barrel and a back plate between the pistol and the hip.
	local sign = if side == "Right" then 1 else -1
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
