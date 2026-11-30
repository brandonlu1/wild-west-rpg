--!strict
--[[
	Feel.HealthBars: the bar over an enemy's head, and the lagging "ghost" bar
	that makes the same damage feel bigger (design doc section 10).

	Four layers, back to front: a dark back, the white ghost (the health just
	lost), the front (the real health), and a thin frame.

	  A hit       the front drops at once. The ghost stays where the front
	              was. The bar shakes sideways 3 px, easing out over 8 frames;
	              a hit of 15% of max health or more shakes 6 px and flashes
	              the bar white for 2 frames.
	  More hits   each drops the front again; the ghost stays at its higher
	              value and its 30-frame hold starts over. A combo shows as one
	              growing chunk.
	  Then        30 frames after the last hit the ghost drains to the front
	              over 20 frames, ease in and out.
	  Low         the first time it drops under 25%, the bar flashes once.
	  Knock-out   the bar empties, flashes white once and fades out.
	  Shown       from the first hit until 4 seconds after the last, 3 studs
	              over the head.

	Built so far: overhead bars for targets. Your own bar, posse bars and the
	boss bar at the top of the screen are not built (nothing damages players
	yet, and there are no posses or bosses). A small name and a number sit
	with the bar as a test aid; the design shows neither.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Settings = require(script.Parent.Settings)
local Tuning = require(ReplicatedStorage.Shared.Tables.FeelTuning)

local HealthBars = {}

type Bar = {
	gui: BillboardGui,
	root: Frame,
	front: Frame,
	ghost: Frame,
	flash: Frame,
	value: TextLabel,
	group: CanvasGroup,
	share: number, -- the front, 0 to 1
	trail: number, -- the ghost, 0 to 1
	hold: number, -- seconds before the ghost starts to drain
	drainFrom: number?,
	drainAge: number,
	shake: number, -- seconds of shake left
	shakePx: number,
	sign: number,
	flashLeft: number,
	hideIn: number,
	lowShown: boolean,
	fading: number?, -- seconds left of the knock-out fade
}

local bars: { [Model]: Bar } = {}
local playerGui: Instance? = nil

local WIDTH = 150

local function commas(n: number): string
	local digits = string.format("%d", math.floor(n + 0.5))
	local out = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return if out:sub(1, 1) == "," then out:sub(2) else out
end

local function layer(name: string, color: Color3, parent: Instance, zIndex: number): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.Size = UDim2.fromScale(1, 1)
	f.ZIndex = zIndex
	f.Parent = parent
	return f
end

local function text(name: string, y: number, height: number, size: number, parent: Instance): TextLabel
	local H = Tuning.healthBar
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Position = UDim2.fromOffset(0, y)
	l.Size = UDim2.new(1, 0, 0, height)
	l.Font = Enum.Font.GothamBold
	l.TextSize = size
	l.TextColor3 = Color3.fromRGB(245, 232, 210)
	l.Parent = parent
	local stroke = Instance.new("UIStroke")
	stroke.Color = H.back
	stroke.Thickness = 1.5
	stroke.Parent = l
	return l
end

local function make(model: Model): Bar?
	local anchor = model:FindFirstChild("Head") or model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
	if anchor == nil or playerGui == nil then
		return nil
	end
	local H = Tuning.healthBar
	local gui = Instance.new("BillboardGui")
	gui.Name = "HealthBar"
	gui.Adornee = anchor
	gui.Size = UDim2.fromOffset(WIDTH + 40, 56)
	gui.StudsOffsetWorldSpace = Vector3.new(0, H.above, 0)
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.MaxDistance = 160
	gui.ResetOnSpawn = false

	local group = Instance.new("CanvasGroup")
	group.BackgroundTransparency = 1
	group.Size = UDim2.fromScale(1, 1)
	group.Parent = gui

	local root = Instance.new("Frame")
	root.Name = "Root"
	root.BackgroundTransparency = 1
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Position = UDim2.fromScale(0.5, 0.5)
	root.Size = UDim2.fromOffset(WIDTH, 44)
	root.Parent = group

	local name = text("Name", 0, 14, 12, root)
	local level = model:GetAttribute("Level")
	name.Text = tostring(model:GetAttribute("EntityName") or model.Name) .. (if level then "  Lv " .. tostring(level) else "")

	local back = layer("Back", H.back, root, 1)
	back.BackgroundTransparency = H.backTransparency
	back.Position = UDim2.fromOffset(0, 17)
	back.Size = UDim2.new(1, 0, 0, 10)
	local outline = Instance.new("UIStroke") -- the frame
	outline.Color = H.back
	outline.Thickness = 2
	outline.Parent = back
	local ghost = layer("Ghost", H.ghost, back, 2)
	local front = layer("Front", H.enemy, back, 3)
	local flash = layer("Flash", Color3.new(1, 1, 1), back, 4)
	flash.BackgroundTransparency = 1

	local value = text("Value", 29, 12, 10, root)
	gui.Parent = playerGui
	return {
		gui = gui,
		root = root,
		front = front,
		ghost = ghost,
		flash = flash,
		value = value,
		group = group,
		share = 1,
		trail = 1,
		hold = 0,
		drainFrom = nil,
		drainAge = 0,
		shake = 0,
		shakePx = 0,
		sign = 1,
		flashLeft = 0,
		hideIn = 0,
		lowShown = false,
		fading = nil,
	}
end

-- A confirmed hit: `damage` taken, leaving `health` of `maxHealth`.
function HealthBars.onDamage(model: Model, health: number, maxHealth: number, damage: number, knockedOut: boolean)
	if not Settings.layer("healthBar") or maxHealth <= 0 then
		return
	end
	local H = Tuning.healthBar
	local bar = bars[model]
	if bar == nil then
		bar = make(model)
		if bar == nil then
			return
		end
		bars[model] = bar
		bar.share = math.clamp((health + damage) / maxHealth, 0, 1)
		bar.trail = bar.share
	end
	local b = bar :: Bar
	b.gui.Enabled = true
	b.fading = nil
	b.group.GroupTransparency = 0
	-- Healed or brought back while the bar was hidden: start from what it had before this hit.
	local before = math.clamp((health + damage) / maxHealth, 0, 1)
	if before > b.share + 1e-6 then
		b.share, b.trail, b.lowShown = before, before, before < H.lowShare
	end

	-- The ghost stays where the front was; the front drops at once.
	b.trail = math.max(b.trail, b.share)
	b.share = math.clamp(health / maxHealth, 0, 1)
	b.hold = Settings.frames(H.ghostHold)
	b.drainFrom = nil

	local big = damage / maxHealth >= H.bigHitShare
	b.shakePx = if big then H.bigHitPx else H.shakePx
	b.shake = Settings.frames(H.shakeFrames)
	if big then
		b.flashLeft = Settings.frames(H.bigHitFlash)
	end
	if not b.lowShown and b.share < H.lowShare and b.share > 0 then
		b.lowShown = true
		b.flashLeft = math.max(b.flashLeft, Settings.frames(3)) -- nearly down: one flash
	end
	if knockedOut then
		b.share = 0
		b.flashLeft = Settings.frames(3)
		b.fading = 0.5
	end
	b.hideIn = H.linger
	b.value.Text = commas(health) .. " / " .. commas(maxHealth)
end

local function easeInOut(t: number): number
	return t * t * (3 - 2 * t)
end

function HealthBars.update(dt: number)
	local H = Tuning.healthBar
	for model, b in bars do
		if model.Parent == nil then
			b.gui:Destroy()
			bars[model] = nil
			continue
		end
		if not b.gui.Enabled then
			continue
		end

		-- A target that comes back refills (its real health is an attribute on the model).
		local health = model:GetAttribute("Health") :: number?
		local maxHealth = model:GetAttribute("MaxHealth") :: number?
		if health and maxHealth and maxHealth > 0 and b.fading == nil then
			local real = math.clamp(health / maxHealth, 0, 1)
			if real > b.share + 1e-6 then
				b.share, b.trail, b.drainFrom, b.lowShown = real, real, nil, real < H.lowShare
				b.value.Text = commas(health) .. " / " .. commas(maxHealth)
			end
		end

		-- The ghost: hold, then drain.
		if b.drainFrom == nil then
			b.hold -= dt
			if b.hold <= 0 and b.trail > b.share then
				b.drainFrom = b.trail
				b.drainAge = 0
			end
		else
			b.drainAge += dt
			local from = b.drainFrom :: number
			local t = math.clamp(b.drainAge / Settings.frames(H.ghostDrain), 0, 1)
			b.trail = from + (b.share - from) * easeInOut(t)
			if t >= 1 then
				b.trail = b.share
				b.drainFrom = nil
			end
		end
		b.front.Size = UDim2.fromScale(b.share, 1)
		b.ghost.Size = UDim2.fromScale(math.max(b.trail, b.share), 1)

		-- The shake: sideways, a frame each way, easing out.
		local nudge = 0
		if b.shake > 0 then
			b.shake = math.max(b.shake - dt, 0)
			b.sign = -b.sign
			nudge = b.shakePx * (b.shake / Settings.frames(H.shakeFrames)) * b.sign
		end
		b.root.Position = UDim2.new(0.5, math.round(nudge), 0.5, 0)

		b.flashLeft = math.max(b.flashLeft - dt, 0)
		b.flash.BackgroundTransparency = if b.flashLeft > 0 then 0 else 1

		if b.fading then
			b.fading -= dt
			b.group.GroupTransparency = 1 - math.clamp(b.fading / 0.5, 0, 1)
			if b.fading <= 0 then
				b.fading = nil
				b.gui.Enabled = false
			end
		else
			b.hideIn -= dt
			if b.hideIn <= 0 then
				b.gui.Enabled = false
			end
		end
	end
end

function HealthBars.start()
	playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
end

return HealthBars
