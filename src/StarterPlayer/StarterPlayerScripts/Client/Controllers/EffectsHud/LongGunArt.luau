--!strict
--[[
	LongGunArt: what a long gun's shot looks like (2026-12-02), the rifle's
	and the shotgun's. Realistic, as the weapons are (user 2026-12-01: no star
	flashes, no slash trails): a short orange flame out of the barrel that is
	gone in a few frames, a warm blink of light, and grey gunsmoke that rolls
	forward, swells, rises and thins out over a second or two. A shotgun's is
	bigger and lingers longer; both barrels at once bigger again.

	The pistols' shot keeps its own anime look (ShotArt); nothing here
	touches it.

	  LongGunArt.setFolder(effects)               EffectsHud's Workspace.Effects
	  LongGunArt.shot(tip, size, follow?)         tip: the muzzle, -Z out of the
	                                              barrel. size 1 the rifle, ~1.5
	                                              the shotgun, ~2 both barrels.
	                                              follow: the gun's part; the
	                                              flame rides with it
]]

local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local SmokeFx = require(script.Parent.Parent.SmokeController.SmokeFx)

local LongGunArt = {}

local LOOK = {
	flame = { length = 0.6, width = 0.22, seconds = 0.05, colour = Color3.fromRGB(255, 176, 74), core = Color3.fromRGB(255, 226, 160) },
	light = { colour = Color3.fromRGB(255, 190, 110), brightness = 3, range = 14 },
}

local folder: Instance = Workspace

function LongGunArt.setFolder(effects: Instance)
	folder = effects
end

local function part(shape: Enum.PartType, size: Vector3, cframe: CFrame, colour: Color3): Part
	local p = Instance.new("Part")
	p.Shape = shape
	p.Size = size
	p.CFrame = cframe
	p.Color = colour
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Parent = folder
	return p
end

-- The flame and smoke of one shot at `tip` (-Z along the barrel).
function LongGunArt.shot(tip: CFrame, size: number, follow: BasePart?)
	local k = math.max(0.5, size)
	local F = LOOK.flame

	-- The flame: an outer cone of orange and a short pale core, gone in a few frames.
	local length = F.length * k
	local outer = part(Enum.PartType.Block, Vector3.new(F.width * k, F.width * k, length), tip * CFrame.new(0, 0, -length / 2), F.colour)
	outer.Material = Enum.Material.Neon
	outer.Transparency = 0.2
	local core = part(Enum.PartType.Block, Vector3.new(F.width * 0.5 * k, F.width * 0.5 * k, length * 0.5), tip * CFrame.new(0, 0, -length / 4), F.core)
	core.Material = Enum.Material.Neon
	core.Transparency = 0.1
	local light = Instance.new("PointLight")
	light.Color = LOOK.light.colour
	light.Brightness = LOOK.light.brightness
	light.Range = LOOK.light.range * math.sqrt(k)
	light.Parent = outer
	if follow then
		-- Ride with the gun for the few frames the flame lasts (the kick moves it).
		local offsetOuter = follow.CFrame:ToObjectSpace(outer.CFrame)
		local offsetCore = follow.CFrame:ToObjectSpace(core.CFrame)
		task.defer(function()
			if outer.Parent and follow.Parent then
				outer.CFrame = follow.CFrame * offsetOuter
				core.CFrame = follow.CFrame * offsetCore
			end
		end)
	end
	task.delay(F.seconds * math.sqrt(k), outer.Destroy, outer)
	task.delay(F.seconds * math.sqrt(k), core.Destroy, core)

	-- The gunsmoke: soft smoke streaming out ahead, bigger for a bigger blast
	-- (SmokeController.SmokeFx, Shared.Tables.Smoke "rifle"; it was solid grey
	-- balls until the user found the smoke "SUPER cartoony", 2026-12-06).
	SmokeFx.burst("rifle", tip.Position, { direction = tip.LookVector, scale = k })
end

return LongGunArt
