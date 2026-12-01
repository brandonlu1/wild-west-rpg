--!strict
--[[
	Feel.HitFlash: whoever got hit flashes flat white for the hit's
	`flashFrames`, then cuts straight back to normal: no outline, no fade, no
	second frame (user, 2026-12-01: picked "White only" after a cream-then-black
	anime frame; they didn't like black borders). The hit itself is drawn by
	EffectsHud's ShotArt.impact, a white slash.

	A Highlight on the character, hidden behind walls. One per character, made
	once and used again; never one per hit (Roblox caps how many Highlights
	can show at a time).

	With flash reduction on it is a half-strength warm tint instead of white.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Settings = require(script.Parent.Settings)
local Tuning = require(ReplicatedStorage.Shared.Tables.FeelTuning)

local HitFlash = {}

type Flash = { highlight: Highlight, age: number, hold: number }

local flashes: { [Model]: Flash } = {}
local folder: Instance? = nil

-- Where the Highlights live (a folder made on this device).
function HitFlash.setFolder(parent: Instance)
	folder = parent
end

-- Flat white for `flashFrames`, then off. `fadeFrames` is no longer used:
-- the flash cuts off (kept so the callers and FeelTuning rows don't change).
function HitFlash.flash(model: Model, flashFrames: number, _fadeFrames: number?)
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
		highlight.Enabled = false
		highlight.Parent = folder
		f = { highlight = highlight, age = 0, hold = 0 }
		flashes[model] = f
	end
	local reduced = Settings.flashReduction()
	f.highlight.FillColor = if reduced then Tuning.impactFrame.tint else Color3.new(1, 1, 1)
	f.highlight.FillTransparency = if reduced then 0.5 else 0
	f.age = 0
	f.hold = Settings.frames(math.max(flashFrames, 1))
	f.highlight.Enabled = true
end

function HitFlash.update(dt: number)
	for model, f in flashes do
		if model.Parent == nil then
			f.highlight:Destroy()
			flashes[model] = nil
		elseif f.highlight.Enabled then
			f.age += dt
			if f.age >= f.hold then
				f.highlight.Enabled = false -- cut off, not faded
			end
		end
	end
end

return HitFlash
