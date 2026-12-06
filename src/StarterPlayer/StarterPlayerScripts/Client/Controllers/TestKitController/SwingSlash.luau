--[[
	TestKitController.SwingSlash: the swing's slash, the YorusDevs way (user,
	2026-12-05: "rebuild it his way"; his method in the skills
	vfx-draw-layered-textures and vfx-roblox-flipbook-playback). Three white
	layers drawn by code (tools/vfx/slash_flipbook.py: rim, body, core), each
	a 16-frame flipbook sheet the game tints, stacked on a flat card laid in
	the swing's plane: it grows in, lives and breaks apart. While the blade is
	still going the card's head rides it, so there is never a gap between the
	slash and the blade.

	Why a card: Beams and Trails cannot play flipbooks, and an EditableMesh
	ribbon cannot tint its layers apart and costs editable memory for every
	slash. A Texture can do both: Color3 tints its white, and OffsetStudsU/V
	pick the frame out of the sheet. A Texture shows on one side of its card,
	so a second card faces the other way and shows the mirrored frames (the
	sheet's right half), which puts the same slash in the same place.

	SwingSlash.spawn(frame, radius, spec, tipNow)
	    frame   the swing frame (SwingWind's swingFrame): its centre the pivot,
	            -Z at the blade's tip, the swing going -X, +Y the plane's normal
	    radius  the slash's outer edge round the pivot (studs)
	    spec    Tables.SwingWind slash spec (life, sweep, ride)
	    tipNow  the blade's tip now, or nil once it is gone (riding)
	SwingSlash.animate(dt)   steps every slash out
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Layout = require(ReplicatedStorage.Shared.Tables.SlashFlipbook)
local Tuning = require(ReplicatedStorage.Shared.Tables.SwingWind)
local VfxArt = require(ReplicatedStorage.Shared.Tables.VfxArt)

local SwingSlash = {}

local CARD_THICKNESS = 0.05 -- studs: the invisible card the layers are on
local LAYERS = { "rim", "body", "core" } -- back to front
local MAX_RIDE = math.rad(70) -- how far round the head may follow the blade after the hit
-- A Texture on a Top face lays its sheet turned half round about the face's
-- normal (measured in Studio 2026-12-05: the head landed opposite the blade),
-- so the card is turned half round to put the cell's +x on the card's +X.
local FACE_TURN = CFrame.Angles(0, math.pi, 0)
-- The second card: the first turned over about its own Z (its length), which
-- mirrors the drawing left to right, undone by the mirrored frames (checked
-- from below in Studio: the same slash in the same place).
local TURN_OVER = CFrame.Angles(0, 0, math.pi)

type Card = { part: Part, textures: { Texture } }
type Slash = {
	frame: CFrame,
	offset: CFrame, -- the card's middle from the pivot, in the swing frame
	cellSize: Vector2, -- one cell of the sheet on the card (studs)
	front: Card,
	back: Card,
	life: number,
	sweep: number,
	ride: number,
	tipNow: (() -> Vector3?)?,
	riding: number, -- radians the head has followed the blade round
	age: number,
	shown: number, -- the frame on show
}

local slashes: { Slash } = {}

local function folder(): Folder
	local existing = Workspace:FindFirstChild("SwingSlashLocal")
	if existing and existing:IsA("Folder") then
		return existing
	end
	local f = Instance.new("Folder")
	f.Name = "SwingSlashLocal"
	f.Parent = Workspace
	return f
end

local function makeCard(size: Vector3, sheetStuds: number): Card
	local part = Instance.new("Part")
	part.Name = "SwingSlashCard"
	part.Size = size
	part.Transparency = 1 -- the Textures still draw
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	local textures = {}
	for i, layer in LAYERS do
		local t = Instance.new("Texture")
		t.Face = Enum.NormalId.Top
		t.Texture = VfxArt.slash[layer]
		t.Color3 = Tuning.SLASH_TINT[layer]
		t.Transparency = Tuning.LOOK.slash
		t.StudsPerTileU = sheetStuds
		t.StudsPerTileV = sheetStuds
		t.ZIndex = i
		t.Parent = part
		textures[i] = t
	end
	return { part = part, textures = textures }
end

-- Picks frame `index` (0-based) out of the sheet, from the mirrored half when `mirrored`.
local function showFrame(card: Card, index: number, cellSize: Vector2, mirrored: boolean)
	local col = index % Layout.grid + (if mirrored then Layout.mirrorColumn else 0)
	local row = index // Layout.grid
	for _, t in card.textures do
		t.OffsetStudsU = col * cellSize.X
		t.OffsetStudsV = row * cellSize.Y
	end
end

local function place(s: Slash, turn: number)
	local at = s.frame * CFrame.Angles(0, turn, 0) * s.offset * FACE_TURN
	s.front.part.CFrame = at
	s.back.part.CFrame = at * TURN_OVER
end

-- The swing frame tilted toward this player's camera about the line from the
-- pivot to the head, when the slash would be seen too nearly edge-on
-- (Tables.SwingWind.SLASH_FACE). Either side of the card may face the camera.
local function faceCamera(frame: CFrame): CFrame
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return frame
	end
	local axis = frame.LookVector -- pivot to head
	local normal = frame.UpVector
	local toCamera = (camera.CFrame.Position - frame.Position).Unit
	local across = toCamera - axis * axis:Dot(toCamera) -- the camera's direction seen round the axis
	local reach = across.Magnitude -- the most the card could ever face it
	if reach < 1e-3 then
		return frame -- looking straight down the axis: no tilt helps
	end
	local target = across / reach
	if normal:Dot(target) < 0 then
		target = -target
	end
	local want = Tuning.SLASH_FACE.facing
	if normal:Dot(toCamera) ^ 2 >= want * want then
		return frame
	end
	local now = math.acos(math.clamp(normal:Dot(target), -1, 1))
	local enough = math.acos(math.min(1, want / reach))
	local turn = math.min(now - enough, math.rad(Tuning.SLASH_FACE.tilt))
	if turn <= 0 then
		return frame
	end
	local sign = if axis:Cross(normal):Dot(target) >= 0 then 1 else -1
	return CFrame.new(frame.Position) * CFrame.fromAxisAngle(axis, sign * turn) * frame.Rotation
end

function SwingSlash.spawn(frame: CFrame, radius: number, spec, tipNow: (() -> Vector3?)?)
	frame = faceCamera(frame)
	local studsPerPx = radius / Layout.radius
	local cellSize = Layout.cell * studsPerPx
	local size = Vector3.new(cellSize.X, CARD_THICKNESS, cellSize.Y)
	local middle = Layout.cell / 2 - Layout.pivot
	local s: Slash = {
		frame = frame,
		offset = CFrame.new(middle.X * studsPerPx, 0, middle.Y * studsPerPx),
		cellSize = cellSize,
		front = makeCard(size, Layout.sheet * studsPerPx),
		back = makeCard(size, Layout.sheet * studsPerPx),
		life = spec.life,
		sweep = math.rad(spec.sweep),
		ride = spec.ride,
		tipNow = tipNow,
		riding = 0,
		age = 0,
		shown = 0,
	}
	showFrame(s.front, 0, cellSize, false)
	showFrame(s.back, 0, cellSize, true)
	place(s, 0)
	s.front.part.Parent = folder()
	s.back.part.Parent = folder()
	table.insert(slashes, s)
end

-- How far round the blade's tip has gone past the slash's head, along the swing (radians).
local function bladeAngle(s: Slash): number?
	local tip = s.tipNow and s.tipNow()
	if tip == nil then
		return nil
	end
	local rel = s.frame:PointToObjectSpace(tip)
	return math.atan2(-rel.X, -rel.Z)
end

function SwingSlash.animate(dt: number)
	for i = #slashes, 1, -1 do
		local s = slashes[i]
		s.age += dt
		local f = s.age / s.life
		if f >= 1 or s.front.part.Parent == nil then
			s.front.part:Destroy()
			s.back.part:Destroy()
			table.remove(slashes, i)
			continue
		end
		-- Riding: the head follows the blade on round the swing, never back.
		if s.age <= s.ride then
			local angle = bladeAngle(s)
			if angle then
				s.riding = math.clamp(angle, s.riding, MAX_RIDE)
			end
		end
		local eased = 1 - (1 - f) ^ 3
		place(s, s.riding + s.sweep * eased)
		local index = math.min(math.floor(f * Layout.frames), Layout.frames - 1)
		if index ~= s.shown then
			s.shown = index
			showFrame(s.front, index, s.cellSize, false)
			showFrame(s.back, index, s.cellSize, true)
		end
	end
end

return SwingSlash
