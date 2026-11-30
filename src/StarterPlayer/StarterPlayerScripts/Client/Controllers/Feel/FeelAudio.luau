--!strict
--[[
	Feel.FeelAudio: the sound of a hit (design doc section 12). "Sound is half
	the hit."

	Built so far: the plumbing, and placeholder sounds for landing a hit.
	  - every play varies its pitch a little, so no two are quite alike
	  - a rolling combo climbs: each hit within the merge window plays a
	    semitone higher than the last, up to four
	  - sounds go through SoundGroups (Weapons, Impacts, UI) so the mix can be
	    tuned in one place

	The sounds themselves are PLACEHOLDERS (FeelTuning.sound): ones that ship
	inside Roblox, chosen by name and length, not by ear. There is no gunshot
	sound yet. Not built: layered gunshots with a tail by place, ducking the
	music, the low-health heartbeat.
]]

local ContentProvider = game:GetService("ContentProvider")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local Settings = require(script.Parent.Settings)
local Tuning = require(ReplicatedStorage.Shared.Tables.FeelTuning)

local FeelAudio = {}

local groups: { [string]: SoundGroup } = {}
local rng = Random.new()
local combo = 0
local comboAt = -math.huge

local function group(name: string): SoundGroup
	local g = groups[name]
	if g == nil then
		local found = SoundService:FindFirstChild(name)
		if found and found:IsA("SoundGroup") then
			g = found
		else
			g = Instance.new("SoundGroup")
			g.Name = name
			g.Parent = SoundService
		end
		groups[name] = g
	end
	return g
end

-- Plays one named sound from FeelTuning.sound.sounds. `pitch` multiplies its own.
function FeelAudio.play(name: string, pitch: number?)
	if not Settings.layer("sound") then
		return
	end
	local spec = (Tuning.sound.sounds :: { [string]: any })[name]
	if spec == nil or spec.id == nil then
		return
	end
	local vary = Tuning.sound.pitchVary
	local sound = Instance.new("Sound")
	sound.Name = "Feel_" .. name
	sound.SoundId = spec.id
	sound.Volume = spec.volume or 0.5
	sound.PlaybackSpeed = (spec.pitch or 1) * (pitch or 1) * (1 + rng:NextNumber(-vary, vary))
	sound.SoundGroup = group(spec.group or "UI")
	sound.Parent = SoundService
	sound:Play()
	Debris:AddItem(sound, 3)
end

-- The sound of your own hit landing. Hits close together climb in pitch.
function FeelAudio.hit(headshot: boolean)
	local S = Tuning.sound
	local now = os.clock()
	combo = if now - comboAt < Tuning.numbers.mergeWindow then math.min(combo + 1, S.comboMax) else 0
	comboAt = now
	local climb = S.comboStep ^ combo
	FeelAudio.play("impactBody", climb)
	FeelAudio.play(if headshot then "headshot" else "hitTick", climb)
end

function FeelAudio.knockout()
	FeelAudio.play("knockoutPing")
	FeelAudio.play("knockoutThump")
end

function FeelAudio.start()
	local list = {}
	for name, spec in Tuning.sound.sounds :: { [string]: any } do
		if spec.id then
			local sound = Instance.new("Sound")
			sound.Name = "Preload_" .. name
			sound.SoundId = spec.id
			table.insert(list, sound)
		end
	end
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync(list)
		end)
	end)
end

return FeelAudio
