--[[
	WeaponStand (server)
	A wooden weapon stand by the spawn with the weapons on it; walk up and take
	one (user, 2026-12-01: "a weapon stand with the different weapons on them
	so i can choose different weapons"). What you take decides your ultimate
	on Q (BrandService.choose), and it sticks through respawns:

	  Pistols  a pair of revolvers     Q = Dust Devil
	  Sniper   the Deadeye rifle       Q = Deadeye
	  Gatling  the Hailstorm gatling   Q = Hailstorm

	For now the pistols stay your everyday guns either way (the sniper and
	the gatling have no ordinary shots yet); the pick changes the ultimate.
	Prompts use G (E is the roll) and can be clicked or tapped.

	Built from code as the server starts, so it lives in the files (Rojo
	doesn't sync Workspace). The revolvers are Movement.GunProp's; the rifle
	and the gatling are their Brands' own meshes (ReplicatedStorage.Art.deadeye
	and .hailstorm, from ArtService), so each waits for those to load. In
	Studio, Workspace's DevBrand attribute still overrides any pick
	(BrandService).

	Flow: reads Brands, Movement.GunProp, DeadeyeArtTable, HailstormArtTable, Art; calls BrandService.choose
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local DeadeyeArtTable = require(ReplicatedStorage.Shared.Tables.DeadeyeArtTable)
local HailstormArtTable = require(ReplicatedStorage.Shared.Tables.HailstormArtTable)
local Movement = require(ReplicatedStorage.Shared.Movement)

local WeaponStand = {}

WeaponStand.Needs = { "BrandService" }

local services

local LOOK = {
	at = Vector3.new(0, 0, -16), -- on the ground, 16 studs in front of the spawn; faces +Z (the spawn)
	wood = Color3.fromRGB(122, 82, 50),
	darkWood = Color3.fromRGB(86, 56, 34),
	cream = Color3.fromRGB(250, 238, 214),
	gold = Color3.fromRGB(255, 196, 80),
	pistolScale = 1.5, -- the revolvers are shown bigger than life
	rifleScale = 0.85, -- the rifle is long: a little smaller so it fits its slot
	gatlingScale = 1,
	-- The prop guns' plain tones, by the tone names in their art tables.
	tones = {
		wood = Color3.fromRGB(122, 74, 40),
		steel = Color3.fromRGB(70, 72, 80),
		dark = Color3.fromRGB(44, 46, 52),
		brass = Color3.fromRGB(214, 168, 72),
	},
	slot = 4.9, -- studs between slots (each has the board between two posts)
}

-- What each slot holds: its name on the stand, the Brand it gives, and
-- where it sits on the board (studs along the stand, from its middle).
local SLOTS = {
	{ id = "Pistols", brand = "DustDevil", label = "PISTOLS", sub = "Q: DUST DEVIL", x = -LOOK.slot },
	{ id = "Sniper", brand = "Deadeye", label = "SNIPER", sub = "Q: DEADEYE", x = 0 },
	{ id = "Gatling", brand = "Hailstorm", label = "GATLING", sub = "Q: HAILSTORM", x = LOOK.slot },
}

local function block(name: string, size: Vector3, cframe: CFrame, colour: Color3, parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cframe
	part.Color = colour
	part.Material = Enum.Material.Wood
	part.Anchored = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

-- Makes every part of a display piece fixed and out of the way.
local function settle(model: Instance)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanTouch = false
			d.CanQuery = false
		elseif d:IsA("JointInstance") or d:IsA("WeldConstraint") then
			d:Destroy()
		end
	end
end

-- A plaque on the shelf's front edge with the slot's name.
local function plaque(slot, base: CFrame, parent: Instance)
	local part = block("Plaque" .. slot.id, Vector3.new(3.4, 0.9, 0.12), base * CFrame.new(slot.x, 2.35, 1.27), LOOK.darkWood, parent)
	part.CanCollide = false
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Back -- +Z: toward the spawn and the player
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 60
	gui.LightInfluence = 0
	gui.Parent = part
	local function line(text: string, y: number, height: number, colour: Color3)
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, height)
		label.Position = UDim2.fromScale(0, y)
		label.Font = Enum.Font.GothamBlack
		label.TextScaled = true
		label.TextColor3 = colour
		label.Text = text
		label.Parent = gui
	end
	line(slot.label, 0.06, 0.52, LOOK.cream)
	line(slot.sub, 0.6, 0.34, LOOK.gold)
end

-- The take prompt, on an invisible spot in front of the slot.
local function prompt(slot, base: CFrame, parent: Instance)
	local spot = Instance.new("Part")
	spot.Name = "Take" .. slot.id
	spot.Size = Vector3.new(1, 1, 1)
	spot.CFrame = base * CFrame.new(slot.x, 3.4, 1.2)
	spot.Transparency = 1
	spot.Anchored = true
	spot.CanCollide = false
	spot.CanQuery = false
	spot.CanTouch = false
	spot.Parent = parent
	local p = Instance.new("ProximityPrompt")
	p.ActionText = "Take"
	p.ObjectText = slot.label:sub(1, 1) .. slot.label:sub(2):lower()
	p.KeyboardKeyCode = Enum.KeyCode.G -- E is the roll
	p.GamepadKeyCode = Enum.KeyCode.DPadRight
	p.HoldDuration = 0
	p.MaxActivationDistance = 9
	p.RequiresLineOfSight = false
	p.Parent = spot
	p.Triggered:Connect(function(player)
		services.BrandService.choose(player, slot.brand)
	end)
end

-- Two revolvers hanging one above the other on the board, muzzles left,
-- shown bigger than life so they read from a distance.
local function pistols(slot, base: CFrame, parent: Instance)
	for i, y in { 4.15, 3.1 } do
		local gun = Movement.GunProp.build()
		gun.Name = "Revolver" .. i
		settle(gun)
		gun:ScaleTo(LOOK.pistolScale)
		-- The pivot is the grip; the barrel runs off to the left of it.
		gun:PivotTo(base * CFrame.new(slot.x + 1.3, y, -0.3) * CFrame.Angles(0, math.pi / 2, 0))
		gun.Parent = parent
	end
end

-- A Brand's prop gun on the board, muzzle right, once its meshes are in:
-- the pieces of `artTable` (in grip space) whose kind `wanted` accepts, from
-- ReplicatedStorage.Art[artKey]. `ahead`: studs from the grip to the gun's
-- middle along the barrel, so the gun sits centred on its slot.
local function propGun(slot, base: CFrame, parent: Instance, name: string, artKey: string, artTable: any,
	wanted: (string) -> boolean, scale: number, ahead: number)
	task.spawn(function()
		local art = ReplicatedStorage:WaitForChild("Art", 60)
		local source = art and art:WaitForChild(artKey, 60)
		if source == nil then
			warn(`[WeaponStand] the {artKey} meshes never loaded; the {slot.id} slot is empty`)
			return
		end
		local model = Instance.new("Model")
		model.Name = name
		-- Grip space: -Z is the muzzle, so turning a quarter right points it
		-- along +X; the grip sits `ahead` left of the slot's middle.
		local grip = base * CFrame.new(slot.x - ahead * scale, 3.55, -0.3) * CFrame.Angles(0, -math.pi / 2, 0)
		for _, piece in artTable.pieces do
			local template = if wanted(piece.kind) then source:FindFirstChild(piece.name) else nil
			if template and template:IsA("MeshPart") then
				local part = template:Clone()
				part.Color = LOOK.tones[piece.tone] or LOOK.tones.steel
				part.Material = Enum.Material.SmoothPlastic
				part.Size = piece.size * scale
				part.CFrame = grip * CFrame.new(piece.at * scale)
				part.Parent = model
			end
		end
		settle(model)
		model.Parent = parent
	end)
end

-- The Deadeye rifle: it runs from the stock (+1.36) to the muzzle (-3.28),
-- so its middle is 0.96 ahead of the grip.
local function rifle(slot, base: CFrame, parent: Instance)
	propGun(slot, base, parent, "Rifle", "deadeye", DeadeyeArtTable, function(kind)
		return kind == "rifle"
	end, LOOK.rifleScale, 0.96)
end

-- The Hailstorm gatling: from the crank (+0.75) to the muzzle (-2.8), its
-- middle 1.03 ahead of the grip.
local function gatling(slot, base: CFrame, parent: Instance)
	propGun(slot, base, parent, "Gatling", "hailstorm", HailstormArtTable, function()
		return true
	end, LOOK.gatlingScale, 1.03)
end

function WeaponStand.build(): Model
	local stand = Instance.new("Model")
	stand.Name = "WeaponStand"
	-- Stand on whatever ground is there.
	local ground = Workspace:Raycast(LOOK.at + Vector3.new(0, 50, 0), Vector3.new(0, -100, 0))
	local base = CFrame.new(Vector3.new(LOOK.at.X, if ground then ground.Position.Y else LOOK.at.Y, LOOK.at.Z))

	-- A post between each pair of slots and one at each end.
	local width = LOOK.slot * #SLOTS
	for i = 0, #SLOTS do
		local x = -width / 2 + i * LOOK.slot
		block("Post", Vector3.new(0.5, 5.2, 0.5), base * CFrame.new(x, 2.6, -0.5), LOOK.darkWood, stand)
	end
	block("Board", Vector3.new(width, 3.4, 0.3), base * CFrame.new(0, 3.5, -0.6), LOOK.wood, stand)
	block("Shelf", Vector3.new(width, 0.3, 1.6), base * CFrame.new(0, 2.05, 0.45), LOOK.darkWood, stand)
	block("Top", Vector3.new(width + 0.6, 0.45, 0.8), base * CFrame.new(0, 5.4, -0.5), LOOK.darkWood, stand)
	for _, slot in SLOTS do
		-- Two pegs under each display.
		for _, dx in { -1, 1 } do
			local peg = block("Peg", Vector3.new(0.2, 0.2, 0.5), base * CFrame.new(slot.x + dx, 2.75, -0.25), LOOK.darkWood, stand)
			peg.CanCollide = false
		end
		plaque(slot, base, stand)
		prompt(slot, base, stand)
		if slot.id == "Pistols" then
			pistols(slot, base, stand)
		elseif slot.id == "Sniper" then
			rifle(slot, base, stand)
		else
			gatling(slot, base, stand)
		end
	end
	stand.Parent = Workspace
	return stand
end

function WeaponStand.init(registry)
	services = registry
end

function WeaponStand.start()
	WeaponStand.build()
end

return WeaponStand
