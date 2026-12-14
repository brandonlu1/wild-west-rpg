--[[
	WindController.Pieces: the wind's mesh pieces (VfxArt.MODELS.swingWind,
	built by tools/vfx/swing_wind.py, boxes in Shared.Tables.SwingWindMesh),
	spawned, moved and cut away. Shared by every client effect that throws
	air with meshes: the swings (TestKitController.SwingWind). RollWind uses
	only its folder (rays skip the pieces).

	A piece grows from k0 to k1 (fast, then settling), turns about its own Y
	by `spin` radians a second plus `sweep` eased in (fast, then slowing),
	holds its look until Tables.SwingWind.CUT of its life and is then cut
	away; `pinch` also flattens it (Y) as it goes. `follow` moves its origin
	each frame while it returns a CFrame (a body it wraps); once it returns
	nil the piece stays where it was left.

	Pieces drives itself: it steps on RenderStepped while any piece is out.
	Everything here is this client's own. Until ArtService has loaded the
	meshes (ReplicatedStorage.Art.swingWind) a spawn draws nothing.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Controllers = script.Parent.Parent
local LegendFx = require(Controllers.BrandController.LegendFx)
local SwingWindMesh = require(ReplicatedStorage.Shared.Tables.SwingWindMesh)
local Tuning = require(ReplicatedStorage.Shared.Tables.SwingWind)

local Pieces = {}

local ART = "swingWind" -- ReplicatedStorage.Art folder (VfxArt.MODELS key)
local FOLDER = "SwingWindLocal"

export type Options = {
	colour: Color3,
	material: Enum.Material?, -- Tables.SwingWind.MATERIAL.wind (Neon) unless given
	look: number, -- transparency it starts at
	delay: number?, -- seconds before it shows
	spin: number?, -- radians a second about its own Y
	sweep: number?, -- radians about its own Y, eased in over its life
	pinch: boolean?,
	follow: (() -> CFrame?)?,
}

type Piece = {
	part: BasePart,
	name: string,
	origin: CFrame,
	k0: Vector3,
	k1: Vector3,
	life: number,
	delay: number,
	age: number,
	spin: number,
	sweep: number,
	look: number,
	pinch: boolean,
	follow: (() -> CFrame?)?,
}

local pieces: { Piece } = {}
local stepping: RBXScriptConnection? = nil

function Pieces.folder(): Folder
	local existing = Workspace:FindFirstChild(FOLDER)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local f = Instance.new("Folder")
	f.Name = FOLDER
	f.Parent = Workspace
	return f
end

-- Sizes and places a piece's part: its origin, scaled k (a Vector3 for a stretch).
function Pieces.place(part: BasePart, name: string, origin: CFrame, k: Vector3)
	local box = SwingWindMesh[name]
	part.Size = box.size * k
	part.CFrame = origin * CFrame.new(box.middle * k)
end

local function step(dt: number)
	for i = #pieces, 1, -1 do
		local p = pieces[i]
		p.age += dt
		local live = p.age - p.delay
		if p.follow then
			local at = p.follow()
			if at then
				p.origin = at
			else
				p.follow = nil
			end
		end
		if live < 0 then
			continue
		end
		local f = live / p.life
		if f >= 1 or p.part.Parent == nil then
			p.part:Destroy()
			table.remove(pieces, i)
			continue
		end
		local eased = 1 - (1 - f) ^ 3
		local k = p.k0:Lerp(p.k1, eased)
		local cut = if f > Tuning.CUT then (f - Tuning.CUT) / (1 - Tuning.CUT) else 0
		if p.pinch then
			k = Vector3.new(k.X, k.Y * (1 - cut), k.Z)
		end
		p.part.Transparency = p.look + (1 - p.look) * cut
		local turn = p.spin * live + p.sweep * eased
		Pieces.place(p.part, p.name, p.origin * CFrame.Angles(0, turn, 0), k)
	end
	if #pieces == 0 and stepping then
		stepping:Disconnect()
		stepping = nil
	end
end

-- A piece out for `life` seconds; nothing if the meshes haven't loaded.
function Pieces.spawn(name: string, origin: CFrame, k0: Vector3, k1: Vector3, life: number, o: Options)
	local part = LegendFx.mesh(ART, name)
	if part == nil then
		return
	end
	local delay = o.delay or 0
	part.Material = o.material or Tuning.MATERIAL.wind
	part.Color = o.colour
	part.Transparency = if delay > 0 then 1 else o.look
	Pieces.place(part, name, origin, k0)
	part.Parent = Pieces.folder()
	table.insert(pieces, {
		part = part,
		name = name,
		origin = origin,
		k0 = k0,
		k1 = k1,
		life = life,
		delay = delay,
		age = 0,
		spin = o.spin or 0,
		sweep = o.sweep or 0,
		look = o.look,
		pinch = o.pinch == true,
		follow = o.follow,
	})
	if stepping == nil then
		stepping = RunService.RenderStepped:Connect(step)
	end
end

return Pieces
