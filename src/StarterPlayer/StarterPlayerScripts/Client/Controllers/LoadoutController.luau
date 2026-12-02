--[[
	LoadoutController (client)
	Bare hands or pistols, the hotbar way Roblox anime RPGs do it. Whether a
	character is armed is decided in Shared.Movement (Equip) inside the
	simulation; this only draws it.

	  Hotbar  the PISTOLS slot in Hud's hotbar (key 1), lit while the pistols
	          are out. On phones (and with a mouse) tapping it is the Equip
	          input, through its Touch binding. Its look is Ui.Skin's.
	  Props   every character's pistols show in the hands or in the hip
	          holsters (GunProp.show), switching when the hands reach the grips
	          in the draw and holster clips.

	To build:
	  [ ] More slots as the Gear system adds weapons (Tables.Guns, Inventory)
	  [ ] A bare-hands moveset (punches) for slot 0
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Movement = require(ReplicatedStorage.Shared.Movement)

local LoadoutController = {}

local localPlayer = Players.LocalPlayer

local controllers -- every other controller, by name (set in init)
local slot: any = nil -- the PISTOLS slot in Hud's hotbar

local function makeHotbar()
	local name = if Movement.Config.Equip.pistols == 2 then "Pistols" else "Pistol"
	slot = controllers.Hud.slot("Pistols", { name = name, icon = "pistols", key = "1", order = 1, action = "Equip" })
end

local function update()
	local now = time()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character then
			-- A Brand under way decides the hands (Movement.Brand.hands): Dust
			-- Devil has both pistols out, drawn or not; Ghost Train and Dead
			-- Man's Hand the right one for their shots; the rest holster them,
			-- the hands are on the rifle, gatling, lasso, cards or star.
			local hands = Movement.Brand.hands(character, now)
			if hands == nil then
				Movement.GunProp.show(character, Movement.Equip.gunsInHands(character, now), false)
			else
				Movement.GunProp.show(character, hands ~= "none", hands == "both")
			end
		end
	end

	local character = localPlayer.Character
	if slot then
		slot.setLit(character ~= nil and Movement.Equip.isArmed(character))
	end
end

function LoadoutController.init(registry)
	controllers = registry
end

function LoadoutController.start()
	makeHotbar()
	RunService.RenderStepped:Connect(update)
end

return LoadoutController
