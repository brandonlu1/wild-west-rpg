--[[
	ArtService (server)
	Loads the effect meshes (Shared.Tables.VfxArt.MODELS) and the monster
	meshes (Shared.Tables.MonsterArt) and the horse and caravan meshes
	(Shared.Tables.MountArt) and the worn gear (Shared.Tables.GearArt) and
	the townsfolk's pieces (Shared.Tables.NpcArt) once as the server
	starts and puts them where every device can clone them:
	ReplicatedStorage.Art.<key>, a Folder of anchored, untouchable MeshParts,
	each named as it was in Blender.

	Why loaded and not kept in the place: Rojo is one-way and the place file
	isn't in the repo, so art that lives only in Studio would be lost or
	overwritten. A Model asset (owner account) plus this loader keeps
	everything reproducible from the files. InsertService:LoadAsset only
	works on the server, for assets the game's owner owns.

	Devices that need a model look for it with FindFirstChild and draw
	without it until it arrives (it takes a moment after the server starts).

	Architecture: Underneath everything.
	Flow: reads VfxArt; writes ReplicatedStorage.Art
]]

local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GearArt = require(ReplicatedStorage.Shared.Tables.GearArt)
local MonsterArt = require(ReplicatedStorage.Shared.Tables.MonsterArt)
local MountArt = require(ReplicatedStorage.Shared.Tables.MountArt)
local NpcArt = require(ReplicatedStorage.Shared.Tables.NpcArt)
local VfxArt = require(ReplicatedStorage.Shared.Tables.VfxArt)

local ArtService = {}

ArtService.Needs = {}

local TRIES = 3

-- Every MeshPart in the asset, flattened into one Folder and made inert.
-- A skinned mesh's bones come on a separate part (the importer's RootPart),
-- so any part holding Bones is kept too. Joints go: the game places every
-- piece itself.
local function unpack(asset: Instance, name: string): Folder
	local folder = Instance.new("Folder")
	folder.Name = name
	for _, d in asset:GetDescendants() do
		if d:IsA("JointInstance") then
			d:Destroy()
		end
	end
	for _, d in asset:GetDescendants() do
		if d:IsA("MeshPart") or (d:IsA("BasePart") and d:FindFirstChildWhichIsA("Bone") ~= nil) then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
			d.Massless = true
			d.Parent = folder
		end
	end
	return folder
end

local function load(art: Folder, key: string, id: number)
	for attempt = 1, TRIES do
		local ok, result = pcall(InsertService.LoadAsset, InsertService, id)
		if ok then
			unpack(result, key).Parent = art
			result:Destroy()
			return
		end
		warn(`[ArtService] {key} ({id}) didn't load, try {attempt}/{TRIES}: {result}`)
		task.wait(2 * attempt)
	end
end

function ArtService.init(_registry) end

function ArtService.start()
	local art = ReplicatedStorage:FindFirstChild("Art") or Instance.new("Folder")
	art.Name = "Art"
	art.Parent = ReplicatedStorage
	for key, id in VfxArt.MODELS do
		task.spawn(load, art, key, id)
	end
	for key, id in MonsterArt do
		task.spawn(load, art, key, id)
	end
	for key, id in MountArt do
		task.spawn(load, art, key, id)
	end
	for key, id in GearArt do
		task.spawn(load, art, key, id)
	end
	for key, id in NpcArt do
		task.spawn(load, art, key, id)
	end
end

return ArtService
