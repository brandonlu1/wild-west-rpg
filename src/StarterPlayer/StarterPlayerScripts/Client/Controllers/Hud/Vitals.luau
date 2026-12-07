--!strict
--[[
	Vitals: the bottom-left block of the HUD (top left on phones), as drawn on
	the HUD plan canvas (2026-12-03): the level badge, then health, energy
	and the XP line, with status effects above (below on phones).

	  health   the Humanoid, every frame
	  energy   Movement.Energy every frame; on a horse the horse's stamina
	           (RideStamina). Shows while not full and for 2 s after it fills
	  level    "Level" { level, xp, xpMax } from the server (setLevel)
	  trade    "Working" { trade, name, level, xp, xpMax } while a trade is worked
	           (setTrade): the badge shows its glyph and "MINING 7", the XP
	           line its XP. A drawn gun or a hit swaps back until new data.
	  effects  "StatusEffects" { effects = { { name, stacks, seconds } } }

	A private part of Hud.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Horse = require(ReplicatedStorage.Shared.Mounts.Horse)
local Movement = require(ReplicatedStorage.Shared.Movement)
local Ui = require(script:FindFirstAncestor("Client").Ui)
local Glyphs = require(script:FindFirstAncestor("Controllers").StationScreens.Glyphs)
local Kit = require(script.Parent.Kit)

local C, F = Kit.C, Kit.F

local SHOW_AFTER_FULL = 2 -- seconds the energy bar stays up once full
local TRADE_RING = 3 -- px of sun round the trade badge
local TRADE_TAG_DROP = 2 -- px the "MINING 7" tag hangs below the badge's bottom edge

export type Vitals = {
	root: Frame, -- the whole block; Hud parents extra rows into it on phones
	update: (character: Model?, now: number) -> (),
	setLevel: (data: any?) -> (),
	setTrade: (data: any?) -> (),
	setEffects: (data: any?) -> (),
}

local Vitals = {}

function Vitals.build(parent: Instance, phone: boolean): Vitals
	-- Phones: narrower bars and no words beside them, so the compass fits
	-- between the vitals and the money on a small landscape screen.
	local width = if phone then 140 else 220
	local tags = not phone

	local root = Kit.frame(parent, "Vitals")
	if phone then
		root.Position = UDim2.fromOffset(24, 8) -- 24: room for the health bar's star
	else
		root.AnchorPoint = Vector2.new(0, 1)
		root.Position = UDim2.new(0, 24, 1, -26)
	end
	Kit.list(root, false, 8)

	local effects = Kit.frame(root, "Effects", if phone then 2 else 1)
	Kit.list(effects, true, 6)
	effects.Visible = false

	local row = Kit.frame(root, "Row", if phone then 1 else 2)
	Kit.list(row, true, 22, nil, Enum.VerticalAlignment.Center)

	-- The level badge: brass, LVL over the number.
	local badge = Instance.new("Frame")
	badge.Name = "Level"
	badge.BackgroundTransparency = 1
	badge.Size = UDim2.fromOffset(if phone then 44 else 60, if phone then 44 else 60)
	badge.LayoutOrder = 1
	badge.Visible = false
	badge.Parent = row
	Ui.Face.paint(badge, "hudBadge", 0)
	local badgeText = Kit.frame(badge, "Text")
	badgeText.AnchorPoint = Vector2.new(0.5, 0.5)
	badgeText.Position = UDim2.new(0.5, 0, 0.5, -1)
	Kit.list(badgeText, false, -2, Enum.HorizontalAlignment.Center)
	Kit.label(badgeText, "Tag", F.number, 10, C.ink, 1).Text = "LVL"
	local levelNumber = Kit.label(badgeText, "Number", F.number, if phone then 18 else 24, C.ink, 2)

	-- The trade face over the badge: the trade's glyph on ink in a sun ring, its name and level below.
	local badgeSize = if phone then 44 else 60
	local tradeFace = Instance.new("Frame")
	tradeFace.Name = "Trade"
	tradeFace.Size = UDim2.fromScale(1, 1)
	tradeFace.BackgroundColor3 = C.ink
	tradeFace.BorderSizePixel = 0
	tradeFace.ZIndex = 4
	tradeFace.Visible = false
	tradeFace.Parent = badge
	local round = Instance.new("UICorner")
	round.CornerRadius = UDim.new(0.5, 0)
	round.Parent = tradeFace
	local ring = Instance.new("UIStroke")
	ring.Color = C.sun
	ring.Thickness = TRADE_RING
	ring.Parent = tradeFace
	local tradeTag = Kit.label(tradeFace, "Tag", F.number, 9, C.textOnInk)
	tradeTag.AnchorPoint = Vector2.new(0.5, 0.5)
	tradeTag.Position = UDim2.new(0.5, 0, 1, TRADE_TAG_DROP)
	tradeTag.BackgroundColor3 = C.leather
	tradeTag.BackgroundTransparency = 0
	tradeTag.ZIndex = 6
	local tagStroke = Instance.new("UIStroke")
	tagStroke.Color = C.ink
	tagStroke.Thickness = 1.5
	tagStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	tagStroke.Parent = tradeTag
	local tagPad = Instance.new("UIPadding")
	tagPad.PaddingLeft = UDim.new(0, 4)
	tagPad.PaddingRight = UDim.new(0, 4)
	tagPad.Parent = tradeTag
	local tradeGlyph: Frame? = nil
	local glyphTrade: string? = nil

	local bars = Kit.frame(row, "Bars", 2)
	Kit.list(bars, false, 6)

	local health = Ui.Surfaces.bar(bars, { name = "Health", width = width, height = 22, star = true, showNumbers = true })
	health.root.LayoutOrder = 1

	local function barRow(name: string, order: number, height: number, fill: string)
		local r = Instance.new("Frame")
		r.Name = name .. "Row"
		r.BackgroundTransparency = 1
		r.Size = UDim2.fromOffset(if tags then width + 70 else width, height)
		r.LayoutOrder = order
		r.Parent = bars
		local b = Ui.Surfaces.bar(r, { name = name, width = width, height = height, lowAt = -1, fill = fill })
		local tag = Kit.label(r, "Tag", F.number, 11, C.textOnInk)
		tag.AnchorPoint = Vector2.new(0, 0.5)
		tag.Position = UDim2.new(0, width + 8, 0.5, 0)
		Kit.outline(tag)
		return b, tag
	end
	local energy, energyTag = barRow("Energy", 2, 14, "barFillEnergy")
	local xp, xpTag = barRow("Xp", 3, 10, "barFillXp")
	xp.root.Visible = false
	xpTag.Visible = false

	local lastBusy = -math.huge
	local levelData: any = nil
	local tradeData: any = nil
	local tradeDropped = false -- a drawn gun or a hit swapped back until the server sends the trade again
	local lastHealth: number? = nil -- last frame's, so the first frame isn't a hit

	-- The badge and XP line: the player's level, or the trade being worked.
	local function paint()
		local trade = if tradeDropped then nil else tradeData
		local data = trade or levelData
		local level = if type(data) == "table" then Kit.num(data.level) else nil
		badge.Visible = level ~= nil
		-- the round trade face stands in for the whole brass badge
		for _, part in badge:GetChildren() do
			if part:IsA("GuiObject") then
				part.Visible = if part == tradeFace then trade ~= nil else trade == nil
			end
		end
		local xpNow = if type(data) == "table" then Kit.num(data.xp) else nil
		local xpMax = if type(data) == "table" then Kit.num(data.xpMax) else nil
		local hasXp = xpNow ~= nil and xpMax ~= nil and xpMax > 0
		xp.root.Visible = hasXp
		xpTag.Visible = hasXp and tags
		local word = if trade then string.upper(tostring(trade.name)) .. " XP" else "XP"
		if level then
			levelNumber.Text = tostring(math.floor(level))
		end
		if trade and level then
			tradeTag.Text = `{string.upper(tostring(trade.name))} {math.floor(level)}`
			local id = tostring(trade.trade)
			if glyphTrade ~= id then
				if tradeGlyph then
					tradeGlyph:Destroy()
				end
				tradeGlyph = Glyphs.forTrade(id)(tradeFace, math.floor(badgeSize / 2), C.sun, 5)
				glyphTrade = id
			end
		end
		if hasXp then
			local now, top = xpNow :: number, xpMax :: number
			xp.set(now, top)
			xpTag.Text = `{word} {math.floor(math.clamp(now / top, 0, 1) * 100)}%`
		end
	end

	local vitals = { root = root }

	function vitals.update(character: Model?, now: number)
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		row.Visible = humanoid ~= nil
		if character == nil or humanoid == nil then
			return
		end
		health.set(humanoid.Health, humanoid.MaxHealth)

		-- the trade badge swaps back on a hit or a drawn gun (the Trade Screens Mock)
		local hit = lastHealth ~= nil and humanoid.Health < lastHealth
		lastHealth = humanoid.Health
		local gunOut = Movement.Equip.isArmed(character) or character:GetAttribute("LongOut") == true
		if tradeData and not tradeDropped and (hit or gunOut) then
			tradeDropped = true
			paint()
		end

		-- In the saddle the bar is the horse's stamina; afoot, your own energy.
		local riding = character:GetAttribute("RideStamina")
		local value, max, winded, word = 0, 1, false, "ENERGY"
		if type(riding) == "number" then
			value, max = riding, Horse.STAMINA.max
			winded = character:GetAttribute("RideWinded") == true
			word = "HORSE"
		else
			value, max = Movement.Energy.get(character), Movement.Config.Energy.max
			winded = Movement.Energy.isWinded(character)
		end
		if value < max or type(riding) == "number" then
			lastBusy = now
		end
		local show = now - lastBusy < SHOW_AFTER_FULL
		energy.root.Visible = show
		energyTag.Visible = show and tags
		if show then
			energy.set(value, max)
			energy.setState(if winded then "winded" else nil)
			energyTag.Text = if winded then "WINDED" else word
		end
	end

	function vitals.setLevel(data: any?)
		levelData = data
		paint()
	end

	function vitals.setTrade(data: any?)
		tradeData = if type(data) == "table" then data else nil
		tradeDropped = false
		paint()
	end

	function vitals.setEffects(data: any?)
		for _, child in effects:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		local list = if type(data) == "table" and type(data.effects) == "table" then data.effects else {}
		local count = 0
		for i, effect in list do
			if type(effect) ~= "table" or effect.name == nil then
				continue
			end
			count += 1
			local _, body = Kit.plate(effects, "Effect", "hudPlate", i)
			Kit.pad(body, 8, 4)
			local words = tostring(effect.name)
			local stacks = Kit.num(effect.stacks)
			if stacks and stacks > 1 then
				words ..= ` x{math.floor(stacks)}`
			end
			local seconds = Kit.num(effect.seconds)
			if seconds then
				words ..= `  {math.ceil(seconds)}s`
			end
			Kit.label(body, "Text", F.number, 13, C.textOnInk).Text = words
		end
		effects.Visible = count > 0
	end

	return vitals :: any
end

return Vitals
