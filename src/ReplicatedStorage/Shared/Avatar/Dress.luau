--!strict
--[[
	Dress: puts game gear (Tables.Looks) on any R15 character, over the
	player's own avatar (user, 2026-12-01: "i want them to have their own
	avatar and then we put gear on them").

	Every gear piece is a MeshPart from the "gear" Model asset (tools/gear/
	gear.py -> ReplicatedStorage.Art.gear, loaded by ArtService), built in the
	frame of one body part of a standard R15 body (Tables.GearMesh). Here it
	is scaled to the character's own part: avatars differ a lot (a bundle foot
	can be 0.8 studs tall where the standard one is 0.31), so a hat follows
	the head's width, boots follow each foot and lower leg, a gun belt the
	LowerTorso. Pieces are welded on, never collide, query or touch, and add
	no mass: they are looks only (hits use fixed hitboxes anyway).

	The avatar's own accessories that would poke through are hidden while a
	look covers them (Looks[key].hides, by AccessoryType; older accessories
	without a type are matched by their attachment, so a hat on
	HatAttachment counts as a Hat). They come back when nothing hides them.

	Server only: what the server welds on, everyone sees.
	  Dress.wear(character, looks)   looks = { [slot] = look key or nil };
	                                 rebuilds only the slots that changed
	  Dress.fit(frame, part)         -> offset on the part, scale (Vector3)
	  Dress.piece(name)              -> a fresh MeshPart, or nil until the
	                                 art has loaded
	  Dress.attach(name, bodyPart, color, parent)
	                                 one piece fitted to one body part
	  Dress.loaded()                 -> whether the art is in
	  Dress.ready(timeout)           -> true once the art is in (yields)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GearMesh = require(ReplicatedStorage.Shared.Tables.GearMesh)
local Looks = require(ReplicatedStorage.Shared.Tables.Looks)

local Dress = {}

local ART_KEY = "gear"
local SIDES = { "Left", "Right" }
local HIDDEN = "DressHidden" -- attribute on a hidden accessory's Handle: its own Transparency
local WORN = "DressLook" -- attribute on a slot's model: the look it shows

-- The looks each character was last asked to wear (a late retry uses these).
local latest: { [Model]: { [string]: string? } } = setmetatable({}, { __mode = "k" }) :: any
local waiting: { [Model]: boolean } = setmetatable({}, { __mode = "k" }) :: any

-- Accessories without an AccessoryType, by the attachment they hang from.
local TYPE_BY_ATTACHMENT = {
	HatAttachment = "Hat",
	HairAttachment = "Hair",
}

local function art(): Instance?
	local folder = ReplicatedStorage:FindFirstChild("Art")
	return folder and folder:FindFirstChild(ART_KEY)
end

function Dress.loaded(): boolean
	return art() ~= nil
end

function Dress.ready(timeout: number): boolean
	local deadline = os.clock() + timeout
	while art() == nil and os.clock() < deadline do
		task.wait(0.25)
	end
	return art() ~= nil
end

function Dress.piece(name: string): MeshPart?
	local folder = art()
	local source = folder and folder:FindFirstChild(name)
	if source == nil or not source:IsA("MeshPart") then
		return nil
	end
	local part = source:Clone()
	-- The glb's material became a SurfaceAppearance: fully rough (matte) with
	-- a clear colour map in Overlay mode, so the part's own Color shows. Kept.
	for _, d in part:GetDescendants() do
		if d:IsA("JointInstance") then
			d:Destroy()
		end
	end
	part.Anchored = false
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	part.CastShadow = true
	part.Material = Enum.Material.SmoothPlastic
	part.TextureID = ""
	return part
end

-- Where a frame's origin sits on `part` (in its space) and how much to scale
-- what is built in it.
function Dress.fit(frameName: string, part: BasePart): (CFrame, Vector3)
	local frame = GearMesh.frames[frameName]
	local size = part.Size
	local ratio = size / frame.ref
	local scale
	if frame.fit == "even" then
		local s = math.max(ratio.X, ratio.Z)
		scale = Vector3.new(s, s, s)
	elseif frame.fit == "footprint" then
		scale = Vector3.new(ratio.X, (ratio.X + ratio.Z) / 2, ratio.Z)
	else
		scale = ratio
	end
	return CFrame.new(frame.anchor * size), scale
end

local function weld(part0: BasePart, part1: BasePart, offset: CFrame)
	part1.CFrame = part0.CFrame * offset
	local w = Instance.new("Weld")
	w.Part0 = part0
	w.Part1 = part1
	w.C0 = offset
	w.Parent = part1
end

-- One piece on one body part, scaled to it. Returns the MeshPart, or nil.
function Dress.attach(name: string, bodyPart: BasePart, color: Color3, parent: Instance): MeshPart?
	local info = GearMesh.pieces[name]
	local mesh = info and Dress.piece(name)
	if info == nil or mesh == nil then
		return nil
	end
	local origin, scale = Dress.fit(info.frame, bodyPart)
	mesh.Size = info.size * scale
	mesh.Color = color
	mesh.Parent = parent
	weld(bodyPart, mesh, origin * CFrame.new(info.at * scale))
	return mesh
end

-- The body parts a piece goes on: both sides for "Foot" and "LowerLeg".
local function bodyParts(character: Model, partName: string): { BasePart }
	local found = {}
	local names = if partName == "Foot" or partName == "LowerLeg"
		then { SIDES[1] .. partName, SIDES[2] .. partName }
		else { partName }
	for _, name in names do
		local part = character:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			table.insert(found, part)
		end
	end
	return found
end

local function accessoryKind(accessory: Accessory): string
	local kind = accessory.AccessoryType.Name
	if kind ~= "Unknown" then
		return kind
	end
	local handle = accessory:FindFirstChild("Handle")
	if handle then
		for _, child in handle:GetChildren() do
			local byName = child:IsA("Attachment") and TYPE_BY_ATTACHMENT[child.Name]
			if byName then
				return byName
			end
		end
	end
	return kind
end

-- Hides the avatar's accessories that any worn look covers; shows the rest.
local function hideCovered(character: Model, covered: { [string]: boolean })
	for _, accessory in character:GetChildren() do
		if not accessory:IsA("Accessory") then
			continue
		end
		local handle = accessory:FindFirstChild("Handle")
		if handle == nil or not handle:IsA("BasePart") then
			continue
		end
		local saved = handle:GetAttribute(HIDDEN)
		if covered[accessoryKind(accessory)] then
			if saved == nil then
				handle:SetAttribute(HIDDEN, handle.Transparency)
				handle.Transparency = 1
			end
		elseif type(saved) == "number" then
			handle.Transparency = saved
			handle:SetAttribute(HIDDEN, nil)
		end
	end
end

local function build(character: Model, slot: string, key: string): Model?
	local look = Looks[key]
	if look == nil then
		warn(`[Dress] no look {key}`)
		return nil
	end
	local model = Instance.new("Model")
	model.Name = "Wear" .. slot
	model:SetAttribute(WORN, key)
	for name, color in look.pieces do
		local info = GearMesh.pieces[name]
		if info == nil then
			continue
		end
		for _, bodyPart in bodyParts(character, GearMesh.frames[info.frame].part) do
			Dress.attach(name, bodyPart, color, model)
		end
	end
	if #model:GetChildren() == 0 then
		model:Destroy()
		return nil
	end
	model.Parent = character
	return model
end

-- Puts on `looks` (slot -> look key; nil takes the slot off). A slot already
-- showing the same look is left as it is, unless `rebuild` (the body parts
-- were replaced, so the welds went with them).
function Dress.wear(character: Model, looks: { [string]: string? }, rebuild: boolean?)
	latest[character] = looks
	local covered: { [string]: boolean } = {}
	local slots: { [string]: boolean } = {}
	for _, child in character:GetChildren() do
		local slot = child:IsA("Model") and string.match(child.Name, "^Wear(.+)$")
		if slot then
			slots[slot] = true
		end
	end
	for slot in looks do
		slots[slot] = true
	end
	local missingArt = false
	for slot in slots do
		local key = looks[slot]
		local existing = character:FindFirstChild("Wear" .. slot)
		local same = existing ~= nil and existing:GetAttribute(WORN) == key
		if existing and (not same or rebuild) then
			existing:Destroy()
			existing = nil
		end
		if key and existing == nil then
			if art() == nil then
				missingArt = true
			else
				build(character, slot, key)
			end
		end
		local look = key and Looks[key]
		if look then
			for _, kind in look.hides do
				covered[kind] = true
			end
		end
	end
	hideCovered(character, covered)
	-- The first players can spawn before the art has loaded: dress them once it has.
	if missingArt and not waiting[character] then
		waiting[character] = true
		task.spawn(function()
			local ok = Dress.ready(60)
			waiting[character] = nil
			if ok and character.Parent and latest[character] then
				Dress.wear(character, latest[character] :: any)
			end
		end)
	end
end

return Dress
