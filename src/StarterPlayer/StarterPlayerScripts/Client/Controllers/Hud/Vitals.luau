--!strict
--[[
	Vitals: the bottom-left block (top left on phones), as on the HUD
	canvas: the level badge, health, stamina and the XP line, with status
	effects above them (below on phones).

	  health   the Humanoid, every frame; a hit flashes and leaves a trail,
	           and under 30% the bar pulses and the heart beats
	  stamina  Movement.Energy every frame; on a horse the horse's stamina
	           (RideStamina) with a horseshoe. Shows while not full and
	           for 2 s after it fills; red-rimmed while winded
	  level    "Level" { level, xp, xpMax } from the server (setLevel)
	  trade    "Working" { trade, name, level, xp, xpMax } while a trade is
	           worked (setTrade): the badge shows the trade's name and level
	           and the XP line its XP. A drawn gun or a hit swaps back until
	           the server sends it again.
	  effects  "StatusEffects" { effects = { { name, stacks, seconds } } }:
	           a round badge each, ringed by the time it has left, its
	           seconds counting down under it
	  boosts   "Boosts" { boosts = { { name, minutesLeft, kind, bonus } } }:
	           a gold ring each after the effects, the minutes under it
	           (the server sends them each minute); the pass is a full
	           ring with its bonus ("2x") inside and "Pass" under it

	A private part of Hud.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Horse = require(ReplicatedStorage.Shared.Mounts.Horse)
local Movement = require(ReplicatedStorage.Shared.Movement)
local BoostsTable = require(ReplicatedStorage.Shared.Tables.Boosts)
local UiFolder = script:FindFirstAncestor("Client").Ui
local Bars = require(UiFolder.Glass.Bars)
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local Keys = require(script:FindFirstAncestor("Client").Ui.Keys)
local Kit = require(script.Parent.Kit)

local Vitals = {}

local C = Core.C
local F = Core.F
local T = Core.T

local HP_FILL = Kit.HEALTH_FILL
local TRAIL = Kit.HEALTH_TRAIL
local STAMINA_FILL = Core.stops({ { 0, "fffaf0" }, { 0.55, "efe7d6" }, { 1, "d6cbb4" } })
local RIDE_FILL = Core.stops({ { 0, "f6dcae" }, { 0.55, "e0b97f" }, { 1, "b98f56" } })
local XP_FILL = Kit.GOLD_FILL
local BLEED = Color3.fromHex("ff8a80")

local LOW_HEALTH = 0.3
local BEAT_PERIOD = 1.1
local BEAT_GROW = 0.18
local STAMINA_FADE = 0.35 -- seconds the stamina row takes to show or hide
local TRACK_RIM_ALPHA = 0.48 -- a tube's own rim (Bars)
local WINDED_RIM_ALPHA = 0.7
local ROW_MARGIN = 14 -- room round the stamina row for its glow (it fades as one picture)

-- The canvas's badge (78 px) and where its words sit on it.
local BADGE_PX = 78
local WORD_Y = 16
local NUMBER_Y = 33
local TWINKLE = { x = -5, y = -6, size = 17 }
local BADGE_EDGE = 5
local LEVEL_RING_GROW = 1.3
local HORSESHOE_GROW = 1.1 -- the horseshoe is drawn a little bigger than the bolt

local EFFECT_ICON_SHARE = 0.5
local EFFECT_TIME_GAP = 4
local RING = 3 -- px: the ring of time left, just outside a badge
local BOOST_TEXT_SHARE = 0.36 -- the pass's bonus inside its ring
-- A timed boost's icon and its whole time, for the share its ring shows.
local BOOST_LOOKS = {
	tonic = { icon = "tonic", minutes = BoostsTable.TONIC.seconds / 60 },
	round = { icon = "xp", minutes = BoostsTable.ROUND.seconds / 60 },
}
local PASS_LABEL = "Pass"
local TAG_Z = 20

export type Vitals = {
	update: (character: Model?, clock: number) -> (), -- clock: os.clock()
	setLevel: (data: any?) -> (),
	setTrade: (data: any?) -> (),
	setEffects: (data: any?) -> (),
	setBoosts: (data: any?) -> (),
	setMode: (mode: Keys.Mode) -> (),
}

local function effectLook(name: string): (string, Color3)
	local lower = string.lower(name)
	if string.find(lower, "bleed") then
		return "bleed", BLEED
	elseif string.find(lower, "poison") or string.find(lower, "venom") or string.find(lower, "sting") then
		return "venom", C.venom
	elseif string.find(lower, "rest") then
		return "rested", C.gold
	end
	return "warn", C.silverHi
end

local function placeIcon(icon: ImageLabel, box: HudLayout.Box, grow: number?)
	local g = grow or 1
	icon.AnchorPoint = Vector2.new(0.5, 0.5)
	icon.Position = UDim2.fromOffset(box.x + box.w / 2, box.y + box.h / 2)
	icon.Size = UDim2.fromOffset(box.w * g, box.h * g)
end

function Vitals.new(gui: Instance, layout: HudLayout.Layout): Vitals
	local group = HudLayout.group(gui, layout.anchors.vitals, layout)
	group.Name = "Vitals"
	local mode = Keys.mode()
	local tag = Kit.tag(group, TAG_Z)

	-- The level badge -----------------------------------------------------------
	local b = layout.badge
	local k = b.h / BADGE_PX
	local badge = Core.plate(group, "Level", { radius = layout.badgeRadius, edge = math.max(2, math.round(BADGE_EDGE * k)), z = 2 })
	Core.place(badge.root, b.x, b.y, b.w, b.h)
	badge.root.Visible = false
	local wordSize = layout.text.badgeLabel
	local levelWord = Core.text(badge.root, "Word", { font = F.display, size = wordSize, colour = C.toneLight, tracking = 0.16, caps = true, z = 3 })
	levelWord.label.Position = UDim2.fromOffset(0, WORD_Y * k)
	levelWord.label.Size = UDim2.fromOffset(b.w, wordSize)
	levelWord.set("Level")
	-- A trade's name can be long ("Blacksmithing"): it shrinks to fit the badge.
	local tradeWord = Core.text(badge.root, "Trade", { font = F.display, size = wordSize, colour = C.gold, z = 3 })
	tradeWord.label.AnchorPoint = Vector2.new(0.5, 0)
	tradeWord.label.Position = UDim2.fromOffset(b.w / 2, WORD_Y * k)
	tradeWord.label.Size = UDim2.fromOffset(b.w - 2 * BADGE_EDGE * k - 4, wordSize)
	tradeWord.label.TextScaled = true
	local maxWord = Instance.new("UITextSizeConstraint")
	maxWord.MaxTextSize = wordSize
	maxWord.Parent = tradeWord.label
	tradeWord.label.Visible = false
	local number = Core.text(badge.root, "Number", { font = F.display, size = layout.text.badge, colour = C.silverHi, shadow = 0.6, z = 3 })
	number.label.Position = UDim2.fromOffset(0, NUMBER_Y * k)
	number.label.Size = UDim2.fromOffset(b.w, layout.text.badge)
	local twinkle = Core.sprite(badge.root, "twinkle", TWINKLE.size * k * 0.75, C.white, 4)
	twinkle.Position = UDim2.fromOffset((TWINKLE.x + TWINKLE.size / 2) * k, (TWINKLE.y + TWINKLE.size / 2) * k)
	twinkle.ImageTransparency = 0.15

	-- Health ------------------------------------------------------------------------
	local heart = Core.icon(group, "heart", layout.hpIcon.w, C.heart, 2)
	placeIcon(heart, layout.hpIcon)
	local beat = Instance.new("UIScale")
	beat.Parent = heart
	local hpBox = layout.hp
	local hp = Bars.tube(group, "Health", { height = hpBox.h, fill = HP_FILL, trail = TRAIL, z = 2 })
	hp.root.Position = UDim2.fromOffset(hpBox.x, hpBox.y)
	hp.root.Size = UDim2.fromOffset(hpBox.w, hpBox.h)
	local hpNumber = Core.text(hp.root, "Number", {
		font = F.bold,
		size = layout.text.hp,
		colour = C.white,
		shadow = 0.3,
		alignX = Enum.TextXAlignment.Right,
		z = 5,
	})
	hpNumber.label.Size = UDim2.new(1, -8, 1, 0)

	-- Stamina: one picture, so the whole row fades as the canvas's does.
	local stIcon, stBox = layout.stIcon, layout.st
	local rowX = math.min(stIcon.x, stBox.x) - ROW_MARGIN
	local rowY = math.min(stIcon.y, stBox.y) - ROW_MARGIN
	local row = Instance.new("CanvasGroup")
	row.Name = "Stamina"
	row.BackgroundTransparency = 1
	row.BorderSizePixel = 0
	row.ZIndex = 2
	row.Position = UDim2.fromOffset(rowX, rowY)
	row.Size = UDim2.fromOffset(
		math.max(stIcon.x + stIcon.w, stBox.x + stBox.w) + ROW_MARGIN - rowX,
		math.max(stIcon.y + stIcon.h, stBox.y + stBox.h) + ROW_MARGIN - rowY
	)
	row.GroupTransparency = 1
	row.Visible = false
	row.Parent = group
	local function local_(box: HudLayout.Box): HudLayout.Box
		return { x = box.x - rowX, y = box.y - rowY, w = box.w, h = box.h }
	end
	local bolt = Core.icon(row, "bolt", stIcon.w, C.cream, 2)
	placeIcon(bolt, local_(stIcon))
	local stamina = Bars.tube(row, "Bar", { height = stBox.h, fill = STAMINA_FILL, plain = true, z = 2 })
	local stLocal = local_(stBox)
	stamina.root.Position = UDim2.fromOffset(stLocal.x, stLocal.y)
	stamina.root.Size = UDim2.fromOffset(stLocal.w, stLocal.h)

	-- XP ------------------------------------------------------------------------------
	local xpBox = layout.xp
	local xp = Bars.tube(group, "Xp", { height = xpBox.h, fill = XP_FILL, fillRotation = 0, silverTrack = true, fillGlow = C.gold, plain = true, z = 2 })
	xp.root.Position = UDim2.fromOffset(xpBox.x, xpBox.y)
	xp.root.Size = UDim2.fromOffset(xpBox.w, xpBox.h)
	xp.root.Visible = false

	-- Effects -------------------------------------------------------------------------
	local fx = layout.effects
	local effects = Core.frame(group, "Effects", 2)
	effects.Size = UDim2.fromScale(1, 1)
	type Shown = { root: GuiObject, time: Core.Text, arc: Bars.Arc, seconds: number?, from: number }
	local shownEffects: { Shown } = {}
	local boostRoots: { GuiObject } = {}

	-- A round badge in the row, ringed (`colour`), with a label under it.
	local function ringBadge(name: string, colour: Color3): (Core.Plate, Bars.Arc, Core.Text)
		local plate = Core.plate(effects, name, { radius = fx.size / 2, edge = 3, round = true, z = 2 })
		plate.root.Size = UDim2.fromOffset(fx.size, fx.size)
		local holder = Core.frame(plate.root, "Ring", 3)
		holder.Position = UDim2.fromOffset(-RING, -RING)
		holder.Size = UDim2.new(1, 2 * RING, 1, 2 * RING)
		local arc = Bars.arc(holder, RING, colour, 3)
		local time = Core.text(plate.root, "Time", { font = F.semibold, size = layout.text.fxTime, colour = C.silverHi, shadow = 0.3, z = 3 })
		time.label.AnchorPoint = Vector2.new(0.5, 0)
		time.label.Position = UDim2.new(0.5, 0, 1, EFFECT_TIME_GAP)
		time.label.Size = UDim2.fromOffset(fx.size + fx.gap, layout.text.fxTime)
		return plate, arc, time
	end

	-- Effects first, then boosts, left to right.
	local function placeRow()
		local i = 0
		for _, e in shownEffects do
			e.root.Position = UDim2.fromOffset(fx.x + i * (fx.size + fx.gap), fx.y)
			i += 1
		end
		for _, root in boostRoots do
			root.Position = UDim2.fromOffset(fx.x + i * (fx.size + fx.gap), fx.y)
			i += 1
		end
	end

	-- State -----------------------------------------------------------------------------
	local levelData: any = nil
	local tradeData: any = nil
	local tradeDropped = false -- a drawn gun or a hit swapped back until the server sends the trade again
	local lastHealth: number? = nil -- last frame's, so the first frame isn't a hit
	local shownHealth = -1
	local lastBusy = -math.huge
	local staminaAlpha = 0
	local riding = false
	local winded = false
	local lastClock = os.clock()
	local shownLevel: number? = nil
	local shownKind: string? = nil -- "level" or the trade id, so a swap isn't a level up

	-- The badge and the XP line: the player's level, or the trade being worked.
	local function paint()
		local trade = if tradeDropped then nil else tradeData
		local data = if trade then trade else levelData
		local level = if type(data) == "table" then Kit.num(data.level) else nil
		badge.root.Visible = level ~= nil
		levelWord.label.Visible = trade == nil
		tradeWord.label.Visible = trade ~= nil
		if trade then
			tradeWord.label.Text = string.upper(tostring(trade.name))
		end
		local kind = if trade then tostring(trade.trade) else "level"
		if level then
			local whole = math.floor(level)
			number.set(tostring(whole))
			if kind == shownKind and shownLevel and whole > shownLevel then
				badge.ring(C.goldRim, T.badgeRing, LEVEL_RING_GROW)
			end
			shownLevel = whole
		end
		shownKind = kind
		local now = if type(data) == "table" then Kit.num(data.xp) else nil
		local top = if type(data) == "table" then Kit.num(data.xpMax) else nil
		local hasXp = now ~= nil and top ~= nil and top > 0
		xp.root.Visible = hasXp
		if hasXp then
			xp.set((now :: number) / (top :: number), os.clock())
		end
	end

	local function updateHealth(humanoid: Humanoid, character: Model, clock: number)
		local max = math.max(1, humanoid.MaxHealth)
		local share = math.clamp(humanoid.Health / max, 0, 1)
		hp.set(share, clock)
		hp.step(clock)
		local whole = math.ceil(humanoid.Health)
		if whole ~= shownHealth then
			shownHealth = whole
			hpNumber.set(tostring(math.max(0, whole)))
		end
		local low = share < LOW_HEALTH and humanoid.Health > 0
		hp.setPulse(low)
		local pulse = if low then math.max(0, math.sin(clock * 2 * math.pi / BEAT_PERIOD)) ^ 4 else 0
		beat.Scale = 1 + BEAT_GROW * pulse

		-- The trade face swaps back on a hit or a drawn gun.
		local hit = lastHealth ~= nil and humanoid.Health < lastHealth
		lastHealth = humanoid.Health
		if tradeData and not tradeDropped then
			local gunOut = Movement.Equip.isArmed(character) or Movement.LongGun.isOut(character)
			if hit or gunOut then
				tradeDropped = true
				paint()
			end
		end
	end

	local function updateStamina(character: Model, clock: number, dt: number)
		-- In the saddle the bar is the horse's stamina; afoot, your own.
		local ride = character:GetAttribute("RideStamina")
		local value, max, isWinded
		if type(ride) == "number" then
			value, max = ride, Horse.STAMINA.max
			isWinded = character:GetAttribute("RideWinded") == true
		else
			value, max = Movement.Energy.get(character), Movement.Energy.max(character)
			isWinded = Movement.Energy.isWinded(character)
		end
		local isRiding = type(ride) == "number"
		if isRiding ~= riding then
			riding = isRiding
			Core.setIcon(bolt, if riding then "horseshoe" else "bolt")
			bolt.ImageColor3 = if riding then C.horse else C.cream
			placeIcon(bolt, local_(stIcon), if riding then HORSESHOE_GROW else 1)
			stamina.setColours(if riding then RIDE_FILL else STAMINA_FILL)
		end
		if isWinded ~= winded then
			winded = isWinded
			if winded then
				stamina.setBorder(C.warn, WINDED_RIM_ALPHA)
			else
				stamina.setBorder(C.silver, TRACK_RIM_ALPHA)
			end
		end
		if value < max or riding then
			lastBusy = clock
		end
		local want = if clock - lastBusy < T.staminaLinger then 1 else 0
		if staminaAlpha ~= want then
			local stepBy = dt / STAMINA_FADE
			staminaAlpha = if want > staminaAlpha then math.min(want, staminaAlpha + stepBy) else math.max(want, staminaAlpha - stepBy)
			row.GroupTransparency = 1 - staminaAlpha
			row.Visible = staminaAlpha > 0
		end
		if staminaAlpha > 0 then
			stamina.set(if max > 0 then value / max else 0, clock)
			stamina.step(clock)
		end
	end

	local function updateEffects(clock: number)
		for _, e in shownEffects do
			local seconds = e.seconds
			if seconds then
				local left = seconds - (clock - e.from)
				e.root.Visible = left > 0
				e.time.set(`{math.max(0, math.ceil(left))}s`)
				e.arc.set(if seconds > 0 then left / seconds else 0)
			end
		end
	end

	return {
		update = function(character: Model?, clock: number)
			local dt = clock - lastClock
			lastClock = clock
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			group.Visible = humanoid ~= nil
			if character == nil or humanoid == nil then
				return
			end
			updateHealth(humanoid, character, clock)
			updateStamina(character, clock, dt)
			xp.step(clock)
			updateEffects(clock)
		end,
		setLevel = function(data: any?)
			levelData = data
			paint()
		end,
		setTrade = function(data: any?)
			tradeData = if type(data) == "table" then data else nil
			tradeDropped = false
			paint()
		end,
		setEffects = function(data: any?)
			for _, e in shownEffects do
				tag.hide(e.root)
				e.root:Destroy()
			end
			table.clear(shownEffects)
			local list = if type(data) == "table" and type(data.effects) == "table" then data.effects else {}
			local clock = os.clock()
			for _, effect in list do
				if type(effect) ~= "table" or effect.name == nil then
					continue
				end
				local name = tostring(effect.name)
				local iconName, colour = effectLook(name)
				local plate, arc, time = ringBadge(name, colour)
				arc.set(1)
				Core.icon(plate.root, iconName, math.round(fx.size * EFFECT_ICON_SHARE), colour, 3)
				local stacks = Kit.num(effect.stacks)
				if stacks and stacks > 1 then
					local count = Core.text(plate.root, "Stacks", {
						font = F.bold,
						size = layout.text.fxTime,
						colour = C.gold,
						shadow = 0.3,
						alignX = Enum.TextXAlignment.Right,
						alignY = Enum.TextYAlignment.Top,
						z = 4,
					})
					count.label.Size = UDim2.fromScale(1, 1)
					count.set(`{math.floor(stacks)}`)
				end
				local seconds = Kit.num(effect.seconds)
				time.label.Visible = seconds ~= nil
				local words = if stacks and stacks > 1 then `{name} x{math.floor(stacks)}` else name
				plate.root.MouseEnter:Connect(function()
					if mode == "keyboard" then
						tag.show(plate.root, words, nil)
					end
				end)
				plate.root.MouseLeave:Connect(function()
					tag.hide(plate.root)
				end)
				table.insert(shownEffects, { root = plate.root, time = time, arc = arc, seconds = seconds, from = clock })
			end
			placeRow()
			updateEffects(clock)
		end,
		setBoosts = function(data: any?)
			for _, root in boostRoots do
				tag.hide(root)
				root:Destroy()
			end
			table.clear(boostRoots)
			local list = if type(data) == "table" and type(data.boosts) == "table" then data.boosts else {}
			for _, boost in list do
				if type(boost) ~= "table" or boost.name == nil then
					continue
				end
				local name = tostring(boost.name)
				local plate, arc, time = ringBadge(name, C.gold)
				local look = BOOST_LOOKS[boost.kind]
				local minutes = Kit.num(boost.minutesLeft)
				if look and minutes then
					Core.icon(plate.root, look.icon, math.round(fx.size * EFFECT_ICON_SHARE), C.gold, 3)
					arc.set(minutes / look.minutes)
					time.set(Kit.minutes(minutes))
				else
					-- The pass (or a boost with no end): its bonus inside a full ring.
					local inside = Core.text(plate.root, "Bonus", { font = F.bold, size = math.round(fx.size * BOOST_TEXT_SHARE), colour = C.gold, z = 3 })
					inside.label.Size = UDim2.fromScale(1, 1)
					inside.set(if boost.bonus ~= nil then tostring(boost.bonus) else "")
					arc.set(1)
					time.set(PASS_LABEL)
				end
				plate.root.MouseEnter:Connect(function()
					if mode == "keyboard" then
						tag.show(plate.root, name, nil)
					end
				end)
				plate.root.MouseLeave:Connect(function()
					tag.hide(plate.root)
				end)
				table.insert(boostRoots, plate.root)
			end
			placeRow()
		end,
		setMode = function(m: Keys.Mode)
			mode = m
		end,
	}
end

return Vitals
