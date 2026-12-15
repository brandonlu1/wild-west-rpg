--!strict
--[[
	Townsfolk (server): puts the town NPCs where Shared.Tables.TownsfolkSpots
	says: the shopkeepers in their Dustwater shops, a few locals on Main
	Street, and every one of them in the gallery at the "Townsfolk" demo
	station (key \, Shared.Tables.DemoStations). User, 2026-12-05: "build in
	studio".

	Each is built on the server by Shared.Avatar.NpcBody (like the Judge), so
	every player sees the same townsfolk, and streams in whole near a player
	(ModelStreamingMode Atomic). They stand still and breathe (the R6 idle).
	The art (ReplicatedStorage.Art.npcs, loaded by ArtService) can arrive after
	they go up: they are built bare and dressed when it is in.

	Flow: TownsfolkSpots + Tables.Townsfolk -> NpcBody -> Workspace.Townsfolk
	(each model tagged "Townsfolk", attributes Npc = its key, Where = "shop",
	"street" or "gallery").
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local DemoStations = require(ReplicatedStorage.Shared.Tables.DemoStations)
local GroundRay = require(ReplicatedStorage.Shared.Util.GroundRay)
local NpcBody = require(ReplicatedStorage.Shared.Avatar.NpcBody)
local TownNpc = require(ReplicatedStorage.Shared.Avatar.TownNpc)
local TownGrid = require(ReplicatedStorage.Shared.Tables.TownGrid)
local TownsfolkLooks = require(ReplicatedStorage.Shared.Tables.Townsfolk)
local TownsfolkSpots = require(ReplicatedStorage.Shared.Tables.TownsfolkSpots)

local Townsfolk = {}
Townsfolk.Needs = { "DemoArena" }

local TAG = TownNpc.TAG
local GALLERY_STATION = "Townsfolk"
local IDLE = "rbxassetid://180435571" -- Roblox's R6 idle (the classic Animate script's)
local ART_WAIT = 120 -- seconds to wait for the art before leaving them bare
local GROUND_FROM = 1 -- the ground ray starts 6 studs above this: under the porch awnings
local GROUND_REACH = 40

local services
local folder: Folder
local ground: GroundRay.GroundRay
local built: { { model: Model, key: string } } = {}
local idleAnimation = Instance.new("Animation")
idleAnimation.AnimationId = IDLE

local function breathe(model: Model)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if animator == nil then
		return
	end
	local ok, track = pcall(function()
		return (animator :: Animator):LoadAnimation(idleAnimation)
	end)
	if not ok then
		warn(`[Townsfolk] {model.Name}: the idle didn't load: {track}`)
		return
	end
	track.Looped = true
	track:Play(0.1, 1, 0.85 + 0.3 * math.random()) -- not all breathing in step
end

-- `counter`: the attributes naming the counter they keep (TownNpc.VENDOR or TICKETS), if any.
local function place(key: string, feet: CFrame, where: string, counter: { [string]: string }?)
	if TownsfolkLooks.looks[key] == nil then
		warn(`[Townsfolk] no townsperson {key} ({where})`)
		return
	end
	local ok, model = pcall(NpcBody.build, key, feet)
	if not ok then
		warn(`[Townsfolk] {key} didn't build: {model}`)
		return
	end
	model:SetAttribute("Npc", key)
	model:SetAttribute("Where", where)
	for name, value in counter or {} do
		model:SetAttribute(name, value)
	end
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	CollectionService:AddTag(model, TAG)
	model.Parent = folder
	breathe(model)
	table.insert(built, { model = model, key = key })
end

-- Facing a point at the same height (only the direction on the ground counts).
local function facing(at: Vector3, face: Vector3): CFrame
	local flat = Vector3.new(face.X, at.Y, face.Z)
	if (flat - at).Magnitude < 0.01 then
		return CFrame.new(at)
	end
	return CFrame.lookAt(at, flat)
end

local function inShops()
	for _, spot in TownsfolkSpots.INSIDE do
		local ok, at = pcall(TownGrid.tileCentre, spot.building, spot.floor, spot.col, spot.row)
		if not ok then
			warn(`[Townsfolk] {spot.npc}: no tile {spot.building} {spot.floor} {spot.col},{spot.row}`)
			continue
		end
		local front = TownGrid.tileCentre(spot.building, spot.floor, spot.col, 0)
		local counter = if spot.vendor then { [TownNpc.VENDOR] = spot.vendor } else nil
		place(spot.npc, facing(at, if spot.row > 0 then front else at), "shop", counter)
	end
end

local function onStreet()
	for _, spot in TownsfolkSpots.OUTSIDE do
		local point = Vector3.new(spot.at.X, GROUND_FROM, spot.at.Z)
		local at = Vector3.new(spot.at.X, ground:y(point, GROUND_REACH), spot.at.Z)
		local counter = if spot.tickets then { [TownNpc.TICKETS] = spot.tickets } else nil
		place(spot.npc, facing(at, spot.face), "street", counter)
	end
end

-- Every townsperson in rows, facing where the demo station stands you.
local function gallery()
	local index = nil
	for i, station in DemoStations do
		if station.name == GALLERY_STATION then
			index = i
		end
	end
	if index == nil then
		warn(`[Townsfolk] no {GALLERY_STATION} demo station: no gallery`)
		return
	end
	local stand, middle = services.DemoArena.spot(index)
	local toward = Vector3.new(stand.X - middle.X, 0, stand.Z - middle.Z)
	toward = if toward.Magnitude > 0.01 then toward.Unit else Vector3.new(0, 0, -1)
	local across = toward:Cross(Vector3.yAxis)
	local spec = TownsfolkSpots.GALLERY
	local order = TownsfolkLooks.ORDER
	local rows = math.ceil(#order / spec.perRow)
	for i, key in order do
		local col = (i - 1) % spec.perRow
		local row = (i - 1) // spec.perRow
		local inRow = math.min(spec.perRow, #order - row * spec.perRow)
		local stagger = (row % 2) * 0.5
		local spot = middle
			+ across * ((col - (inRow - 1) / 2 + stagger) * spec.across)
			- toward * ((row - (rows - 1) / 2) * spec.between)
		local at = Vector3.new(spot.X, ground:y(Vector3.new(spot.X, middle.Y + GROUND_FROM, spot.Z), GROUND_REACH), spot.Z)
		place(key, facing(at, at + toward), "gallery")
	end
end

function Townsfolk.init(registry)
	services = registry
end

function Townsfolk.start()
	folder = Instance.new("Folder")
	folder.Name = "Townsfolk"
	folder.Parent = Workspace
	ground = GroundRay.new(folder)
	inShops()
	onStreet()
	gallery()
	if NpcBody.loaded() then
		return
	end
	if not NpcBody.ready(ART_WAIT) then
		warn("[Townsfolk] the townsfolk art (Art.npcs) never loaded: they stay bare")
		return
	end
	for _, npc in built do
		if npc.model.Parent then
			NpcBody.dress(npc.model, npc.key)
		end
	end
end

return Townsfolk
