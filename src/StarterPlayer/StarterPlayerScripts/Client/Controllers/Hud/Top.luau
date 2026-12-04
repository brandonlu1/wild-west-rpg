--!strict
--[[
	Top: the top of the HUD, as drawn on the HUD plan canvas (2026-12-03).

	  centre  the compass (turns with the camera; a pin points at the
	          objective; a tap opens the Map), then the zone chip and the
	          objective's name and distance under it
	  right   money (dollars, Eagles), the SATCHEL and SETTINGS buttons (on
	          phones they sit under the vitals instead), the tracked quest
	          (a tap opens the Journal); on phones the ammo counter goes here

	Data, from the server's hud bits (ScreenController.claimHud):
	  "Money"        { dollars, eagles }
	  "Compass"      { objective, x, z }   the pin and the distance are worked out here
	  "ZoneStatus"   { zone = "Safe" | "Outlaw" | "Lawless", bounty, marked, protected }
	  "TrackedQuest" { title?, line }

	A private part of Hud.
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Ui = require(script:FindFirstAncestor("Client").Ui)
local Kit = require(script.Parent.Kit)

local C, F = Kit.C, Kit.F

local SPAN = 120 -- degrees of heading across the compass
local POINTS = {
	{ 0, "N" }, { 45, "NE" }, { 90, "E" }, { 135, "SE" },
	{ 180, "S" }, { 225, "SW" }, { 270, "W" }, { 315, "NW" },
}
local METRES_PER_STUD = 0.28 -- Roblox's own conversion
local BANNER_SECONDS = 4 -- the zone chip shows big this long after a border
local ZONES = {
	Safe = { name = "SAFE GROUND", rule = "No fighting", state = "safe" },
	Outlaw = { name = "OUTLAW LAND", rule = "Outlaws can be attacked", state = nil },
	Lawless = { name = "LAWLESS", rule = "Anyone can be attacked", state = "lawless" },
}

export type Top = {
	right: Frame, -- the right column; Hud parents the ammo counter into it on phones
	buttons: Frame, -- SATCHEL and SETTINGS; Hud moves them under the vitals on phones
	update: (now: number) -> (), -- now: os.clock()
	setMoney: (data: any?) -> (),
	setObjective: (data: any?) -> (),
	setZone: (data: any?) -> (),
	setQuest: (data: any?) -> (),
}

local Top = {}

-- -180..180: how far `bearing` is to the right of `heading`.
local function across(bearing: number, heading: number): number
	return (bearing - heading + 180) % 360 - 180
end

-- Compass bearing of a flat direction: 0 is north (-Z), 90 east (+X).
local function bearingOf(x: number, z: number): number
	return math.deg(math.atan2(x, -z)) % 360
end

function Top.build(parent: Instance, phone: boolean, actions: { openSatchel: (tab: string?) -> () }): Top
	local keyboard = UserInputService.KeyboardEnabled

	-- The compass --------------------------------------------------------------
	local centre = Kit.frame(parent, "Centre")
	centre.AnchorPoint = Vector2.new(0.5, 0)
	centre.Position = UDim2.new(0.5, 0, 0, 8)
	Kit.list(centre, false, 8, Enum.HorizontalAlignment.Center)

	local compass = Instance.new("TextButton")
	compass.Name = "Compass"
	compass.Text = ""
	compass.AutoButtonColor = false
	compass.BackgroundTransparency = 1
	-- phones: narrow enough to sit between the vitals and the money on a
	-- 667 px wide landscape screen
	compass.Size = UDim2.fromOffset(if phone then 180 else 400, 34)
	compass.LayoutOrder = 1
	compass.Parent = centre
	Ui.Face.paint(compass, "compass", 0)
	compass.Activated:Connect(function()
		actions.openSatchel("Map")
	end)

	local strip = Instance.new("Frame")
	strip.Name = "Strip"
	strip.BackgroundTransparency = 1
	strip.Position = UDim2.fromOffset(8, 0)
	strip.Size = UDim2.new(1, -16, 1, 0)
	strip.ClipsDescendants = true
	strip.ZIndex = 2
	strip.Parent = compass
	local letters: { { bearing: number, label: TextLabel } } = {}
	for _, point in POINTS do
		local main = #point[2] == 1
		local l = Kit.label(strip, point[2], F.number, if main then 15 else 13, if point[2] == "N" then C.sun else C.textOnInk)
		l.AnchorPoint = Vector2.new(0.5, 0.5)
		l.TextTransparency = if main then 0 else 0.35
		table.insert(letters, { bearing = point[1], label = l })
	end

	local pin = Instance.new("Frame")
	pin.Name = "Pin"
	pin.BackgroundTransparency = 1
	pin.AnchorPoint = Vector2.new(0.5, 0.5)
	pin.Size = UDim2.fromOffset(12, 12)
	pin.Rotation = 45
	pin.ZIndex = 3
	pin.Visible = false
	pin.Parent = compass
	Ui.Face.paint(pin, "compassPin", 0)

	-- The zone chip and the objective under the compass.
	-- side by side; stacked on phones, where the row would reach the corners
	local chips = Kit.frame(centre, "Chips", 2)
	Kit.list(chips, not phone, if phone then 4 else 8, Enum.HorizontalAlignment.Center, Enum.VerticalAlignment.Center)

	local zoneChip, zoneBody, zoneFace = Kit.plate(chips, "Zone", "zoneChip", 1)
	Kit.pad(zoneBody, 10, 3)
	zoneChip.Visible = false
	local zoneText = Kit.label(zoneBody, "Text", F.number, 12, C.textOnInk)
	zoneText.RichText = true

	local goal, goalBody = Kit.plate(chips, "Objective", "hudPlate", 2)
	Kit.pad(goalBody, 10, 3)
	goal.Visible = false
	local goalText = Kit.label(goalBody, "Text", F.number, 12, C.textOnInk)
	goalText.RichText = true

	-- The right column ---------------------------------------------------------
	local right = Kit.frame(parent, "Right")
	right.AnchorPoint = Vector2.new(1, 0)
	right.Position = UDim2.new(1, -24, 0, 8)
	Kit.list(right, false, 10, Enum.HorizontalAlignment.Right)

	local money = Kit.frame(right, "Money", 1)
	Kit.list(money, true, 8)
	money.Visible = false
	local function moneyPlate(name: string, order: number): (GuiObject, Frame)
		local plate, body = Kit.plate(money, name, "hudPlate", order, false, if phone then 96 else 120)
		Kit.pad(body, 10, 7)
		Kit.list(body, true, 6, nil, Enum.VerticalAlignment.Center)
		return plate, body
	end
	local dollarsPlate, dollarsBody = moneyPlate("Dollars", 1)
	Kit.label(dollarsBody, "Sign", F.number, 16, C.sun, 1).Text = "$"
	local dollars = Kit.label(dollarsBody, "Amount", F.number, 16, C.textOnInk, 2)
	local eaglesPlate, eaglesBody = moneyPlate("Eagles", 2)
	local eagles = Kit.label(eaglesBody, "Amount", F.number, 16, C.starsteel, 1)
	Kit.label(eaglesBody, "Word", F.number, 11, C.starsteel, 2).Text = "EAGLES"

	-- SATCHEL and SETTINGS (the Satchel's Settings tab).
	local buttons = Kit.frame(right, "Buttons", 2)
	Kit.list(buttons, true, 8)
	local function button(text: string, order: number, key: string?)
		local b = Ui.Surfaces.button(buttons, {
			text = text,
			kind = "secondary",
			size = Vector2.new(if phone then 104 else 124, if phone then 48 else 36),
			layoutOrder = order,
		})
		b.label.TextSize = 13
		if key and keyboard then
			b.label.Size = UDim2.new(1, -30, 1, -4)
			local cap = Instance.new("Frame")
			cap.Name = "Key"
			cap.BackgroundTransparency = 1
			cap.AnchorPoint = Vector2.new(1, 0.5)
			cap.Position = UDim2.new(1, -8, 0.5, -2)
			cap.Size = UDim2.fromOffset(28, 18)
			cap.ZIndex = 2
			cap.Parent = b.button
			Ui.Face.paint(cap, "slotKey", 0)
			local capText = Kit.label(cap, "Text", F.number, 11, C.textOnInk)
			capText.AnchorPoint = Vector2.new(0.5, 0.5)
			capText.Position = UDim2.fromScale(0.5, 0.5)
			capText.Text = key
		end
		return b
	end
	button("Satchel", 1, "Tab").Activated:Connect(function()
		actions.openSatchel(nil)
	end)
	button("Settings", 2, nil).Activated:Connect(function()
		actions.openSatchel("Settings")
	end)

	-- The tracked quest: a tap opens the Journal.
	local questPlate, questBody = Kit.plate(right, "Quest", "hudPlateSoft", 3, true, if phone then 200 else 248)
	local quest = questPlate :: TextButton
	quest.Visible = false
	Kit.pad(questBody, 12, 7)
	Kit.list(questBody, false, 2)
	local questTitle = Kit.label(questBody, "Title", F.heading, 13, C.sun, 1)
	local questLine = Kit.label(questBody, "Line", F.body, 13, C.textOnInk, 2)
	for _, l in { questTitle, questLine } do
		l.AutomaticSize = Enum.AutomaticSize.Y
		l.Size = UDim2.new(1, 0, 0, 0)
		l.TextWrapped = true
		l.TextXAlignment = Enum.TextXAlignment.Left
	end
	quest.Activated:Connect(function()
		actions.openSatchel("Journal")
	end)

	-- State --------------------------------------------------------------------
	local objective: { name: string, x: number, z: number }? = nil
	local zoneNow: string? = nil
	local bannerUntil = 0

	local top = { right = right, buttons = buttons }

	function top.update(now: number)
		local camera = Workspace.CurrentCamera
		if camera == nil then
			return
		end
		local look = camera.CFrame.LookVector
		local heading = bearingOf(look.X, look.Z)
		for _, letter in letters do
			local d = across(letter.bearing, heading)
			letter.label.Visible = math.abs(d) <= SPAN / 2
			letter.label.Position = UDim2.fromScale(0.5 + d / SPAN, 0.5)
		end

		local character = Players.LocalPlayer.Character
		local root = character and character.PrimaryPart
		if objective and root then
			local dx, dz = objective.x - root.Position.X, objective.z - root.Position.Z
			local d = math.clamp(across(bearingOf(dx, dz), heading), -SPAN / 2, SPAN / 2)
			pin.Visible = true
			pin.Position = UDim2.new(0.5 + d / SPAN * (1 - 16 / compass.Size.X.Offset), 0, 0, 0)
			local metres = math.sqrt(dx * dx + dz * dz) * METRES_PER_STUD
			local rounded = if metres < 100 then math.floor(metres + 0.5) else math.floor(metres / 10 + 0.5) * 10
			goalText.Text = `{Kit.escape(objective.name)}  <font color="#F2C14E">{Kit.commas(rounded)} m</font>`
			goal.Visible = true
		else
			pin.Visible = false
			goal.Visible = false
		end

		zoneText.TextSize = if now < bannerUntil then 18 else 12
	end

	function top.setMoney(data: any?)
		local d = if type(data) == "table" then Kit.num(data.dollars) else nil
		local e = if type(data) == "table" then Kit.num(data.eagles) else nil
		money.Visible = d ~= nil or e ~= nil
		dollarsPlate.Visible = d ~= nil
		eaglesPlate.Visible = e ~= nil
		dollars.Text = if d then Kit.commas(d) else ""
		eagles.Text = if e then Kit.commas(e) else ""
	end

	function top.setObjective(data: any?)
		local x = if type(data) == "table" then Kit.num(data.x) else nil
		local z = if type(data) == "table" then Kit.num(data.z) else nil
		if x and z and type(data) == "table" and data.objective ~= nil then
			objective = { name = tostring(data.objective), x = x, z = z }
		else
			objective = nil
		end
	end

	function top.setZone(data: any?)
		local name = if type(data) == "table" and type(data.zone) == "string" then data.zone else nil
		local zone = if name then ZONES[name] else nil
		zoneChip.Visible = zone ~= nil
		if zone == nil or type(data) ~= "table" then
			zoneNow = nil
			return
		end
		if zoneNow ~= nil and zoneNow ~= name then
			bannerUntil = os.clock() + BANNER_SECONDS
		end
		zoneNow = name
		zoneFace:set(zone.state)
		-- phones: the zone's name only, the rule would reach the corners
		local words = if phone then `<b>{zone.name}</b>` else `<b>{zone.name}</b>  {zone.rule}`
		local bounty = Kit.num(data.bounty)
		if bounty and bounty > 0 then
			words ..= `, your bounty <font color="#F2C14E">${Kit.commas(bounty)}</font>`
		end
		if data.marked == true then
			words ..= ", carrying loot"
		end
		if data.protected == true then
			words ..= ", protected"
		end
		zoneText.Text = words
	end

	function top.setQuest(data: any?)
		local line = if type(data) == "table" and data.line ~= nil then tostring(data.line) else nil
		quest.Visible = line ~= nil
		local title = if type(data) == "table" and data.title ~= nil then tostring(data.title) else nil
		questTitle.Visible = title ~= nil
		questTitle.Text = title or ""
		questLine.Text = line or ""
	end

	return top :: any
end

return Top
