--!strict
--[[
	Feel.HitFlash: the one who got hit turns white for a few frames (design doc
	section 4.1). A Highlight on the character: white fill, no outline, hidden
	behind walls. One per character, made once and used again; never one per
	hit (Roblox caps how many Highlights can show at a time).

	With flash reduction on, the white frame is a half-strength warm tint.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Settings = require(script.Parent.Settings)
local Tuning = require(ReplicatedStorage.Shared.Tables.FeelTuning)

local HitFlash = {}

type Flash = { highlight: Highlight, age: number, hold: number, fade: number, strength: number }

local flashes: { [Model]: Flash } = {}
local folder: Instance? = nil

-- Where the Highlights live (a folder made on this device).
function HitFlash.setFolder(parent: Instance)
	folder = parent
end

-- Fully white for `flashFrames`, then back over `fadeFrames`.
function HitFlash.flash(model: Model, flashFrames: number, fadeFrames: number)
	if not Settings.layer("flash") then
		return
	end
	local f = flashes[model]
	if f == nil then
		local highlight = Instance.new("Highlight")
		highlight.Name = "HitFlash"
		highlight.Adornee = model
		highlight.OutlineTransparency = 1
		highlight.DepthMode = Enum.HighlightDepthMode.Occluded
		highlight.Parent = folder
		f = { highlight = highlight, age = 0, hold = 0, fade = 0, strength = 1 }
		flashes[model] = f
	end
	local reduced = Settings.flashReduction()
	f.highlight.FillColor = if reduced then Tuning.impactFrame.tint else Color3.new(1, 1, 1)
	f.strength = if reduced then 0.5 else 1
	f.age = 0
	f.hold = Settings.frames(flashFrames)
	f.fade = Settings.frames(fadeFrames)
	f.highlight.FillTransparency = 1 - f.strength
	f.highlight.Enabled = true
end

function HitFlash.update(dt: number)
	for model, f in flashes do
		if model.Parent == nil then
			f.highlight:Destroy()
			flashes[model] = nil
		elseif f.highlight.Enabled then
			f.age += dt
			if f.age < f.hold then
				continue
			end
			local gone = if f.fade > 0 then math.clamp((f.age - f.hold) / f.fade, 0, 1) else 1
			f.highlight.FillTransparency = 1 - f.strength * (1 - gone)
			if gone >= 1 then
				f.highlight.Enabled = false
			end
		end
	end
end

return HitFlash
