--!strict
--[[
	Compass: the top middle of the HUD, as on the HUD canvas.

	  compass  a tape of letters and ticks that turns with the camera, a gold
	           caret at the heading and a pin at the tracked objective with
	           its distance; a tap or click opens the Map. Phones hide it
	           while a boss bar is up (they share the spot).
	  chip     the zone under it: a dot (sea when safe, red where you can be
	           attacked), the zone's name and rule (the name only on phones)
	  banner   crossing into another zone: the zone's name big in the middle,
	           held a moment, then shrunk into the chip, which flashes

	Data, from the server's hud bits (ScreenController.claimHud):
	  "Compass"     { objective, x, z }   the pin and the distance are worked out here
	  "ZoneStatus"  { zone = "Safe" | "Outlaw" | "Lawless", bounty, marked, protected }

	A private part of Hud.
]]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local Moments = require(UiFolder.Glass.Moments)
local Kit = require(script.Parent.Kit)

local Compass = {}

local C = Core.C
local F = Core.F
local T = Core.T

local MARK_STEP = 15 -- degrees between marks; every third is a letter
local LETTERS = { [0] = "N", [45] = "NE", [90] = "E", [135] = "SE", [180] = "S", [225] = "SW", [270] = "W", [315] = "NW" }
local INTERCARDINAL = 0.72 -- NE, SE...: their size against N, E, S, W
local TICK_TOP = 0.16 -- ticks' top and height, as shares of the compass's height
local TICK_HEIGHT = 0.16
local TICK_ALPHA = 0.6
-- The tape fades out at the ends: hidden by 3% in, whole from 16% (the canvas's mask).
local FADE_OUT, FADE_IN = 0.03, 0.16
local PIN_MARGIN = 16 -- px the pin keeps from the compass's ends
local PIN_BOTTOM = 3
local PIN_PER_TEXT = 13 / 12 -- the pin's size for its distance's text size
local PIN_GAP = 3
local CARET = Vector2.new(12, 7)
local DESIGN_HEIGHT = 44 -- the PC compass the canvas sizes are drawn for
local RADIUS = 14
local EDGE = 4

local CHIP_DESIGN_HEIGHT = 28 -- the PC chip the canvas sizes are drawn for
local CHIP_PAD = { left = 10, right = 12 }
local CHIP_GAP = 7
local CHIP_DOT = 7
local CHIP_GLASS = 0.68
local CHIP_RIM_ALPHA = 0.4
local CHIP_WARN_RIM_ALPHA = 0.6
local CHIP_TRACKING = 0.14

-- The banner, in its name's text size (the canvas: 50 px name, 700 px wide).
local BANNER_WIDTH = 14
local BANNER_RULE_Y = 0.36 -- under the name's bottom
local BANNER_RULE_WIDTH = 7
local BANNER_STAR = 19 / 50
local BANNER_SUB_Y = 0.74
local BANNER_TRACKING = 0.16
local BANNER_INK = { x = 0.08, y = 0.4 }
local BANNER_INK_A = 0.55
local BANNER_END_SCALE = 0.2 -- how small it gets as it reaches the chip

local ZONES = {
	Safe = { name = "Safe Ground", rule = "No fighting", danger = false },
	Outlaw = { name = "Outlaw Land", rule = "Outlaws can be attacked", danger = true },
	Lawless = { name = "Lawless", rule = "Anyone can be attacked", danger = true },
}

export type Compass = {
	update: (character: Model?) -> (),
	distanceText: () -> string?, -- to the objective, "240 m", or nil when none
	setObjective: (data: any?) -> (),
	setZone: (data: any?) -> (),
}

-- -180..180: how far `bearing` is to the right of `heading`.
local function across(bearing: number, heading: number): number
	return (bearing - heading + 180) % 360 - 180
end

-- Compass bearing of a flat direction: 0 is north (-Z), 90 east (+X).
local function bearingOf(x: number, z: number): number
	return math.deg(math.atan2(x, -z)) % 360
end

-- 0..1: how much of a mark shows at `share` across the compass.
local function endFade(share: number): number
	local inward = math.min(share, 1 - share)
	return math.clamp((inward - FADE_OUT) / (FADE_IN - FADE_OUT), 0, 1)
end

type Mark = { bearing: number, item: GuiObject, stroke: UIStroke?, alpha: number }

local function setMarkAlpha(mark: Mark, alpha: number)
	local item = mark.item
	local shown = alpha > 0
	if item.Visible ~= shown then
		item.Visible = shown
	end
	if not shown then
		return
	end
	if item:IsA("TextLabel") then
		item.TextTransparency = 1 - alpha * mark.alpha
		local stroke = mark.stroke
		if stroke then
			stroke.Transparency = 1 - alpha * 0.5
		end
	else
		item.BackgroundTransparency = 1 - alpha * mark.alpha
	end
end

function Compass.new(gui: Instance, layout: HudLayout.Layout, actions: { openTab: (tab: string) -> () }): Compass
	local phone = layout.name == "phone"
	local group = HudLayout.group(gui, layout.anchors.compass, layout)
	group.Name = "Compass"
	local box = layout.compass
	local k = box.h / DESIGN_HEIGHT

	-- The compass ----------------------------------------------------------------
	local plate = Core.plate(group, "Tape", {
		radius = math.round(RADIUS * k),
		edge = math.max(2, math.round(EDGE * k)),
		button = true,
		z = 2,
	})
	local root = plate.root :: TextButton
	Core.place(root, box.x, box.y, box.w, box.h)
	Core.pressable(root, 1.02, 0.98, function(over: boolean)
		plate.setLook(if over then "hover" else "idle")
	end)
	root.Activated:Connect(function()
		actions.openTab("Map")
	end)

	local clip = Core.fill(root, "Clip", 2)
	clip.ClipsDescendants = true
	local marks: { Mark } = {}
	local letterSize = layout.text.cardinal
	for bearing = 0, 360 - MARK_STEP, MARK_STEP do
		local letter = LETTERS[bearing]
		if letter then
			local cardinal = #letter == 1
			local size = if cardinal then letterSize else math.round(letterSize * INTERCARDINAL)
			local colour = if bearing == 0 then C.gold elseif cardinal then C.silverHi else C.toneLight
			local t = Core.text(clip, letter, { font = F.display, size = size, colour = colour, shadow = 0.5, z = 3 })
			t.label.AnchorPoint = Vector2.new(0.5, 0.5)
			t.label.Size = UDim2.fromOffset(size * 2, size)
			t.set(letter)
			table.insert(marks, { bearing = bearing, item = t.label, stroke = t.label:FindFirstChildOfClass("UIStroke"), alpha = 1 })
		else
			local tick = Core.frame(clip, "Tick" .. bearing, 3)
			tick.AnchorPoint = Vector2.new(0.5, 0)
			tick.Size = UDim2.new(0, 1, TICK_HEIGHT, 0)
			tick.BackgroundColor3 = C.silver
			tick.BackgroundTransparency = 1 - TICK_ALPHA
			table.insert(marks, { bearing = bearing, item = tick, stroke = nil, alpha = TICK_ALPHA })
		end
	end

	-- The caret: a gold point down from the top edge at the heading (a turned square, clipped).
	local caretClip = Core.frame(root, "Caret", 4)
	caretClip.ClipsDescendants = true
	caretClip.AnchorPoint = Vector2.new(0.5, 0)
	caretClip.Position = UDim2.new(0.5, 0, 0, -1)
	caretClip.Size = UDim2.fromOffset(CARET.X, CARET.Y)
	local caret = Core.frame(caretClip, "Point", 4)
	caret.BackgroundTransparency = 0
	caret.BackgroundColor3 = C.gold
	caret.AnchorPoint = Vector2.new(0.5, 0.5)
	caret.Position = UDim2.fromScale(0.5, 0)
	caret.Size = UDim2.fromOffset(CARET.X / math.sqrt(2), CARET.X / math.sqrt(2))
	caret.Rotation = 45

	-- The objective's pin and its distance.
	local pinSize = math.round(layout.text.pin * PIN_PER_TEXT)
	local pin = Core.icon(root, "journal", pinSize, C.gold, 5)
	pin.AnchorPoint = Vector2.new(0.5, 1)
	pin.Visible = false
	local distance = Core.text(pin, "Distance", {
		font = F.bold,
		size = layout.text.pin,
		colour = C.goldHi,
		shadow = 0.3,
		alignX = Enum.TextXAlignment.Left,
		z = 5,
	})
	distance.label.AutomaticSize = Enum.AutomaticSize.X
	distance.label.Size = UDim2.fromOffset(0, pinSize)

	-- The zone chip ------------------------------------------------------------------
	local chipSpot = layout.chip
	local chip = Core.frame(group, "Zone", 2)
	chip.AnchorPoint = Vector2.new(0.5, 0)
	chip.Position = UDim2.fromOffset(chipSpot.x, chipSpot.y)
	chip.Size = UDim2.fromOffset(0, chipSpot.h)
	chip.AutomaticSize = Enum.AutomaticSize.X
	chip.BackgroundColor3 = C.glass
	chip.BackgroundTransparency = 1 - CHIP_GLASS
	chip.Visible = false
	Core.corner(chip)
	local chipRim = Core.stroke(chip, C.silver, 1, 1 - CHIP_RIM_ALPHA)
	-- The words sit in a row of their own, so the flash ring (on the chip) stays out of the list.
	local chipK = chipSpot.h / CHIP_DESIGN_HEIGHT
	local row = Core.frame(chip, "Row", 3)
	row.AutomaticSize = Enum.AutomaticSize.X
	row.Size = UDim2.fromScale(0, 1)
	local chipPad = Instance.new("UIPadding")
	chipPad.PaddingLeft = UDim.new(0, math.round(CHIP_PAD.left * chipK))
	chipPad.PaddingRight = UDim.new(0, math.round(CHIP_PAD.right * chipK))
	chipPad.Parent = row
	local chipRow = Instance.new("UIListLayout")
	chipRow.FillDirection = Enum.FillDirection.Horizontal
	chipRow.VerticalAlignment = Enum.VerticalAlignment.Center
	chipRow.Padding = UDim.new(0, math.round(CHIP_GAP * chipK))
	chipRow.SortOrder = Enum.SortOrder.LayoutOrder
	chipRow.Parent = row
	local dotSize = math.max(5, math.round(CHIP_DOT * chipK))
	local dot = Core.frame(row, "Dot", 3)
	dot.Size = UDim2.fromOffset(dotSize, dotSize)
	dot.BackgroundTransparency = 0
	dot.LayoutOrder = 1
	Core.corner(dot)
	local dotGlow = Core.stroke(dot, C.sea, 2, 0.6)
	local chipName = Core.text(row, "Name", {
		font = F.display,
		size = layout.text.chip,
		colour = C.silverHi,
		tracking = CHIP_TRACKING,
		caps = true,
		z = 3,
	})
	chipName.label.AutomaticSize = Enum.AutomaticSize.X
	chipName.label.Size = UDim2.fromOffset(0, chipSpot.h)
	chipName.label.LayoutOrder = 2
	local chipRule = Core.text(row, "Rule", { font = F.body, size = layout.text.chipSub, colour = C.toneLight, z = 3 })
	chipRule.label.RichText = true
	chipRule.label.AutomaticSize = Enum.AutomaticSize.X
	chipRule.label.Size = UDim2.fromOffset(0, chipSpot.h)
	chipRule.label.LayoutOrder = 3
	chipRule.label.Visible = not phone

	local function flashChip()
		local flash = Core.fill(chip, "Flash", 4, -1)
		Core.corner(flash)
		local stroke = Core.stroke(flash, C.goldRim, 1.5, 0)
		local info = TweenInfo.new(T.chipFlash, Enum.EasingStyle.Cubic)
		Core.tween(stroke, info, { Transparency = 1 })
		task.delay(T.chipFlash, function()
			flash:Destroy()
		end)
	end

	-- The banner --------------------------------------------------------------------
	local bannerSpot = layout.banner
	local size = bannerSpot.size
	local subSize = layout.text.bannerSub
	local bannerW = size * BANNER_WIDTH
	local bannerH = size * (1 + BANNER_SUB_Y) + subSize * 1.2
	local banner = Core.frame(group, "Banner", 6)
	banner.AnchorPoint = Vector2.new(0.5, 0.5)
	banner.Size = UDim2.fromOffset(bannerW, bannerH)
	local bannerCentre = Vector2.new(bannerSpot.x, bannerSpot.y - size + bannerH / 2)
	banner.Position = UDim2.fromOffset(bannerCentre.X, bannerCentre.Y)
	banner.Visible = false
	local bannerScale = Instance.new("UIScale")
	bannerScale.Parent = banner
	local ink = Core.atlasImage(banner, "Ink", Core.Art.ink, 6)
	ink.ImageColor3 = C.night
	ink.ImageTransparency = 1 - BANNER_INK_A
	ink.Position = UDim2.fromScale(-BANNER_INK.x, -BANNER_INK.y)
	ink.Size = UDim2.fromScale(1 + 2 * BANNER_INK.x, 1 + 2 * BANNER_INK.y)
	local bannerName = Core.text(banner, "Name", {
		font = F.display,
		size = size,
		colour = C.silverHi,
		tracking = BANNER_TRACKING,
		caps = true,
		shadow = 0.5,
		z = 7,
	})
	bannerName.label.Size = UDim2.fromOffset(bannerW, size)
	local rule = Core.rule(banner, "Rule", 1, size * BANNER_STAR, size * 0.2, 7)
	rule.root.AnchorPoint = Vector2.new(0.5, 0.5)
	rule.root.Position = UDim2.fromOffset(bannerW / 2, size * (1 + BANNER_RULE_Y))
	rule.layout(size * BANNER_RULE_WIDTH)
	local bannerSub = Core.text(banner, "Rule", { font = F.body, size = subSize, colour = C.sub, shadow = 0.5, z = 7 })
	bannerSub.label.Position = UDim2.fromOffset(0, size * (1 + BANNER_SUB_Y))
	bannerSub.label.Size = UDim2.fromOffset(bannerW, subSize * 1.2)
	local bannerFader = Core.fader(banner)
	local playing: RBXScriptConnection? = nil

	local function stopBanner()
		local connection = playing
		if connection then
			connection:Disconnect()
		end
		playing = nil
		-- Back to whole, so the next banner's snapshot isn't taken mid-fade.
		bannerFader.set(1)
		bannerScale.Scale = 1
		banner.Visible = false
	end

	-- In, hold, then shrink into the chip, which flashes as it lands.
	local function playBanner(zone: { name: string, rule: string, danger: boolean })
		stopBanner()
		bannerName.set(zone.name)
		bannerSub.set(zone.rule)
		for _, part in rule.root:GetDescendants() do
			if part:IsA("ImageLabel") then
				part.ImageColor3 = if zone.danger then C.warn else C.gold
			end
		end
		bannerFader.snapshot()
		local chipCentre = Vector2.new(chipSpot.x, chipSpot.y + chipSpot.h / 2)
		local started = os.clock()
		local shrinkAt = T.bannerIn + T.bannerHold
		chip.Visible = false
		banner.Visible = true
		playing = RunService.RenderStepped:Connect(function()
			local age = os.clock() - started
			local alpha, scale, at = 1, 1, bannerCentre
			if age < T.bannerIn then
				local e = Core.easeOut(age / T.bannerIn)
				alpha, scale = e, 1.08 - 0.08 * e
			elseif age >= shrinkAt then
				local e = Core.easeOut(math.clamp((age - shrinkAt) / T.bannerShrink, 0, 1))
				alpha = 1 - e
				scale = 1 - (1 - BANNER_END_SCALE) * e
				at = bannerCentre:Lerp(chipCentre, e)
			end
			bannerFader.set(alpha)
			bannerScale.Scale = scale
			banner.Position = UDim2.fromOffset(at.X, at.Y)
			if age >= shrinkAt + T.bannerShrink then
				stopBanner()
				chip.Visible = true
				flashChip()
			end
		end)
	end
	group.Destroying:Connect(stopBanner)

	-- State -----------------------------------------------------------------------------
	local objective: { name: string, x: number, z: number }? = nil
	local shownDistance: string? = nil
	local zoneNow: string? = nil
	local lastHeading: number? = nil

	local function placeMarks(heading: number)
		local w = box.w
		local ppd = layout.ppd
		for _, mark in marks do
			local x = w / 2 + across(mark.bearing, heading) * ppd
			local item = mark.item
			if item:IsA("TextLabel") then
				item.Position = UDim2.new(0, x, 0.5, 0)
			else
				item.Position = UDim2.new(0, x, TICK_TOP, 0)
			end
			setMarkAlpha(mark, endFade(x / w))
		end
	end

	return {
		update = function(character: Model?)
			local shown = not (phone and Moments.bossBarShowing())
			if root.Visible ~= shown then
				root.Visible = shown
			end
			local camera = Workspace.CurrentCamera
			if camera == nil then
				return
			end
			local look = camera.CFrame.LookVector
			local heading = bearingOf(look.X, look.Z)
			if heading ~= lastHeading then
				lastHeading = heading
				placeMarks(heading)
			end

			local body = character and character.PrimaryPart
			local goal = objective
			if goal and body then
				local dx, dz = goal.x - body.Position.X, goal.z - body.Position.Z
				local half = (box.w / 2 - PIN_MARGIN) / layout.ppd
				local d = math.clamp(across(bearingOf(dx, dz), heading), -half, half)
				pin.Visible = true
				pin.Position = UDim2.fromOffset(box.w / 2 + d * layout.ppd, box.h - PIN_BOTTOM)
				local right = d > 0
				distance.label.AnchorPoint = Vector2.new(if right then 1 else 0, 0)
				distance.label.Position = if right then UDim2.new(0, -PIN_GAP, 0, 0) else UDim2.new(1, PIN_GAP, 0, 0)
				local text = Kit.metres(math.sqrt(dx * dx + dz * dz))
				if text ~= shownDistance then
					shownDistance = text
					distance.set(text)
				end
			else
				pin.Visible = false
				shownDistance = nil
			end
		end,
		distanceText = function(): string?
			return shownDistance
		end,
		setObjective = function(data: any?)
			local x = if type(data) == "table" then Kit.num(data.x) else nil
			local z = if type(data) == "table" then Kit.num(data.z) else nil
			if x and z and type(data) == "table" and data.objective ~= nil then
				objective = { name = tostring(data.objective), x = x, z = z }
			else
				objective = nil
			end
		end,
		setZone = function(data: any?)
			local id = if type(data) == "table" and type(data.zone) == "string" then data.zone else nil
			local zone = if id then (ZONES :: any)[id] else nil
			if zone == nil or type(data) ~= "table" then
				zoneNow = nil
				stopBanner()
				chip.Visible = false
				return
			end
			local colour = if zone.danger then C.warn else C.sea
			dot.BackgroundColor3 = colour
			dotGlow.Color = colour
			chipRim.Color = if zone.danger then C.warn else C.silver
			chipRim.Transparency = 1 - (if zone.danger then CHIP_WARN_RIM_ALPHA else CHIP_RIM_ALPHA)
			chipName.set(zone.name)
			local words = Core.escape(zone.rule)
			local bounty = Kit.num(data.bounty)
			if bounty and bounty > 0 then
				words ..= `, your bounty <font color="#{C.gold:ToHex()}">${Kit.commas(bounty)}</font>`
			end
			if data.marked == true then
				words ..= ", carrying loot"
			end
			if data.protected == true then
				words ..= ", protected"
			end
			chipRule.label.Text = words
			local crossed = zoneNow ~= nil and zoneNow ~= id
			zoneNow = id
			if crossed then
				playBanner(zone)
			elseif playing == nil then
				chip.Visible = true
			end
		end,
	}
end

return Compass
