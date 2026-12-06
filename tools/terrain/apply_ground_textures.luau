--[[
	apply_ground_textures.luau: puts the plain painted ground on every terrain material the
	generator uses (Studio, Edit). User, 2026-12-05: Roblox's grounds "look too grainy"; Genshin's
	are "pretty simplistic". Textures: art/terrain/plain (tools/terrain/textures/textures.py).

	Each base material gets a MaterialVariant in MaterialService, set as its override, so every
	patch of that material on the map changes at once, with no repaint and no Expanded Terrain
	(whose custom materials no script can write). Roads ride on two built-in materials nothing else
	uses: territory.luau writes Pavement (dirt road) and Asphalt (hardpan across sand). A material whose
	top and side differ (grass over an earth bank, sandstone's flat top over its face) gets a
	TerrainDetail per face. Overrides apply to parts of the same material too.

	Safe to re-run: it replaces its own variants (tag PlainGround) every time.
]]

local CollectionService = game:GetService("CollectionService")
local MaterialService = game:GetService("MaterialService")

local TAG = "PlainGround"
local STUDS_PER_TILE = 96 -- textures.py PLAIN_STUDS_PER_TILE: big tiles, the soft shifts never visibly repeat
local TEXTURES = { -- Image asset ids of art/terrain/plain/<name>.png (uploaded 2026-12-06)
	sand = 127348845135684,
	ground = 78761842493733,
	earth_bank = 103146594169680,
	grass = 101368534908579,
	leafy_grass = 92153650161777,
	sandstone_top = 77001193080078,
	sandstone_side = 84448147258314,
	rock_top = 78523921953327, -- warm grey: the first light greys read as snow
	rock_side = 70504162127560,
	slate = 90656728903456,
	basalt = 138476416860639,
	salt = 93651751038235, -- warm beige: the first cream read as snow in Studio's daylight
	limestone = 84781819240341, -- warm buff: the cream bands read as snow
	mud = 95484646217111,
	dirt_road = 85865386191474,
	hardpan = 80663035202487, -- a road where it crosses sand
}
local SLOTS = { -- base material: top texture, side texture (textures.py TERRAIN_SLOTS)
	{ Enum.Material.Sand, "sand", "sand" },
	{ Enum.Material.Ground, "ground", "earth_bank" },
	{ Enum.Material.Grass, "grass", "earth_bank" },
	{ Enum.Material.LeafyGrass, "leafy_grass", "earth_bank" },
	{ Enum.Material.Sandstone, "sandstone_top", "sandstone_side" },
	{ Enum.Material.Rock, "rock_top", "rock_side" },
	{ Enum.Material.Slate, "slate", "slate" },
	{ Enum.Material.Basalt, "basalt", "basalt" },
	{ Enum.Material.Salt, "salt", "salt" },
	{ Enum.Material.Limestone, "limestone", "limestone" },
	{ Enum.Material.Mud, "mud", "mud" },
	-- roads: built-in materials no part in the place uses, so the override touches nothing else (2026-12-06)
	{ Enum.Material.Pavement, "dirt_road", "earth_bank" },
	{ Enum.Material.Asphalt, "hardpan", "earth_bank" },
}

local function image(name: string): Content
	local id = TEXTURES[name]
	assert(id, "no uploaded texture " .. name)
	return Content.fromAssetId(id)
end

local function faceDetail(face: Enum.TerrainFace, texture: string): TerrainDetail
	local detail = Instance.new("TerrainDetail")
	detail.Name = face.Name
	detail.Face = face
	detail.ColorMapContent = image(texture)
	detail.StudsPerTile = STUDS_PER_TILE
	detail.MaterialPattern = Enum.MaterialPattern.Organic -- breaks up the tiling on big open ground
	return detail
end

for _, old in CollectionService:GetTagged(TAG) do
	old:Destroy()
end
-- MaterialService.Use2022Materials should be on (legacy terrain materials with variants cost extra);
-- scripts can neither read nor write it, so check it in Properties
local report = {}
for _, slot in SLOTS do
	local material, top, side = slot[1], slot[2], slot[3]
	local variant = Instance.new("MaterialVariant")
	variant.Name = "Plain" .. material.Name
	variant.BaseMaterial = material
	variant.ColorMapContent = image(top)
	variant.StudsPerTile = STUDS_PER_TILE
	variant.MaterialPattern = Enum.MaterialPattern.Organic
	if side ~= top then
		faceDetail(Enum.TerrainFace.Top, top).Parent = variant
		faceDetail(Enum.TerrainFace.Side, side).Parent = variant
	end
	CollectionService:AddTag(variant, TAG)
	variant.Parent = MaterialService
	MaterialService:SetBaseMaterialOverride(material, variant.Name)
	-- the terrain tint multiplies onto the texture's own colour; territory.luau leaves this one alone
	workspace.Terrain:SetMaterialColor(material, Color3.new(1, 1, 1))
	table.insert(report, material.Name .. (if side ~= top then " (top + side)" else ""))
end
return "plain ground on: " .. table.concat(report, ", ")
