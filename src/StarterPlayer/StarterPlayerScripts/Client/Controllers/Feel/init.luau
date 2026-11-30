--[[
	Feel (client)
	Makes hits feel like they land: hitstop, camera shake and recoil, hit
	flashes, impact frames, damage numbers, health bars, hit markers and
	sound, from the design doc "Game feel: putting it all together" (user,
	2026-11-30). Every number is in Shared.Tables.FeelTuning.

	Used while FeelTuning.style is "feel". The first version of the hit look
	is kept in EffectsHud as the "backup" style.

	  Feel.onHit(ctx)   a hit: routes it to the modules below
	  Feel.onShot(cls)  your own shot leaving: recoil for that gun class
	  Feel.camera()     the camera without this system's shake and recoil on it

	The modules are this ModuleScript's children (private parts, in the
	Loader's terms): Hitstop, CameraShake, HitFlash, ImpactFrame,
	DamageNumbers, HealthBars, HitMarkers, FeelAudio, Settings.

	ctx for Feel.onHit:
	  target (Model), weight ("Gunshot", ...), point, direction, damage,
	  headshot, knockout, rank ("mob", "elite", "boss", "player"),
	  mine (your own hit), attacker (Model?),
	  predicted (true: your own bullet just met the target on this device;
	             false: the server has confirmed the hit),
	  health, maxHealth (confirmed hits only)

	Own hits are answered at once (section 9). When your tracer meets a
	target, the freeze, flash, hit marker, shake and sound play immediately as
	a predicted hit. The damage number and the health bar wait for the
	server's confirmation, which then skips what has already played. If the
	server never confirms, nothing more happens: the rest was only cosmetic.

	What a hit does, by weight (section 2), for a normal gunshot: the target
	freezes 2 frames (and shakes 0.05 studs), flashes white 2 frames, then
	flinches; the shooter never freezes. A headshot freezes 2 frames more and
	its number is gold and bigger. A knock-out is never lighter than a Medium
	hit, freezes 4 frames more, and gets its own marker and sound; if the
	target is an elite, a boss or a player it also gets an impact frame.

	Not built yet (nothing in the game needs them so far): melee attacker
	slowdown, hitstun, explosions, slow motion, letterbox, the damage-direction
	cue and low-health vignette, your own and boss health bars, the Feel debug
	panel, input buffering. Sounds are placeholders (FeelAudio).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Movement = require(ReplicatedStorage.Shared.Movement)
local Tuning = require(ReplicatedStorage.Shared.Tables.FeelTuning)

local CameraShake = require(script.CameraShake)
local DamageNumbers = require(script.DamageNumbers)
local FeelAudio = require(script.FeelAudio)
local HealthBars = require(script.HealthBars)
local Hitstop = require(script.Hitstop)
local HitFlash = require(script.HitFlash)
local HitMarkers = require(script.HitMarkers)
local ImpactFrame = require(script.ImpactFrame)
local Settings = require(script.Settings)

local Feel = {}

local PREDICT_WINDOW = 0.6 -- seconds a predicted hit waits for its confirmation

local localPlayer = Players.LocalPlayer
-- Own hits already shown on this device, waiting for the server: how many, and when the last was.
local predicted: { [Model]: { count: number, at: number } } = setmetatable({}, { __mode = "k" }) :: any
local flinchTracks: { [Model]: AnimationTrack } = setmetatable({}, { __mode = "k" }) :: any
local flinchAnimation: Animation? = nil

function Feel.init(_registry) end

-- The flinch, starting `seconds` into the clip (the snap into the pose reads as part of the hit).
local function flinch(model: Model, seconds: number)
	local clip = (Movement.Config.Library :: any).hitFlinch
	if clip == nil or model.Parent == nil then
		return
	end
	local track = flinchTracks[model]
	if track == nil then
		local animator = model:FindFirstChildWhichIsA("Animator", true)
		if animator == nil then
			return
		end
		if flinchAnimation == nil then
			flinchAnimation = Instance.new("Animation")
			flinchAnimation.AnimationId = "rbxassetid://" .. clip.id
		end
		track = animator:LoadAnimation(flinchAnimation :: Animation)
		track.Priority = Enum.AnimationPriority.Action
		track.Looped = false
		flinchTracks[model] = track
	end
	track:Play(0)
	track.TimePosition = seconds
end

-- The weight's row; a knock-out is never lighter than the Medium row.
local function rowFor(weight: string, knockout: boolean)
	local W = Tuning.weights
	local row = W[weight] or W.Gunshot
	if knockout then
		local floor = W[Tuning.modifiers.knockout.atLeast]
		if floor.stopTarget > row.stopTarget then
			row = floor
		end
	end
	return row
end

local function stopFrames(row, headshot: boolean, knockout: boolean): number
	local M = Tuning.modifiers
	return row.stopTarget + (if headshot then M.headshot.stopTarget else 0) + (if knockout then M.knockout.stopTarget else 0)
end

-- Everything that answers a hit at once: freeze and shake, flash, flinch, and for your own hits the marker, camera and sound.
local function strike(ctx, row, knockout: boolean)
	local target: Model = ctx.target
	local camera = Workspace.CurrentCamera
	local near = camera ~= nil and (camera.CFrame.Position - ctx.point).Magnitude <= Tuning.hitstopBeyond
	local shake = row.shake * (if ctx.rank == "vehicle" then Tuning.modifiers.vehicle.shake else 1)
	local frames = stopFrames(row, ctx.headshot == true, knockout)
	local function react()
		flinch(target, Settings.frames(Tuning.flinchStartsAt))
	end
	if Settings.layer("hitstop") and near and frames > 0 then
		Hitstop.start(target, Settings.frames(frames), shake, ctx.airborne == true, react)
	else
		react()
	end
	HitFlash.flash(target, row.flash, row.fade)
	if ctx.mine then
		HitMarkers.show(if ctx.headshot then "headshot" else "body")
		CameraShake.addTrauma(row.traumaAtk)
		FeelAudio.hit(ctx.headshot == true)
	end
end

-- Returns true if the at-once layers played on this call (so the caller adds its sparks now).
function Feel.onHit(ctx): boolean
	local target = ctx.target
	if typeof(target) ~= "Instance" or not target:IsA("Model") then
		return false
	end
	local now = os.clock()

	if ctx.predicted then
		local waiting = predicted[target]
		if waiting == nil or now - waiting.at > PREDICT_WINDOW then
			waiting = { count = 0, at = now }
			predicted[target] = waiting
		end
		waiting.count += 1
		waiting.at = now
		strike(ctx, rowFor(ctx.weight, false), false)
		return true
	end

	-- Confirmed by the server. Was it already shown as a predicted hit?
	local fresh = true
	local waiting = predicted[target]
	if ctx.mine and waiting and waiting.count > 0 and now - waiting.at <= PREDICT_WINDOW then
		waiting.count -= 1
		fresh = false
	end

	local knockout = ctx.knockout == true
	local row = rowFor(ctx.weight, knockout)
	if fresh then
		strike(ctx, row, knockout)
	elseif knockout then
		-- The predicted hit couldn't know it was the last: add the knock-out's longer freeze and flash.
		Hitstop.start(target, Settings.frames(stopFrames(row, ctx.headshot == true, true)), row.shake, false, nil)
		HitFlash.flash(target, row.flash, row.fade)
		if ctx.mine then
			CameraShake.addTrauma(row.traumaAtk)
		end
	end

	HealthBars.onDamage(target, ctx.health, ctx.maxHealth, ctx.damage, knockout)
	if ctx.mine then
		DamageNumbers.show(target, ctx.point, ctx.damage, row.number, ctx.headshot == true)
	end

	if knockout then
		if ctx.mine then
			HitMarkers.show("knockout")
			FeelAudio.knockout()
		end
		-- An impact frame: only for the attacker and the target, and never for ordinary enemies.
		local involved = ctx.mine or target == localPlayer.Character
		if involved and Tuning.impactFrameRanks[ctx.rank or "mob"] then
			local models = { target }
			if ctx.attacker then
				table.insert(models, ctx.attacker)
			end
			ImpactFrame.play(models)
		end
	end
	return fresh
end

-- Your own shot leaving the gun: recoil for its class ("Pistol", "Rifle", "Shotgun", "Legendary").
function Feel.onShot(gunClass: string)
	local recoil = (Tuning.recoil :: { [string]: any })[gunClass]
	if recoil == nil then
		return
	end
	CameraShake.recoil(recoil.pitch, recoil.yaw, recoil.recover)
	if recoil.trauma > 0 then
		CameraShake.addTrauma(recoil.trauma)
	end
end

-- The camera without this system's shake and recoil: the true aim.
function Feel.camera(): CFrame
	return CameraShake.clean()
end

function Feel.start()
	local folder = Instance.new("Folder")
	folder.Name = "FeelEffects"
	folder.Parent = Workspace
	HitFlash.setFolder(folder)
	ImpactFrame.setFolder(folder)

	CameraShake.start()
	FeelAudio.start()
	-- These wait for the PlayerGui.
	DamageNumbers.start()
	HealthBars.start()
	HitMarkers.start()
	ImpactFrame.start()

	-- Real elapsed time each frame, never task.wait, so frame counts hold at any frame rate.
	RunService.RenderStepped:Connect(function(dt)
		Hitstop.update(dt)
		HitFlash.update(dt)
		DamageNumbers.update(dt)
		HealthBars.update(dt)
		HitMarkers.update(dt)
		ImpactFrame.update(dt)
	end)
end

return Feel
