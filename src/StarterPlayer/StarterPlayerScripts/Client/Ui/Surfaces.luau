--!strict
--[[
	Surfaces: the UI's building blocks. Screens use these and nothing lower.

	Each one lays out its pieces and paints them from Skin rows (via Face), so
	what a surface looks like is decided in Skin.luau and its layout here.
	Swapping the art never touches a screen.

	  Surfaces.slot(parent, opts)        hotbar slot: icon, key cap, name tab,
	                                     cooldown shade, rarity band, lit state
	  Surfaces.bar(parent, opts)         a value bar (your health): fill, the
	                                     white chunk lost that snaps away, star
	  Surfaces.bossBar(parent, opts)     a boss's name over its long enemy bar
	  Surfaces.panel(parent, opts)       a menu window: paper body, leather
	                                     header with the title, close button
	  Surfaces.button(parent, opts)      a pressable button: primary,
	                                     secondary, danger, disabled
	  Surfaces.touchButton(parent, opts) a round phone button
	  Surfaces.titleCard(parent, opts)   HIGH NOON style card with speed lines

	Motion follows the VFX rule: flashes snap off instead of fading, presses
	and "ready" punch with a quick scale.
]]

local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Face = require(script.Parent.Face)
local Icons = require(script.Parent.Icons)
local Tokens = require(script.Parent.Tokens)

local Surfaces = {}

local T = Tokens.time
local C = Tokens.colour

local function text(parent: Instance, name: string, font: Font, size: number, colour: Color3, z: number): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.FontFace = font
	l.TextSize = size
	l.TextColor3 = colour
	l.ZIndex = z
	l.Size = UDim2.fromScale(1, 1)
	l.Parent = parent
	return l
end

local function outline(l: TextLabel, thickness: number?)
	local s = Instance.new("UIStroke")
	s.Color = C.ink
	s.Thickness = thickness or 2
	s.LineJoinMode = Enum.LineJoinMode.Miter
	s.Parent = l
end

-- A label that sizes itself to its text plus `px` each side; its parent
-- (AutomaticSize X) then wraps it. The padding has to sit in the label: on
-- the auto-sized parent it widens the parent but doesn't move the text.
local function sidePadding(l: TextLabel, px: number)
	l.AutomaticSize = Enum.AutomaticSize.X
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, px)
	pad.PaddingRight = UDim.new(0, px)
	pad.Parent = l
end

local function holder(parent: Instance, name: string, z: number): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	f.ZIndex = z
	f.Parent = parent
	return f
end

-- A quick scale punch: to `peak`, then back to 1.
local function punch(scale: UIScale, peak: number)
	scale.Scale = peak
	TweenService:Create(scale, TweenInfo.new(T.pop, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

-- Presses shrink the button while held.
local function pressable(button: GuiButton, scale: UIScale, onDown: (() -> ())?, onUp: (() -> ())?)
	button.InputBegan:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			scale.Scale = 0.94
			if onDown then
				onDown()
			end
		end
	end)
	button.InputEnded:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			punch(scale, 1.04)
			if onUp then
				onUp()
			end
		end
	end)
end

-- Slot ---------------------------------------------------------------------------

export type SlotOptions = {
	name: string,
	icon: string?, -- Skin.icons name; defaults to `name`
	key: string?, -- the key cap ("1", "Q"); nil hides it
	size: Vector2?,
	layoutOrder: number?,
}

function Surfaces.slot(parent: Instance, opts: SlotOptions)
	local size = opts.size or Tokens.size.slot
	local button = Instance.new("TextButton")
	button.Name = opts.name .. "Slot"
	button.Text = ""
	button.AutoButtonColor = false
	button.BackgroundTransparency = 1
	button.Size = UDim2.fromOffset(size.X, size.Y)
	button.LayoutOrder = opts.layoutOrder or 0
	button.Parent = parent

	-- Everything sits in `lift` so the lit slot can rise without moving the
	-- button's own box (a UIListLayout places the button).
	local lift = holder(button, "Lift", 1)
	lift.Size = UDim2.fromScale(1, 1)
	local scale = Instance.new("UIScale")
	scale.Parent = lift

	local face = Face.paint(lift, "slot", 0)

	local iconBox = holder(lift, "IconBox", 2)
	iconBox.AnchorPoint = Vector2.new(0.5, 0.5)
	iconBox.Position = UDim2.fromScale(0.5, 0.45)
	iconBox.Size = UDim2.fromScale(0.62, 0.62)

	local rarityBand = holder(lift, "Rarity", 3)
	rarityBand.Position = UDim2.fromOffset(4, 4)
	rarityBand.Size = UDim2.new(1, -8, 0, 4)
	rarityBand.Visible = false
	local rarity = Face.paint(rarityBand, "slotRarity", 0)

	-- While cooling: the whole slot dims, and a darker shade over it drains
	-- from the top down (it clips to the slot).
	local dim = holder(lift, "Dim", 4)
	dim.Size = UDim2.fromScale(1, 1)
	dim.Visible = false
	Face.paint(dim, "slotDim", 0)
	local shadeClip = holder(lift, "ShadeClip", 5)
	shadeClip.Size = UDim2.fromScale(1, 1)
	shadeClip.ClipsDescendants = true
	local shade = holder(shadeClip, "Shade", 0)
	shade.AnchorPoint = Vector2.new(0, 1)
	shade.Position = UDim2.fromScale(0, 1)
	shade.Size = UDim2.fromScale(1, 0)
	Face.paint(shade, "slotShade", 0)
	local seconds = text(lift, "Seconds", Tokens.font.number, 24, C.textOnInk, 6)
	seconds.Position = UDim2.fromScale(0, -0.05)
	seconds.Visible = false
	outline(seconds, 2.5)

	local flash = holder(lift, "Flash", 7)
	flash.Size = UDim2.fromScale(1, 1)
	flash.Visible = false
	Face.paint(flash, "slotFlash", 0)

	local keyCap: Frame? = nil
	if opts.key then
		local cap = holder(lift, "Key", 8)
		cap.AnchorPoint = Vector2.new(0.5, 0.5)
		cap.Position = UDim2.fromOffset(6, 6)
		cap.Size = UDim2.fromOffset(22, 22)
		Face.paint(cap, "slotKey", 0)
		local k = text(cap, "Letter", Tokens.font.number, 14, C.textOnInk, 1)
		k.Text = opts.key
		keyCap = cap
	end

	local tab = holder(lift, "NameTab", 8)
	tab.AnchorPoint = Vector2.new(0.5, 0.5)
	tab.Position = UDim2.fromScale(0.5, 1)
	tab.AutomaticSize = Enum.AutomaticSize.X
	tab.Size = UDim2.fromOffset(0, 18)
	Face.paint(tab, "slotName", 0)
	local nameLabel = text(tab, "Name", Tokens.font.heading, 11, C.textOnInk, 1)
	nameLabel.Size = UDim2.fromScale(0, 1)
	nameLabel.Text = string.upper(opts.name)
	sidePadding(nameLabel, 7)

	Icons.paint(iconBox, opts.icon or opts.name)
	pressable(button, scale)

	local slot = {
		button = button,
		face = face,
		keyCap = keyCap,
	}
	local lit = false
	local wasCooling = false
	local iconName = opts.icon or opts.name

	function slot.setName(name: string)
		local upper = string.upper(name)
		if nameLabel.Text ~= upper then
			nameLabel.Text = upper
		end
	end

	function slot.setIcon(name: string)
		if name ~= iconName then
			iconName = name
			Icons.paint(iconBox, name)
		end
	end

	-- nil hides the band. Rarity always shows with the name tab too, so the
	-- colour never carries it alone.
	function slot.setRarity(name: string?)
		rarityBand.Visible = name ~= nil
		if name then
			rarity:set(name)
		end
	end

	function slot.setLit(on: boolean)
		if on == lit then
			return
		end
		lit = on
		face:set(if on then "lit" else nil)
		lift.Position = UDim2.fromOffset(0, if on then -4 else 0)
	end

	-- `left` seconds of `total`. Going from cooling to ready snaps a white
	-- flash on for one beat and punches the slot.
	function slot.setCooldown(left: number, total: number)
		local cooling = left > 0 and total > 0
		shade.Size = UDim2.fromScale(1, if cooling then math.clamp(left / total, 0, 1) else 0)
		dim.Visible = cooling
		seconds.Visible = cooling
		if cooling then
			local t = if left >= 10 then tostring(math.ceil(left)) else string.format("%.1f", left)
			if seconds.Text ~= t then
				seconds.Text = t
			end
		elseif wasCooling then
			flash.Visible = true
			punch(scale, 1.12)
			task.delay(T.flash, function()
				flash.Visible = false
			end)
		end
		wasCooling = cooling
	end

	function slot.setVisible(on: boolean)
		button.Visible = on
	end

	return slot
end

-- Bar ----------------------------------------------------------------------------

export type BarOptions = {
	name: string,
	width: number,
	height: number?,
	star: boolean?, -- the sheriff's star on the left end
	showNumbers: boolean?,
	lowAt: number?, -- fraction under which the fill turns to its "low" state
	fill: string?, -- the Skin row the fill is painted from (default "barFill"; an enemy's is "barFillEnemy")
}

function Surfaces.bar(parent: Instance, opts: BarOptions)
	local height = opts.height or 18
	local root = holder(parent, opts.name, 1)
	root.Size = UDim2.fromOffset(opts.width, height)

	Face.paint(root, "barTrack", 0)
	local inner = holder(root, "Inner", 1)
	inner.Position = UDim2.fromOffset(3, 3)
	inner.Size = UDim2.new(1, -6, 1, -6)
	inner.ClipsDescendants = true

	local chunk = holder(inner, "Chunk", 1)
	chunk.Size = UDim2.fromScale(1, 1)
	Face.paint(chunk, "barChunk", 0)
	local fill = holder(inner, "Fill", 2)
	fill.Size = UDim2.fromScale(1, 1)
	local fillFace = Face.paint(fill, opts.fill or "barFill", 0)

	local numbers: TextLabel? = nil
	if opts.showNumbers then
		local l = text(root, "Numbers", Tokens.font.number, height - 2, C.textOnInk, 3)
		l.Position = UDim2.fromOffset(-8, 0)
		l.TextXAlignment = Enum.TextXAlignment.Right
		outline(l, 1.5)
		numbers = l
	end

	if opts.star then
		local star = holder(root, "Star", 4)
		star.AnchorPoint = Vector2.new(0.5, 0.5)
		star.Position = UDim2.fromScale(0, 0.5)
		star.Size = UDim2.fromOffset(height + 18, height + 18)
		Icons.paint(star, "star")
		-- The fill starts past the star's right half.
		local under = math.floor(height * 0.6)
		inner.Position = UDim2.fromOffset(3 + under, 3)
		inner.Size = UDim2.new(1, -6 - under, 1, -6)
	end

	local shown = 1
	local chunkToken = 0
	local forced: string? = nil -- a state held by setState
	local low = false
	local bar = { root = root }

	-- The fill jumps at once; the white chunk of what was lost holds for a
	-- moment and then snaps away (no shrinking, no fade).
	function bar.set(value: number, max: number)
		local f = if max > 0 then math.clamp(value / max, 0, 1) else 0
		if numbers then
			numbers.Text = `{math.ceil(value)}`
		end
		low = f <= (opts.lowAt or 0.3)
		fillFace:set(forced or (if low then "low" else nil))
		if f == shown then
			return
		end
		fill.Size = UDim2.fromScale(f, 1)
		if f < shown then
			chunkToken += 1
			local mine = chunkToken
			task.delay(0.35, function()
				if chunkToken == mine then
					chunk.Size = UDim2.fromScale(shown, 1)
				end
			end)
		else
			chunk.Size = UDim2.fromScale(f, 1)
		end
		shown = f
	end

	-- Holds the fill in one of its Skin row's states (an energy bar's
	-- "winded"); nil goes back to following the value.
	function bar.setState(state: string?)
		forced = state
		fillFace:set(state or (if low then "low" else nil))
	end

	return bar
end

export type BossBarOptions = { title: string, width: number }

-- A boss's health across the top of the screen: its name over a long enemy
-- bar. bar.set(value, max) as Surfaces.bar; bar.root to place or hide it.
function Surfaces.bossBar(parent: Instance, opts: BossBarOptions)
	local root = holder(parent, "BossBar", 1)
	-- Where it sits, with the HUD (Controllers/Hud) round it: under the
	-- compass and the zone chip; on phones, whose top is full (vitals,
	-- compass, money), just above the hotbar.
	if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		root.AnchorPoint = Vector2.new(0.5, 1)
		root.Position = UDim2.new(0.5, 0, 1, -116)
	else
		root.AnchorPoint = Vector2.new(0.5, 0)
		root.Position = UDim2.new(0.5, 0, 0, 92)
	end
	root.Size = UDim2.fromOffset(opts.width, 52)
	local title = text(root, "Title", Tokens.font.title, Tokens.size.text.heading, C.textOnInk, 3)
	title.Size = UDim2.new(1, 0, 0, 24)
	title.Text = string.upper(opts.title)
	outline(title, 2)
	local inner = Surfaces.bar(root, { name = "Health", width = opts.width, height = 22, fill = "barFillEnemy", lowAt = 0.25 })
	inner.root.Position = UDim2.fromOffset(0, 28)
	return { root = root, set = inner.set }
end

-- Panel and buttons -----------------------------------------------------------------

export type ButtonOptions = {
	text: string,
	kind: ("primary" | "secondary" | "danger")?,
	size: Vector2?,
	layoutOrder: number?,
}

function Surfaces.button(parent: Instance, opts: ButtonOptions)
	local size = opts.size or Vector2.new(160, 46)
	local button = Instance.new("TextButton")
	button.Name = opts.text .. "Button"
	button.Text = ""
	button.AutoButtonColor = false
	button.BackgroundTransparency = 1
	button.Size = UDim2.fromOffset(size.X, size.Y)
	button.LayoutOrder = opts.layoutOrder or 0
	button.Parent = parent
	local scale = Instance.new("UIScale")
	scale.Parent = button

	local kind = if opts.kind == "primary" then nil else opts.kind
	local face = Face.paint(button, "button", 0)
	face:set(kind)
	local label = text(button, "Label", Tokens.font.heading, 18, if kind == nil then C.ink else C.textOnInk, 1)
	label.Size = UDim2.new(1, 0, 1, -4)
	label.Text = string.upper(opts.text)
	if kind ~= nil then
		outline(label, 1.5)
	end

	local enabled = true
	pressable(button, scale, function()
		if enabled and kind == nil then
			face:set("pressed")
		end
	end, function()
		if enabled then
			face:set(kind)
		end
	end)

	local handle = { button = button, label = label, Activated = button.Activated }
	function handle.setEnabled(on: boolean)
		enabled = on
		button.Active = on
		face:set(if on then kind else "disabled")
	end
	return handle
end

export type PanelOptions = { title: string, size: Vector2 }

function Surfaces.panel(parent: Instance, opts: PanelOptions)
	local root = holder(parent, opts.title .. "Panel", 1)
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Position = UDim2.fromScale(0.5, 0.5)
	root.Size = UDim2.fromOffset(opts.size.X, opts.size.Y)
	Face.paint(root, "panel", 0)

	local header = holder(root, "Header", 2)
	header.AnchorPoint = Vector2.new(0.5, 0.5)
	header.Position = UDim2.fromScale(0.5, 0)
	header.AutomaticSize = Enum.AutomaticSize.X
	header.Size = UDim2.fromOffset(0, 40)
	Face.paint(header, "panelHeader", 0)
	local title = text(header, "Title", Tokens.font.title, Tokens.size.text.heading, C.textOnInk, 1)
	title.Size = UDim2.new(0, 0, 1, -3)
	title.Text = string.upper(opts.title)
	sidePadding(title, 26)
	outline(title, 1.5)

	local close = Instance.new("TextButton")
	close.Name = "Close"
	close.Text = ""
	close.AutoButtonColor = false
	close.BackgroundTransparency = 1
	close.AnchorPoint = Vector2.new(0.5, 0.5)
	close.Position = UDim2.new(1, -6, 0, 6)
	close.Size = UDim2.fromOffset(38, 38)
	close.ZIndex = 3
	close.Parent = root
	local closeScale = Instance.new("UIScale")
	closeScale.Parent = close
	local closeFace = Face.paint(close, "button", 0)
	closeFace:set("danger")
	local x = holder(close, "X", 1)
	x.AnchorPoint = Vector2.new(0.5, 0.5)
	x.Position = UDim2.new(0.5, 0, 0.5, -2)
	x.Size = UDim2.fromOffset(18, 18)
	Icons.paint(x, "close")
	pressable(close, closeScale)

	local content = holder(root, "Content", 2)
	content.Position = UDim2.fromOffset(22, 38)
	content.Size = UDim2.new(1, -44, 1, -60)

	return { root = root, content = content, close = close, title = title }
end

-- Touch button -----------------------------------------------------------------------

export type TouchOptions = { name: string, text: string, size: number? }

function Surfaces.touchButton(parent: Instance, opts: TouchOptions)
	local size = opts.size or Tokens.size.touch
	local button = Instance.new("TextButton")
	button.Name = opts.name .. "Button"
	button.Text = ""
	button.AutoButtonColor = false
	button.BackgroundTransparency = 1
	button.Size = UDim2.fromOffset(size, size)
	button.Parent = parent
	local scale = Instance.new("UIScale")
	scale.Parent = button
	local face = Face.paint(button, "touch", 0)
	local label = text(button, "Label", Tokens.font.number, 15, C.textOnInk, 1)
	label.Text = opts.text
	outline(label, 1.5)

	local lit = false
	pressable(button, scale, function()
		face:set("pressed")
	end, function()
		face:set(if lit then "lit" else nil)
	end)

	local handle = { button = button }
	function handle.setLit(on: boolean)
		lit = on
		face:set(if on then "lit" else nil)
	end
	return handle
end

-- Title card -----------------------------------------------------------------------------

export type CardOptions = { text: string, sub: string? }

-- A slanted ink card with the title in sun yellow and speed lines running
-- behind it. card.play(seconds) slams it in, keeps the lines moving and
-- snaps it away; until then it sits still (the gallery shows it that way).
function Surfaces.titleCard(parent: Instance, opts: CardOptions)
	local root = holder(parent, "TitleCard", 10)
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Position = UDim2.fromScale(0.5, 0.4)
	root.Size = UDim2.fromOffset(460, 96)
	root.Rotation = -4
	local scale = Instance.new("UIScale")
	scale.Parent = root

	local streaks = {}
	for i, spec in { { -0.18, 0.18, 260 }, { 0.72, 0.55, 300 }, { -0.1, 0.92, 200 } } do
		local s = holder(root, "Streak" .. i, 0)
		s.AnchorPoint = Vector2.new(0, 0.5)
		s.Position = UDim2.fromScale(spec[1], spec[2])
		s.Size = UDim2.fromOffset(spec[3], 5)
		Face.paint(s, "cardStreak", 0)
		table.insert(streaks, s)
	end
	Face.paint(root, "card", 1)

	local title = text(root, "Title", Tokens.font.title, Tokens.size.text.title, C.sun, 3)
	title.Size = UDim2.new(1, 0, 1, if opts.sub then -22 else 0)
	title.Text = string.upper(opts.text)
	outline(title, 3)
	if opts.sub then
		local sub = text(root, "Sub", Tokens.font.heading, 15, C.textOnInk, 3)
		sub.AnchorPoint = Vector2.new(0, 1)
		sub.Position = UDim2.new(0, 0, 1, -8)
		sub.Size = UDim2.new(1, 0, 0, 18)
		sub.Text = string.upper(opts.sub)
	end

	local card = { root = root }
	function card.play(seconds: number)
		root.Visible = true
		scale.Scale = 1.5
		TweenService:Create(scale, TweenInfo.new(T.pop, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		local started = os.clock()
		local conn
		conn = RunService.RenderStepped:Connect(function()
			local t = os.clock() - started
			for i, s in streaks do
				local speed = 0.9 + i * 0.35
				s.Position = UDim2.fromScale(((t * speed + i * 0.37) % 1.4) - 0.6, s.Position.Y.Scale)
			end
			if t >= seconds then
				conn:Disconnect()
				root.Visible = false -- snaps off
			end
		end)
	end
	return card
end

return Surfaces
