--!strict
--[[
	Ammo: the magazine of the gun in hand, as on the HUD canvas. On PC a
	plate at the bottom right: the revolver's cylinder (the pistols) or the
	magazine's rounds (a long gun), the gun's name, the rounds left over
	what it holds, the reload key and a bar while a reload runs. It glows
	gold when low and the count turns red when empty. On phones it is the
	pad's Load button: the count, darkened while a reload runs.

	Read every frame from the simulation's own count on this device
	(Movement.Magazine), so a shot shows at once. Reserve ammo never runs
	out (design doc p5), so there is no spare count.

	Tapping or clicking it reloads early: it is the Reload input's
	AmmoCounter button (Movement.Config.Input.ammoTap).

	A private part of Hud.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Movement = require(ReplicatedStorage.Shared.Movement)
local UiFolder = script:FindFirstAncestor("Client").Ui
local Bars = require(UiFolder.Glass.Bars)
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local Keys = require(script:FindFirstAncestor("Client").Ui.Keys)
local Kit = require(script.Parent.Kit)
local Pad = require(script.Parent.Pad)

local Ammo = {}

local C = Core.C
local F = Core.F

local LOW_SHARE = 1 / 3 -- at or under this share of the magazine the counter glows
local MOST_DRAWN = 8 -- chambers or rounds drawn at most (the count says the rest)

-- The canvas drew the cylinder 54 px across in a 60-unit box.
local CYLINDER_PX = 54
local UNIT = CYLINDER_PX / 60
local BODY_RADIUS = 26 * UNIT
local CHAMBER_RADIUS = 5.6 * UNIT
local CHAMBER_RING = 15 * UNIT -- chambers' centres from the middle
local HUB_RADIUS = 3 * UNIT
local GATE = Vector2.new(8, 5)
local TURN_RATE = 14 -- how quickly the drawn cylinder turns to a shot (per second)

local ROUND = Vector2.new(5, 18)
local ROUND_GAP = 2
local BRASS = Core.stops({ { 0, "fff0c4" }, { 0.4, "e3b763" }, { 1, "a97b35" } })
local BRASS_RIM = Color3.fromHex("f6dfa4")
local EMPTY = Color3.fromRGB(4, 5, 8)
local EMPTY_ALPHA = 0.75

-- The plate's parts, in the canvas's PC pixels.
local PICTURE = { x = 12, y = 10, size = 58 }
local WORDS_X = 84
local NAME_Y = 15
local COUNT_Y = 34
local COUNT_GAP = 5
local CAP = { right = 14, y = 25, height = 28, text = 14 }
local BAR = { right = 14, bottom = 10, height = 3 }
local BAR_TRACK_ALPHA = 0.22

export type Ammo = {
	update: (character: Model?, now: number) -> (), -- now: time(), as the simulation's
	setMode: (mode: Keys.Mode) -> (),
}

type Magazine = {
	name: string,
	rounds: number,
	holds: number,
	cylinder: boolean,
	reload: number?, -- how far a reload under way is (0..1)
}

local function reloadShare(character: Model, keys: { reloadAt: string }, seconds: number, now: number): number?
	local at = character:GetAttribute(keys.reloadAt)
	if type(at) ~= "number" or seconds <= 0 then
		return nil
	end
	local t = (now - at) / seconds
	return if t >= 0 and t < 1 then t else nil
end

-- The magazine of the gun in the hands, or nil when none is out.
local function magazineOf(character: Model, now: number): Magazine?
	local Magazines = Movement.Magazine
	if Movement.Equip.isArmed(character) then
		local gun = Movement.Gun.of(character)
		return {
			name = gun.name,
			rounds = Magazines.loaded(character, Magazines.PISTOL, gun.holds),
			holds = gun.holds,
			cylinder = true,
			reload = reloadShare(character, Magazines.PISTOL, gun.reloadSeconds, now),
		}
	end
	local long = Movement.LongGun.of(character)
	if long and Movement.LongGun.isOut(character) then
		return {
			name = long.gun.name,
			rounds = Magazines.loaded(character, Magazines.LONG, long.holds),
			holds = long.holds,
			cylinder = false,
			reload = reloadShare(character, Magazines.LONG, long.reloadSeconds, now),
		}
	end
	return nil
end

local function circle(parent: Instance, name: string, radius: number, z: number): Frame
	local f = Core.frame(parent, name, z)
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Size = UDim2.fromOffset(2 * radius, 2 * radius)
	f.BackgroundTransparency = 0
	Core.corner(f)
	return f
end

-- A chamber or a round, drawn full (brass) or spent.
local function paintRound(f: Frame, full: boolean)
	local gradient = f:FindFirstChildOfClass("UIGradient") :: UIGradient
	local stroke = f:FindFirstChildOfClass("UIStroke") :: UIStroke
	gradient.Enabled = full
	f.BackgroundColor3 = if full then C.white else EMPTY
	f.BackgroundTransparency = if full then 0 else 1 - EMPTY_ALPHA
	stroke.Color = if full then BRASS_RIM else C.silver
	stroke.Transparency = if full then 0 else 0.45
end

local function roundPart(parent: Instance, name: string, z: number): Frame
	local f = Core.frame(parent, name, z)
	f.BackgroundTransparency = 0
	Core.gradient(f, BRASS, nil, 90)
	Core.stroke(f, C.silver, 1, 0.45)
	return f
end

-- The PC plate ------------------------------------------------------------------

local function buildPlate(gui: Instance, layout: HudLayout.Layout, box: HudLayout.Box): Ammo
	local group = HudLayout.group(gui, layout.anchors.ammo, layout)
	group.Name = "Ammo"
	local plate = Core.plate(group, "Counter", { radius = 20, edge = 5, button = true, z = 2 })
	local root = plate.root :: TextButton
	Core.place(root, box.x, box.y, box.w, box.h)
	root.Visible = false
	Core.pressable(root, 1.03, 0.97)
	Kit.bindButton("Reload", Movement.Config.Input.ammoTap, root)

	local picture = Core.frame(root, "Picture", 3)
	picture.Position = UDim2.fromOffset(PICTURE.x, PICTURE.y)
	picture.Size = UDim2.fromOffset(PICTURE.size, PICTURE.size)
	local middle = PICTURE.size / 2

	-- The cylinder: chambers round a hub, turning a chamber for each shot under the gate.
	local cylinder = Core.fill(picture, "Cylinder", 3)
	local body = circle(cylinder, "Body", BODY_RADIUS, 3)
	body.Position = UDim2.fromOffset(middle, middle)
	body.BackgroundColor3 = C.glass
	body.BackgroundTransparency = 0.45
	Core.stroke(body, C.silver, 1.4, 0.3)
	local chambers: { Frame } = {}
	for i = 1, MOST_DRAWN do
		local chamber = roundPart(cylinder, "Chamber" .. i, 4)
		chamber.AnchorPoint = Vector2.new(0.5, 0.5)
		chamber.Size = UDim2.fromOffset(2 * CHAMBER_RADIUS, 2 * CHAMBER_RADIUS)
		Core.corner(chamber)
		chambers[i] = chamber
	end
	local hub = circle(cylinder, "Hub", HUB_RADIUS, 4)
	hub.Position = UDim2.fromOffset(middle, middle)
	hub.BackgroundColor3 = C.silver
	hub.BackgroundTransparency = 0.3
	-- The gate: a gold point over the top chamber, the next to fire.
	local gateClip = Core.frame(cylinder, "Gate", 5)
	gateClip.ClipsDescendants = true
	gateClip.AnchorPoint = Vector2.new(0.5, 0)
	gateClip.Position = UDim2.fromOffset(middle, middle - BODY_RADIUS - 2)
	gateClip.Size = UDim2.fromOffset(GATE.X, GATE.Y)
	local gate = Core.frame(gateClip, "Point", 5)
	gate.BackgroundTransparency = 0
	gate.BackgroundColor3 = C.gold
	gate.AnchorPoint = Vector2.new(0.5, 0.5)
	gate.Position = UDim2.fromScale(0.5, 0)
	gate.Size = UDim2.fromOffset(GATE.X / math.sqrt(2), GATE.X / math.sqrt(2))
	gate.Rotation = 45

	-- A long gun's magazine: a row of rounds.
	local magazine = Core.fill(picture, "Magazine", 3)
	local rounds: { Frame } = {}
	for i = 1, MOST_DRAWN do
		local r = roundPart(magazine, "Round" .. i, 4)
		r.AnchorPoint = Vector2.new(0, 0.5)
		r.Size = UDim2.fromOffset(ROUND.X, ROUND.Y)
		Core.corner(r, UDim.new(0, 2))
		rounds[i] = r
	end

	local name = Core.text(root, "Name", {
		font = F.display,
		size = layout.text.ammoName,
		colour = C.toneLight,
		tracking = 0.12,
		caps = true,
		alignX = Enum.TextXAlignment.Left,
		z = 3,
	})
	name.label.Position = UDim2.fromOffset(WORDS_X, NAME_Y)
	name.label.Size = UDim2.fromOffset(box.w - WORDS_X - CAP.right - CAP.height - 6, layout.text.ammoName)
	name.label.TextTruncate = Enum.TextTruncate.AtEnd

	local big, small = layout.text.ammoBig, layout.text.ammoSmall
	local count = Core.frame(root, "Count", 3)
	count.Position = UDim2.fromOffset(WORDS_X, COUNT_Y)
	count.Size = UDim2.fromOffset(box.w - WORDS_X - CAP.right, big)
	local row = Instance.new("UIListLayout")
	row.FillDirection = Enum.FillDirection.Horizontal
	row.VerticalAlignment = Enum.VerticalAlignment.Bottom
	row.Padding = UDim.new(0, COUNT_GAP)
	row.SortOrder = Enum.SortOrder.LayoutOrder
	row.Parent = count
	local loaded = Core.text(count, "Loaded", { font = F.bold, size = big, colour = C.white, shadow = 0.6, alignY = Enum.TextYAlignment.Bottom, z = 3 })
	loaded.label.AutomaticSize = Enum.AutomaticSize.X
	loaded.label.Size = UDim2.fromOffset(0, big)
	loaded.label.LayoutOrder = 1
	local holds = Core.text(count, "Holds", { font = F.semibold, size = small, colour = C.toneLight, alignY = Enum.TextYAlignment.Bottom, z = 3 })
	holds.label.AutomaticSize = Enum.AutomaticSize.X
	holds.label.Size = UDim2.fromOffset(0, small)
	holds.label.LayoutOrder = 2
	-- Text sits on its line's descender space; lift the small figures onto the big one's baseline.
	local lift = Instance.new("UIPadding")
	lift.PaddingBottom = UDim.new(0, math.round((big - small) * 0.2))
	lift.Parent = holds.label

	local capHolder = Core.frame(root, "Cap", 4)
	capHolder.AnchorPoint = Vector2.new(1, 0)
	capHolder.Position = UDim2.fromOffset(box.w - CAP.right, CAP.y)
	local caps = Keys.forAction("Reload")
	local function renderCap(mode: Keys.Mode)
		capHolder:ClearAllChildren()
		local text = Keys.pick(caps, mode)
		capHolder.Visible = text ~= nil
		if text then
			local badge = Core.keyBadge(capHolder, text, CAP.height, CAP.text, 4)
			capHolder.Size = badge.Size
		end
	end
	renderCap(Keys.mode())

	local barWidth = box.w - WORDS_X - BAR.right
	local track = Core.frame(root, "ReloadBar", 3)
	track.Position = UDim2.fromOffset(WORDS_X, box.h - BAR.bottom - BAR.height)
	track.Size = UDim2.fromOffset(barWidth, BAR.height)
	track.BackgroundTransparency = 1 - BAR_TRACK_ALPHA
	track.BackgroundColor3 = C.silver
	Core.corner(track, UDim.new(0, 2))
	local fill = Core.frame(track, "Fill", 3)
	fill.BackgroundTransparency = 0
	fill.BackgroundColor3 = C.gold
	Core.corner(fill, UDim.new(0, 2))
	track.Visible = false

	local shown: Magazine? = nil
	local angle, target = 0, 0
	local lastClock = os.clock()

	local function placeChambers(drawn: number)
		local step = 360 / drawn
		for i, chamber in chambers do
			local a = math.rad(angle + (i - 1) * step)
			chamber.Position = UDim2.fromOffset(middle + CHAMBER_RING * math.sin(a), middle - CHAMBER_RING * math.cos(a))
		end
	end

	local function paint(m: Magazine)
		local drawn = math.min(m.holds, MOST_DRAWN)
		local full = if m.holds <= MOST_DRAWN then m.rounds else math.round(m.rounds / m.holds * drawn)
		local spent = drawn - full
		cylinder.Visible = m.cylinder
		magazine.Visible = not m.cylinder
		if m.cylinder then
			for i, chamber in chambers do
				chamber.Visible = i <= drawn
				paintRound(chamber, i - 1 >= spent)
			end
			target = -spent * 360 / drawn
			-- A reload snaps back; a shot turns the cylinder (update).
			if shown == nil or not shown.cylinder or m.rounds > shown.rounds or m.holds ~= shown.holds then
				angle = target
			end
			placeChambers(drawn)
		else
			local width = drawn * ROUND.X + (drawn - 1) * ROUND_GAP
			for i, r in rounds do
				r.Visible = i <= drawn
				r.Position = UDim2.fromOffset(middle - width / 2 + (i - 1) * (ROUND.X + ROUND_GAP), middle)
				paintRound(r, i <= full)
			end
		end
		name.set(m.name)
		loaded.set(tostring(math.floor(m.rounds)))
		loaded.label.TextColor3 = if m.rounds <= 0 then C.warn else C.white
		holds.set(`/ {math.floor(m.holds)}`)
		plate.setLook(if m.rounds <= m.holds * LOW_SHARE then "hover" else "idle")
	end

	local function same(a: Magazine?, b: Magazine): boolean
		return a ~= nil and a.name == b.name and a.rounds == b.rounds and a.holds == b.holds and a.cylinder == b.cylinder
	end

	return {
		update = function(character: Model?, now: number)
			local clock = os.clock()
			local dt = clock - lastClock
			lastClock = clock
			local m = if character then magazineOf(character, now) else nil
			root.Visible = m ~= nil
			if m == nil then
				shown = nil
				return
			end
			if not same(shown, m) then
				paint(m)
				shown = m
			end
			if m.cylinder and angle ~= target then
				angle += (target - angle) * math.min(1, dt * TURN_RATE)
				if math.abs(target - angle) < 0.1 then
					angle = target
				end
				placeChambers(math.min(m.holds, MOST_DRAWN))
			end
			track.Visible = m.reload ~= nil
			if m.reload then
				fill.Size = UDim2.fromScale(m.reload, 1)
			end
		end,
		setMode = renderCap,
	}
end

-- The phone's Load button ----------------------------------------------------------

local function buildLoad(layout: HudLayout.Layout, pad: Pad.Pad): Ammo
	local load = pad.button("Reload", { label = "Load", binding = Movement.Config.Input.ammoTap })
	if load == nil then
		-- No Load spot in this layout: the magazine has nowhere to show.
		warn("[Hud.Ammo] the phone layout has no Reload pad spot; the ammo count won't show")
		return { update = function() end, setMode = function() end }
	end
	local root = load.button
	load.setVisible(false)

	local big, small = layout.text.padCount, layout.text.padOf
	local count = Core.frame(root, "Count", 3)
	count.AnchorPoint = Vector2.new(0.5, 0)
	count.Position = UDim2.fromScale(0.5, 0.3)
	count.Size = UDim2.new(1, 0, 0, big)
	local row = Instance.new("UIListLayout")
	row.FillDirection = Enum.FillDirection.Horizontal
	row.HorizontalAlignment = Enum.HorizontalAlignment.Center
	row.VerticalAlignment = Enum.VerticalAlignment.Bottom
	row.Padding = UDim.new(0, 2)
	row.SortOrder = Enum.SortOrder.LayoutOrder
	row.Parent = count
	local loaded = Core.text(count, "Loaded", { font = F.bold, size = big, colour = C.white, alignY = Enum.TextYAlignment.Bottom, z = 3 })
	loaded.label.AutomaticSize = Enum.AutomaticSize.X
	loaded.label.Size = UDim2.fromOffset(0, big)
	loaded.label.LayoutOrder = 1
	local holds = Core.text(count, "Holds", { font = F.semibold, size = small, colour = C.toneLight, alignY = Enum.TextYAlignment.Bottom, z = 3 })
	holds.label.AutomaticSize = Enum.AutomaticSize.X
	holds.label.Size = UDim2.fromOffset(0, small)
	holds.label.LayoutOrder = 2
	local lift = Instance.new("UIPadding")
	lift.PaddingBottom = UDim.new(0, math.round((big - small) * 0.2))
	lift.Parent = holds.label
	local sweep = Bars.sweep(root, 0, true, 4)

	local shown: Magazine? = nil
	return {
		update = function(character: Model?, now: number)
			local m = if character then magazineOf(character, now) else nil
			load.setVisible(m ~= nil)
			if m == nil then
				shown = nil
				return
			end
			if shown == nil or shown.rounds ~= m.rounds or shown.holds ~= m.holds then
				loaded.set(tostring(math.floor(m.rounds)))
				loaded.label.TextColor3 = if m.rounds <= 0 then C.warn else C.white
				holds.set(`/{math.floor(m.holds)}`)
				load.plate.setLook(if m.rounds <= m.holds * LOW_SHARE then "hover" else "idle")
			end
			shown = m
			sweep.set(if m.reload then 1 - m.reload else 0)
		end,
		setMode = function() end,
	}
end

function Ammo.new(gui: Instance, layout: HudLayout.Layout, pad: Pad.Pad): Ammo
	local box = layout.ammo
	if box then
		return buildPlate(gui, layout, box)
	end
	return buildLoad(layout, pad)
end

return Ammo
