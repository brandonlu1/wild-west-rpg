--!strict
--[[
	Ammo: the "5 / 6" counter, right of the hotbar (under the tracked quest
	on phones), as drawn on the HUD plan canvas (2026-12-03). It shows while
	a gun is out (the pistols or the long gun): the rounds in its magazine
	and how many it holds, read from the simulation's own count on this
	device (Movement.Gun.loaded, LongGun.loaded), so a shot shows at once.
	Reserve ammo never runs out (design doc p5), so there is no spare count.

	Tapping or clicking it reloads early: the plate is a button, the Reload
	input's AmmoCounter button (Movement.Inputs, Config.Input.ammoTap), so
	it reaches the simulation like R does.

	A private part of Hud.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Movement = require(ReplicatedStorage.Shared.Movement)
local Kit = require(script.Parent.Kit)

local C, F = Kit.C, Kit.F

local INPUT_WAIT = 30 -- seconds to wait for the server to build the player's inputs

export type Ammo = {
	root: GuiObject,
	update: (character: Model?, now: number) -> (), -- now: time(), as the simulation's
}

local Ammo = {}

-- The magazine of the gun in the hands: rounds loaded and how many it holds.
local function magazineOf(character: Model): (number?, number?)
	if Movement.Equip.isArmed(character) then
		local holds = Movement.Gun.of(character).holds
		return Movement.Magazine.loaded(character, Movement.Magazine.PISTOL, holds), holds
	end
	local long = Movement.LongGun.of(character)
	if long and character:GetAttribute("LongOut") == true then
		return Movement.Magazine.loaded(character, Movement.Magazine.LONG, long.holds), long.holds
	end
	return nil, nil
end

function Ammo.build(parent: Instance): Ammo
	local root, body = Kit.plate(parent, "Ammo", "hudPlate", 0, true, 124)
	root.Visible = false
	Kit.pad(body, 10, 6)
	Kit.list(body, false, 2)

	local count = Kit.frame(body, "Count", 1)
	Kit.list(count, true, 4, nil, Enum.VerticalAlignment.Bottom)
	local loaded = Kit.label(count, "Loaded", F.number, 28, C.sun, 1)
	local holds = Kit.label(count, "Holds", F.number, 16, C.textOnInk, 2)

	local hint = Kit.label(body, "Hint", F.body, 12, C.textOnInk, 2)
	hint.TextTransparency = 0.25
	hint.Text = if UserInputService.KeyboardEnabled then "R to reload" else ""
	hint.Visible = UserInputService.KeyboardEnabled

	task.spawn(function()
		local action = Movement.Inputs.waitFor(Players.LocalPlayer, "Reload", INPUT_WAIT)
		local binding = action and action:FindFirstChild(Movement.Config.Input.ammoTap)
		if binding == nil or not binding:IsA("InputBinding") then
			warn(`[Hud.Ammo] no Reload input binding '{Movement.Config.Input.ammoTap}' (Config.Input); the counter can't reload`)
			return
		end
		binding.UIButton = root :: TextButton
	end)

	local shownLoaded, shownHolds = -1, -1
	local ammo = { root = root }

	function ammo.update(character: Model?, _now: number)
		local rounds, size = nil, nil
		if character then
			rounds, size = magazineOf(character)
		end
		root.Visible = rounds ~= nil
		if rounds == nil or size == nil or (rounds == shownLoaded and size == shownHolds) then
			return
		end
		shownLoaded, shownHolds = rounds, size
		loaded.Text = tostring(math.floor(rounds))
		holds.Text = `/ {math.floor(size)}`
	end

	return ammo :: any
end

return Ammo
