--[[
	LoadoutController (client)
	Bare hands, the pistols or the long gun, the hotbar way Roblox anime RPGs
	do it. What is out is decided in Shared.Movement (Equip, LongGun) inside
	the simulation; this only draws it.

	  Hotbar  the loadout's slots in Hud's hotbar (the Inventory's order:
	          sidearm, long gun, blade, throwable):
	            1  PISTOL   the sidearm, lit while the pistols are out
	            2  the long gun's name (TRAILBOSS REPEATER, MESSENGER GUN),
	               lit while it is out; hidden while none is carried
	          3 and 4 are left for the blade and the throwable. On phones
	          (and with a mouse) tapping a slot is its input (Equip,
	          EquipLong), through the input's Touch binding. Their look is
	          Ui.Skin's.
	  Props   every character's pistols show in the hands or in the hip
	          holsters (GunProp.show), switching when the hands reach the grips
	          in the draw and holster clips; its long gun on the back or in
	          the hands (LongGunProp.update), moving when its clips say.

	To build:
	  [ ] Blade and throwable slots (3, 4) once they have moves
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
local longSlot: any = nil -- the long gun's slot (key 2)
local longShown: string? = "" -- the gun the long slot last showed ("" before the first frame)

local function makeHotbar()
	local name = if Movement.Config.Equip.pistols == 2 then "Pistols" else "Pistol"
	slot = controllers.Hud.slot("Pistols", { name = name, icon = "pistols", key = "1", order = 1, action = "Equip" })
	longSlot = controllers.Hud.slot("LongGun", { name = "Long gun", icon = "rifle", key = "2", order = 2, action = "EquipLong" })
end

local function update()
	local now = time()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character then
			-- A Brand under way decides the hands (Movement.Brand.hands): Dust
			-- Devil has both pistols out, drawn or not; Ghost Train and Dead
			-- Man's Hand the right one for their shots; the rest holster them,
			-- the hands are on the rifle, gatling, lasso, cards or star. The
			-- long gun goes onto the back for all of them.
			local hands = Movement.Brand.hands(character, now)
			if hands == nil then
				Movement.GunProp.show(character, Movement.Equip.gunsInHands(character, now), false)
			else
				Movement.GunProp.show(character, hands ~= "none", hands == "both")
			end
			Movement.LongGunProp.update(character, now, hands ~= nil)
		end
	end
	Movement.LongGunProp.sweep()

	local character = localPlayer.Character
	if slot then
		slot.setLit(character ~= nil and Movement.Equip.isArmed(character))
	end
	if longSlot then
		local spec = character and Movement.LongGun.of(character)
		local key = spec and spec.key
		if key ~= longShown then
			longShown = key
			longSlot.setVisible(spec ~= nil)
			if spec then
				longSlot.setName(spec.gun.name)
				longSlot.setIcon(spec.gun.icon or spec.prop)
			end
		end
		longSlot.setLit(character ~= nil and Movement.LongGun.isOut(character))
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
