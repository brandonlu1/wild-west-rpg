--[[
	BrandController (client)
	The look of a Brand, the ultimate (Shared.Tables.Brands), and its slot on
	the hotbar. Whether and when a Brand goes off is decided in
	Shared.Movement.Brand inside the simulation; who it hits is decided on the
	server (BrandService). This only draws, for every player's character and
	for every NPC that can use one (models the server tags Brands.USER_TAG:
	the gunslingers).

	Architecture: A shot is fired.
	Network: listens to Results ("brandShot")

	  Spray    while any character is in its Brand's spin, each shot leaves the
	           pistol whose turn it is (right first), level and straight out
	           from the body: a tracer out to the Brand's radius and a muzzle
	           flash. Worked out here from the character's attributes, the
	           same arithmetic the server uses, so nothing is sent for it.
	  Tracers  Results "brandShot" lists the targets a shot really reached;
	           a tracer goes from that pistol to each.
	  Art      the wind, dust, ring and light around the character: the
	           DustDevilArt module inside this one. Deadeye's rifle, charge
	           sigil and beam: DeadeyeArt (no spray: it fires no pistols).
	           Hailstorm's gatling, upward spray, rain and warning ring:
	           HailstormArt (no pistol spray either). The 2026-12-01
	           Legendaries: GhostTrainArt, RoundupArt, DeadMansHandArt
	           (it also takes Results "brandMarks") and SheriffStarArt,
	           built from LegendFx's flipbook puffs, bursts and rings.
	           The 2026-12-02 ones: FlashDrawArt, GunKataArt (Results
	           "brandKata"), IronDeputyArt (Results "brandTurret") and
	           PowderKegArt. Then CurtainCallArt (Results "brandSnipe") and
	           CollateralDamageArt (Results "brandSlug"). The anime-styles
	           set draws with StyleKit (sunset, ink, neon, manga looks):
	           HighNoonArt ("brandDuel"), InkBrandArt ("brandInk"),
	           RicochetArt ("brandRicochet"), LightsOutArt ("brandLightsOut").
	           The ranged Wild West set draws with StyleKit's Omen, Forge,
	           Boomtown and Morse looks: BuzzardCircleArt ("brandBuzzard"),
	           HotIronArt, BlackGoldArt, TelegraphLineArt ("brandTelegraph").
	  Slot     "Q <BRAND NAME>" beside the pistol slot: gold while the Brand
	           is under way, dark with the seconds left while it cools down.
	           On phones (and with a mouse) tapping it is the Brand input,
	           through its Touch binding.

	Art direction for Brands (user, 2026-11-30): flat anime colours, light
	that cuts off instead of fading, and everything kept moving. The tracers
	here are the flat kind (solid bands, no see-through tail), and the shots
	carry no blink of light: at ten a second that would be a strobe.

	Your own FOV punch at lift-off is with the other camera punches, in
	MovementController.

	To build:
	  [ ] Each Brand's own colour and burning sigil; a one-second camera shot for Legendaries (Anime look page)
	  [ ] Sounds
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Brands = require(ReplicatedStorage.Shared.Tables.Brands)
local Movement = require(ReplicatedStorage.Shared.Movement)
local Net = require(ReplicatedStorage.Shared.Net)
local DeadeyeArt = require(script.DeadeyeArt)
local DustDevilArt = require(script.DustDevilArt)
local HailstormArt = require(script.HailstormArt)
-- The 2026-12-01 Legendaries (each draws only its own kind of Brand).
local DeadMansHandArt = require(script.DeadMansHandArt)
local GhostTrainArt = require(script.GhostTrainArt)
local RoundupArt = require(script.RoundupArt)
local SheriffStarArt = require(script.SheriffStarArt)
-- The 2026-12-02 Legendaries.
local FlashDrawArt = require(script.FlashDrawArt)
local GunKataArt = require(script.GunKataArt)
local IronDeputyArt = require(script.IronDeputyArt)
local PowderKegArt = require(script.PowderKegArt)
local CurtainCallArt = require(script.CurtainCallArt)
local CollateralDamageArt = require(script.CollateralDamageArt)
-- The anime-styles set, drawn with StyleKit.
local StyleKit = require(script.StyleKit)
local HighNoonArt = require(script.HighNoonArt)
local InkBrandArt = require(script.InkBrandArt)
local RicochetArt = require(script.RicochetArt)
local LightsOutArt = require(script.LightsOutArt)
local BuzzardCircleArt = require(script.BuzzardCircleArt)
local HotIronArt = require(script.HotIronArt)
local BlackGoldArt = require(script.BlackGoldArt)
local TelegraphLineArt = require(script.TelegraphLineArt)

local BrandController = {}

BrandController.Needs = { "EffectsHud" }

local Config = Movement.Config
local Look = Config.BrandLook
local localPlayer = Players.LocalPlayer

-- The tip of a pistol's barrel in grip space (GunProp.build).
local BARREL_TIP = CFrame.new(0, 0.33, -1.3)
local LATE = 0.15 -- a shot noticed later than this (a character just streamed in) isn't drawn
local MOST_TRACERS = 6 -- tracers to targets drawn for one shot
local LEVEL_DIP = -0.12 -- the spray tips this far below level (it is fired from the air)

local controllers -- every other controller, by name (set in init)
-- One per character: the use being drawn, and how many of its shots are done.
local uses: { [Model]: { started: number, drawn: number } } = setmetatable({}, { __mode = "k" }) :: any

local slot: any = nil -- the Brand's slot in Hud's hotbar (Ui.Surfaces.slot)

function BrandController.init(registry)
	controllers = registry
end

-- The pistol that fires shot number `shot` (1 is the first): right, left, right...
local function pistol(character: Model, shot: number): BasePart?
	local prop = character:FindFirstChild(if shot % 2 == 1 then "GunProp" else "GunPropLeft")
	if prop and prop:IsA("Model") then
		return prop.PrimaryPart
	end
	return nil
end

-- One shot of the spray: from the barrel's tip, as far as the Brand reaches.
-- It flies level, the way the barrel points across the ground (the pistol
-- itself is kicking up with the recoil, and a spray into the sky reads wrong).
local function spray(character: Model, shot: number, reach: number)
	local handle = pistol(character, shot)
	if handle == nil then
		return
	end
	local muzzle = (handle.CFrame * BARREL_TIP).Position
	local barrel = handle.CFrame.LookVector
	local level = Vector3.new(barrel.X, 0, barrel.Z)
	if level.Magnitude < 0.2 then
		return -- pointing straight up or down (the clip hasn't come in yet)
	end
	local along = (level.Unit + Vector3.new(0, LEVEL_DIP, 0)).Unit
	controllers.EffectsHud.bullet(muzzle, along * Look.tracerSpeed, 0, reach / Look.tracerSpeed, character, nil, true)
	controllers.EffectsHud.muzzleFlash(muzzle, along, handle, false)
end

-- Everyone who can use a Brand right now: each player's character, and each
-- NPC model the server has tagged (Brands.USER_TAG). `owner` is where its
-- "Power" attribute lives: the Player, or the NPC's model.
local function brandUsers(): { DustDevilArt.User }
	local list: { DustDevilArt.User } = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(list, { character = player.Character, owner = player })
		end
	end
	for _, model in CollectionService:GetTagged(Brands.USER_TAG) do
		if model:IsA("Model") and model:IsDescendantOf(Workspace) then
			table.insert(list, { character = model, owner = model })
		end
	end
	return list
end

local function drawSprays(users: { DustDevilArt.User })
	local now = time()
	for _, user in users do
		local character = user.character
		local brand = Movement.Brand.of(character)
		local started = Movement.Brand.startedAt(character)
		if brand == nil or started == nil or brand.kind ~= "spin" then
			continue
		end
		local use = uses[character]
		if use == nil or use.started ~= started then
			use = { started = started, drawn = 0 }
			uses[character] = use
		end
		local total = Brands.shots(brand)
		if use.drawn >= total then
			continue
		end
		local spinning = now - started - brand.riseSeconds
		local due = if spinning < 0 then 0 else math.min(total, math.floor(spinning / brand.shotEvery) + 1)
		local reach = Brands.scaled(brand, user.owner:GetAttribute("Power")).radius
		while use.drawn < due do
			use.drawn += 1
			local firedAt = started + brand.riseSeconds + (use.drawn - 1) * brand.shotEvery
			if now - firedAt < LATE then
				spray(character, use.drawn, reach)
			end
		end
	end
end

local function onResult(result: any)
	if typeof(result) == "table" and result.kind == "brandMarks" then
		DeadMansHandArt.onMarks(result)
		return
	elseif typeof(result) == "table" and result.kind == "brandKata" then
		GunKataArt.onKata(result)
		return
	elseif typeof(result) == "table" and result.kind == "brandTurret" then
		IronDeputyArt.onShot(result)
		return
	elseif typeof(result) == "table" and result.kind == "brandSnipe" then
		CurtainCallArt.onSnipe(result)
		return
	elseif typeof(result) == "table" and result.kind == "brandSlug" then
		CollateralDamageArt.onSlug(result)
		return
	elseif typeof(result) == "table" and result.kind == "brandDuel" then
		HighNoonArt.onDuel(result)
		return
	elseif typeof(result) == "table" and result.kind == "brandInk" then
		InkBrandArt.onInk(result)
		return
	elseif typeof(result) == "table" and result.kind == "brandRicochet" then
		RicochetArt.onRun(result)
		return
	elseif typeof(result) == "table" and result.kind == "brandLightsOut" then
		LightsOutArt.onBlast(result)
		return
	elseif typeof(result) == "table" and result.kind == "brandBuzzard" then
		BuzzardCircleArt.onDive(result)
		return
	elseif typeof(result) == "table" and result.kind == "brandTelegraph" then
		TelegraphLineArt.onPulse(result)
		return
	end
	if typeof(result) ~= "table" or result.kind ~= "brandShot" then
		return
	end
	-- A player's names the player; an NPC's sends its model.
	local shooter = if typeof(result.shooter) == "number" then Players:GetPlayerByUserId(result.shooter) else nil
	local character = shooter and shooter.Character
	if character == nil and typeof(result.model) == "Instance" and result.model:IsA("Model") then
		character = result.model
	end
	if character == nil or typeof(result.targets) ~= "table" or typeof(result.shot) ~= "number" then
		return
	end
	local handle = pistol(character, result.shot)
	if handle == nil then
		return
	end
	local muzzle = (handle.CFrame * BARREL_TIP).Position
	for index, point in result.targets do
		if index > MOST_TRACERS then
			break
		end
		if typeof(point) == "Vector3" then
			local away = point - muzzle
			if away.Magnitude > 1 then
				local velocity = away.Unit * Look.tracerSpeed
				controllers.EffectsHud.bullet(muzzle, velocity, 0, away.Magnitude / Look.tracerSpeed, character, nil, true)
			end
		end
	end
end

-- The hotbar slot ------------------------------------------------------------

-- Hud's hotbar, after the pistols: the Brand's icon and name, its rarity
-- band, lit while it runs, the cooldown draining. Its look is Ui.Skin's.
local function makeSlot()
	-- After the loadout's four (1 pistol, 2 long gun, 3 blade, 4 throwable).
	slot = controllers.Hud.slot("Brand", { name = "Brand", key = "Q", order = 5, action = "Brand" })
	slot.setVisible(false)
end

local function updateSlot()
	if slot == nil then
		return
	end
	local character = localPlayer.Character
	local brand = character and Movement.Brand.of(character)
	if character == nil or brand == nil then
		slot.setVisible(false)
		return
	end
	slot.setVisible(true)
	slot.setName(brand.name)
	slot.setIcon(brand.name) -- Ui.Skin.icons by Brand name; initials until it has a row
	slot.setRarity(brand.rarity)

	local now = time()
	local active = Movement.Brand.isActive(character, now)
	local left = if active then 0 else Movement.Brand.cooldownLeft(character, now)
	slot.setLit(active)
	slot.setCooldown(left, brand.cooldown)
end

function BrandController.start()
	HailstormArt.setEffects(controllers.EffectsHud)
	task.spawn(makeSlot)
	Net.listen("Results", onResult)
	RunService.RenderStepped:Connect(function(dt)
		local users = brandUsers()
		drawSprays(users)
		-- EffectsHud makes Workspace.Effects as it starts; until then, the workspace.
		DustDevilArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		DeadeyeArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		HailstormArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		GhostTrainArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		RoundupArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		DeadMansHandArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		SheriffStarArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		FlashDrawArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		GunKataArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		IronDeputyArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		PowderKegArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		CurtainCallArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		CollateralDamageArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		HighNoonArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		InkBrandArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		RicochetArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		LightsOutArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		BuzzardCircleArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		HotIronArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		BlackGoldArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		TelegraphLineArt.update(dt, time(), controllers.EffectsHud.folder() or Workspace, users)
		StyleKit.update(dt)
		updateSlot()
	end)
end

return BrandController
