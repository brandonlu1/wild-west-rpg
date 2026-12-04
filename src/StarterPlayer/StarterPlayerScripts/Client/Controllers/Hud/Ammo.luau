--!strict
--[[
	Ammo: the "5 / 6" counter, right of the hotbar (under the tracked quest
	on phones), as drawn on the HUD plan canvas (2026-12-03). It shows while
	a gun is out (the pistols or the long gun) and the server has sent
	"Ammo" { loaded, holds }. Guns don't count ammo yet (Movement.Gun), so
	until a backend sends it this is the sample in Studio and hidden live.
	Reserve ammo never runs out (design doc p5), so there is no spare count.

	A private part of Hud.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Movement = require(ReplicatedStorage.Shared.Movement)
local Kit = require(script.Parent.Kit)

local C, F = Kit.C, Kit.F

export type Ammo = {
	root: GuiObject,
	update: (character: Model?, now: number) -> (), -- now: time(), as the simulation's
	set: (data: any?) -> (),
}

local Ammo = {}

function Ammo.build(parent: Instance): Ammo
	local root, body = Kit.plate(parent, "Ammo", "hudPlate", 0, false, 124)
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

	local hasData = false
	local ammo = { root = root }

	function ammo.update(character: Model?, _now: number)
		local gunOut = character ~= nil
			and (Movement.Equip.isArmed(character) or Movement.LongGun.isOut(character))
		root.Visible = hasData and gunOut
	end

	function ammo.set(data: any?)
		local l = if type(data) == "table" then Kit.num(data.loaded) else nil
		local h = if type(data) == "table" then Kit.num(data.holds) else nil
		hasData = l ~= nil and h ~= nil
		if hasData then
			loaded.Text = tostring(math.floor(l :: number))
			holds.Text = `/ {math.floor(h :: number)}`
		end
	end

	return ammo :: any
end

return Ammo
