--[[
	TestKitController (client)
	Try every weapon and tool clip one at a time, from the test racks beside
	the WeaponStand (Server TestRack; user, 2026-12-02: "put the tools and
	weapons and stuff in the weapons stand in our test world so i can test
	them individually").

	Take an item from a rack (G) and:
	  - its clips load on your character (ids from Config.Library) and its
	    idle loops, if it has one
	  - its props (Tables.TestKit: the review reel's box shapes) follow each
	    clip's timeline: in a hand, on the body, put down on the ground,
	    hidden, exactly when the reel shows them
	  - a panel lists every clip: a button plays it (a looping clip plays
	    until it is pressed again)
	  - a click (R2 on a gamepad) is the item's main move: a combo steps
	    through its clips while the clicks keep coming (knife: slash left,
	    slash right, jump spin into the ground stab), and in the air it is
	    the air move if there is one (knife: the plunging air stab, held
	    until you land)
	  - shots get a short muzzle flame and gunsmoke, throws send the prop
	    flying (plain and realistic, no flashes)
	  - swings throw wind (SwingWind, a private part: battleground lines,
	    a whoosh and a camera kick on every knife, fist and pick swing, dust
	    and cracks where a blow hits the ground; numbers and timings in
	    Shared.Tables.SwingWind)
	G at the same rack slot, X, or the panel's PUT BACK / close puts it back.

	Everything here is this client's own: the props and effects only you see,
	nothing is saved or given (the clips replicate like any animation on
	your own character). Pistols out (1) or a long gun out (2) keep the
	click for themselves: put them away first.

	The rifle and the shotgun are real long guns now (2026-12-02): their
	rack prompt ("Carry") is the server's (TestRack sets the Player's
	"RackLongGun"), so they are left alone here (LONG_GUNS), and the prompt
	reads "Put back" on the one you carry.
]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local BoxProp = require(ReplicatedStorage.Shared.Util.BoxProp)
local Movement = require(ReplicatedStorage.Shared.Movement)
local TestKit = require(ReplicatedStorage.Shared.Tables.TestKit)
local Ui = require(script.Parent.Parent.Ui)

local SwingWind = require(script.SwingWind)

local TestKitController = {}
TestKitController.Needs = {}

local Config = Movement.Config
local localPlayer = Players.LocalPlayer
local C = Ui.Tokens.colour
local F = Ui.Tokens.font
local rng = Random.new()

local HIP = 3.1924 -- the reel's root height over the ground (ground:x,y,z spots are from it)
local FADE = 0.1 -- seconds a clip fades in and out
local IDLE_WEIGHT = 10 -- the item's idle over the character's own idle
local CHAIN_AT = 0.5 -- how far into a combo clip a buffered click plays the next one
local COMBO_GAP = 0.6 -- seconds after a combo clip ends that a click still chains
local LOAD_WAIT = 10 -- seconds a clip may take to load before its loop flag is given up on
local THROW_SPEED = 48
local THROW_LIFT = 16
-- Rack items that are real long guns (TestRack keeps the same map).
local LONG_GUNS = { rifle = "TrailbossRepeater", shotgun = "MessengerGun" }

local items = {} -- id -> item from TestKit.racks
for _, rack in TestKit.racks do
	for _, item in rack.items do
		items[item.id] = item
	end
end

type Current = { name: string, track: AnimationTrack, lastT: number, combo: boolean, airborne: boolean? }

local held: any = nil -- what is in hand: see take()
local folder: Folder? = nil -- this client's props and effects
local flights = {} -- thrown props: { model, at, velocity, spin, ends }

local function effectsFolder(): Folder
	if folder == nil or folder.Parent == nil then
		local f = Instance.new("Folder")
		f.Name = "TestKitLocal"
		f.Parent = Workspace
		folder = f
	end
	return folder :: Folder
end

local function whereAt(timeline, t: number): string
	local where = "hide"
	for _, key in timeline do
		if t + 1e-6 >= key[1] then
			where = key[2]
		end
	end
	return where
end

local function numbers(text: string): { number }
	local out = {}
	for _, piece in string.split(text, ",") do
		table.insert(out, tonumber(piece) or 0)
	end
	return out
end

-- A hand's grip attachment (Roblox's RightGripAttachment, -Z out of the fist).
local function gripFrame(character: Model, side: string): CFrame?
	local hand = character:FindFirstChild(side .. "Hand")
	if hand == nil or not hand:IsA("BasePart") then
		return nil
	end
	local attachment = hand:FindFirstChild(side .. "GripAttachment")
	if attachment and attachment:IsA("Attachment") then
		return attachment.WorldCFrame
	end
	return hand.CFrame * CFrame.new(0, -0.1578, 0) * CFrame.Angles(math.rad(-90), 0, 0)
end

-- A ground spot from the reel (root space, -Z ahead, the ground at -HIP),
-- fixed in the world the first time the clip puts the prop there.
local function groundFrame(h, key: string, values: { number }): CFrame
	local cached = h.ground[key]
	if cached then
		return cached
	end
	local root: BasePart = h.root
	local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
	if look.Magnitude < 1e-3 then
		look = Vector3.new(0, 0, -1)
	end
	local facing = CFrame.lookAt(root.Position, root.Position + look.Unit)
	local floor = root.Position.Y - root.Size.Y / 2 - h.humanoid.HipHeight
	local spot = facing * Vector3.new(values[1], 0, values[3])
	local frame = CFrame.new(spot.X, floor + values[2] + HIP, spot.Z) * facing.Rotation * CFrame.Angles(0, math.rad(values[4] or 0), 0)
	h.ground[key] = frame
	return frame
end

local function placement(h, name: string, where: string): CFrame?
	if where == "R" or where == "L" then
		return gripFrame(h.character, if where == "R" then "Right" else "Left")
	end
	local head = string.sub(where, 1, 2)
	if head == "R@" or head == "L@" then
		local grip = gripFrame(h.character, if head == "R@" then "Right" else "Left")
		local v = numbers(string.sub(where, 3))
		return grip and grip * CFrame.new(v[1], v[2], v[3]) * BoxProp.angles({ v[4], v[5], v[6] })
	end
	if where == "stow" then
		local stow = TestKit.props[name] and TestKit.props[name].stow
		local part = stow and h.character:FindFirstChild(stow[1])
		if part and part:IsA("BasePart") then
			local p, r = stow[2], stow[3]
			return part.CFrame * CFrame.new(p[1], p[2], p[3]) * BoxProp.angles(r)
		end
		return nil
	end
	if string.sub(where, 1, 7) == "ground:" then
		return groundFrame(h, name .. "|" .. where, numbers(string.sub(where, 8)))
	end
	return nil
end

-- Effects ---------------------------------------------------------------------

local function effectPart(shape: Enum.PartType, size: Vector3, cframe: CFrame, colour: Color3): Part
	local part = Instance.new("Part")
	part.Shape = shape
	part.Size = size
	part.CFrame = cframe
	part.Color = colour
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Parent = effectsFolder()
	return part
end

-- A short flame at the muzzle and a few puffs of gunsmoke drifting off.
local function muzzle(tip: CFrame, big: boolean)
	local k = if big then 1.7 else 1
	local length = 0.55 * k
	local flame = effectPart(Enum.PartType.Block, Vector3.new(0.2 * k, 0.2 * k, length), tip * CFrame.new(0, 0, -length / 2), Color3.fromRGB(255, 176, 74))
	flame.Material = Enum.Material.Neon
	flame.Transparency = 0.15
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 190, 110)
	light.Brightness = 3
	light.Range = 12
	light.Parent = flame
	task.delay(0.05, flame.Destroy, flame)

	local ahead = tip.LookVector
	for _ = 1, if big then 8 else 5 do
		local start = tip.Position + ahead * rng:NextNumber(0.1, 0.5) + rng:NextUnitVector() * 0.1
		local grey = rng:NextInteger(176, 214)
		local puff = effectPart(Enum.PartType.Ball, Vector3.one * 0.35 * k, CFrame.new(start), Color3.fromRGB(grey, grey - 2, grey - 8))
		puff.Material = Enum.Material.SmoothPlastic
		puff.Transparency = 0.35
		local seconds = rng:NextNumber(1.0, 1.6)
		local goal = {
			Size = Vector3.one * rng:NextNumber(1.2, 2.2) * k,
			Transparency = 1,
			Position = start + ahead * rng:NextNumber(0.6, 2.2) * k + Vector3.new(0, rng:NextNumber(0.4, 1.4), 0),
		}
		TweenService:Create(puff, TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), goal):Play()
		task.delay(seconds, puff.Destroy, puff)
	end
end

-- A copy of the prop leaves the hand and flies ahead, falls and lands.
local function throw(h, model: Model)
	local copy = model:Clone()
	copy.Parent = effectsFolder()
	local look = h.root.CFrame.LookVector
	table.insert(flights, {
		model = copy,
		at = model:GetPivot(),
		velocity = look * THROW_SPEED + Vector3.new(0, THROW_LIFT, 0),
		spin = math.rad(-720), -- end over end, per second
		ends = os.clock() + 2.5,
		character = h.character,
	})
end

local function fly(dt: number)
	local now = os.clock()
	for i = #flights, 1, -1 do
		local f = flights[i]
		if now > f.ends or f.model.Parent == nil then
			f.model:Destroy()
			table.remove(flights, i)
			continue
		end
		if f.velocity.Magnitude > 0 then
			f.velocity += Vector3.new(0, -Workspace.Gravity * 0.6, 0) * dt
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = { f.character, effectsFolder() }
			local step = f.velocity * dt
			local hit = Workspace:Raycast(f.at.Position, step, params)
			if hit then
				f.at = CFrame.new(hit.Position + hit.Normal * 0.15) * f.at.Rotation
				f.velocity = Vector3.zero
			else
				f.at = (f.at + step) * CFrame.Angles(f.spin * dt, 0, 0)
			end
			f.model:PivotTo(f.at)
		end
	end
end

local function fire(h, event)
	local kind, name = event[2], event[3]
	local model = h.props[name]
	if model == nil then
		return
	end
	if kind == "shot" or kind == "blast" then
		local tip = TestKit.props[name].tip
		muzzle(model:GetPivot() * CFrame.new(tip[1], tip[2], tip[3]), kind == "blast")
	elseif kind == "throw" then
		throw(h, model)
	end
end

-- Playing ---------------------------------------------------------------------

-- A track's Looped set before its animation has loaded is overwritten by the
-- asset's own loop flag when it does (seen 2026-12-05: KnifeSlash1, uploaded
-- looping, swung forever), so it is set again once the clip has loaded.
local function setLooped(track: AnimationTrack, looped: boolean, name: string)
	track.Looped = looped
	if track.Length > 0 then
		return
	end
	task.spawn(function()
		local waited = 0
		while track.Length == 0 and waited < LOAD_WAIT do
			waited += task.wait()
		end
		if track.Length == 0 then
			warn(`[TestKit] {name} did not load in {LOAD_WAIT} s; its loop flag may be the asset's`)
			return
		end
		track.Looped = looped
	end)
end

local panelHint: TextLabel? = nil

local function say(text: string)
	if panelHint then
		panelHint.Text = text
	end
end

local function stopCurrent(h)
	if h.current then
		h.current.track:Stop(FADE)
		h.current = nil
	end
	h.ground = {}
end

local function play(name: string, combo: boolean?)
	local h = held
	local clip = TestKit.clips[name]
	local track = h and h.tracks[name]
	if h == nil or clip == nil or track == nil then
		return
	end
	local current: Current? = h.current
	if current and current.name == name and clip.loop and current.track.IsPlaying then
		stopCurrent(h) -- a looping clip's button again: stop it
		return
	end
	stopCurrent(h)
	track:Play(FADE)
	track:AdjustSpeed(1)
	h.current = { name = name, track = track, lastT = -0.001, combo = combo == true }
	if combo then
		h.comboEnds = os.clock() + clip.length
	end
end

local function primary()
	local h = held
	if h == nil then
		return
	end
	local item = h.item
	if Movement.Equip.isArmed(h.character) then
		say("Holster the pistols first (1), then click.")
		return
	end
	if Movement.LongGun.isOut(h.character) then
		say("Put the long gun away first (2), then click.")
		return
	end
	if item.air and h.humanoid.FloorMaterial == Enum.Material.Air then
		play(item.air)
		return
	end
	local n = #item.primary
	if n == 0 then
		return
	end
	if n == 1 then
		play(item.primary[1])
		return
	end
	local current: Current? = h.current
	local inCombo = current ~= nil and current.combo and current.track.IsPlaying
	if inCombo and current then
		local length = math.max(TestKit.clips[current.name].length, 0.01)
		if current.track.TimePosition / length < CHAIN_AT then
			h.queued = true -- plays the next one at CHAIN_AT
			return
		end
	end
	if inCombo or os.clock() <= h.comboEnds + COMBO_GAP then
		h.step = h.step % n + 1
	else
		h.step = 1
	end
	play(item.primary[h.step], true)
end

local function update(dt: number)
	fly(dt)
	SwingWind.animate(dt)
	local h = held
	if h == nil then
		return
	end
	if h.character.Parent == nil or h.root.Parent == nil then
		TestKitController.putBack()
		return
	end

	local current: Current? = h.current
	if current and not current.track.IsPlaying then
		h.current = nil
		h.ground = {}
		current = nil
	end

	local name, track = nil, nil
	if current then
		name, track = current.name, current.track
	elseif h.idle and h.idle.IsPlaying then
		name, track = h.item.idle, h.idle
	end
	local clip = name and TestKit.clips[name]
	local t = if track then track.TimePosition else 0

	-- Shots and throws that came up since the last frame (before the props
	-- move, so a throw leaves from where the hand last held it).
	local swingLast = t
	if current and clip then
		local last = current.lastT
		swingLast = last
		local wrapped = t < last
		for _, event in clip.events do
			local at = event[1]
			if (not wrapped and at > last and at <= t) or (wrapped and (at > last or at <= t)) then
				fire(h, event)
			end
		end
		current.lastT = t

		-- The air move holds its last pose until the feet are down.
		if current.name == h.item.air then
			local inAir = h.humanoid.FloorMaterial == Enum.Material.Air
			-- The feet coming down during the air move throw the landing's
			-- wind, whether or not the clip had reached its held last pose (a
			-- short hop lands before it does).
			if inAir then
				current.airborne = true
			elseif current.airborne then
				current.airborne = false
				SwingWind.landed(h.swinger, current.name)
			end
			if inAir and t >= clip.length - 0.03 then
				current.track:AdjustSpeed(0)
			elseif not inAir and current.track.Speed == 0 then
				stopCurrent(h)
			end
		end

		-- A click buffered during a combo clip.
		if h.queued and current.combo and t / math.max(clip.length, 0.01) >= CHAIN_AT then
			h.queued = false
			primary()
		end
	elseif h.queued then
		h.queued = false
		primary()
	end

	-- Where each prop is now: from the clip playing, else where the item's
	-- first move starts.
	local shown = {}
	local source = clip or TestKit.clips[h.item.idle or h.item.primary[1] or h.item.clips[1]]
	local at = if clip then t else 0
	if source then
		for _, entry in source.props do
			shown[entry[1]] = whereAt(entry[2], at)
		end
	end
	for propName, model in h.props do
		local where = shown[propName]
		local frame = where and placement(h, propName, where)
		if frame then
			model:PivotTo(frame)
			model.Parent = effectsFolder()
		else
			model.Parent = nil
		end
	end

	-- The wind of a swing, from where the props are now.
	SwingWind.follow(dt, h.swinger, if current then current.name else nil, t, swingLast)
end

-- Panel -----------------------------------------------------------------------

local function label(parent: Instance, text: string, y: number, height: number): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.FontFace = F.body
	l.TextSize = 14
	l.TextColor3 = C.leather
	l.TextWrapped = true
	l.Text = text
	l.Position = UDim2.fromOffset(0, y)
	l.Size = UDim2.new(1, 0, 0, height)
	l.ZIndex = 3
	l.Parent = parent
	return l
end

local function clipLabel(name: string): string
	local clip = TestKit.clips[name]
	return if clip then clip.label else name
end

local function howTo(item): string
	local parts = {}
	if #item.primary > 1 then
		local steps = {}
		for _, name in item.primary do
			table.insert(steps, clipLabel(name))
		end
		table.insert(parts, "Click: " .. table.concat(steps, " > "))
	elseif #item.primary == 1 then
		table.insert(parts, "Click: " .. clipLabel(item.primary[1]))
	end
	if item.air then
		table.insert(parts, "in the air: " .. clipLabel(item.air))
	end
	table.insert(parts, "X: put back")
	return table.concat(parts, "  ·  ")
end

local function buildPanel(item): ScreenGui
	local screen = Instance.new("ScreenGui")
	screen.Name = "TestKit"
	screen.ResetOnSpawn = false
	screen.IgnoreGuiInset = true
	screen.DisplayOrder = 20

	local rows = math.ceil(#item.clips / 2)
	local panel = Ui.Surfaces.panel(screen, { title = item.name, size = Vector2.new(344, 152 + rows * 42) })
	panel.root.AnchorPoint = Vector2.new(0, 0.5)
	panel.root.Position = UDim2.new(0, 24, 0.5, 0)
	local content = panel.content

	panelHint = label(content, howTo(item), 2, 34)

	local grid = Instance.new("Frame")
	grid.Name = "Clips"
	grid.BackgroundTransparency = 1
	grid.Position = UDim2.fromOffset(0, 40)
	grid.Size = UDim2.new(1, 0, 0, rows * 42)
	grid.ZIndex = 3
	grid.Parent = content
	local layout = Instance.new("UIGridLayout")
	layout.CellSize = UDim2.fromOffset(142, 36)
	layout.CellPadding = UDim2.fromOffset(10, 6)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid
	for i, name in item.clips do
		local clip = TestKit.clips[name]
		local button = Ui.Surfaces.button(grid, { text = clip.label, kind = "secondary", size = Vector2.new(142, 36), layoutOrder = i })
		button.label.TextScaled = true
		local limit = Instance.new("UITextSizeConstraint")
		limit.MaxTextSize = 15
		limit.Parent = button.label
		button.Activated:Connect(function()
			play(name)
		end)
	end

	local row = Instance.new("Frame")
	row.Name = "Buttons"
	row.BackgroundTransparency = 1
	row.Position = UDim2.fromOffset(0, 46 + rows * 42)
	row.Size = UDim2.new(1, 0, 0, 44)
	row.ZIndex = 3
	row.Parent = content
	local rowLayout = Instance.new("UIListLayout")
	rowLayout.FillDirection = Enum.FillDirection.Horizontal
	rowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	rowLayout.Padding = UDim.new(0, 12)
	rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rowLayout.Parent = row
	if #item.primary > 0 or item.air then
		local use = Ui.Surfaces.button(row, { text = "Use", kind = "primary", size = Vector2.new(130, 42), layoutOrder = 1 })
		use.Activated:Connect(primary)
	end
	local back = Ui.Surfaces.button(row, { text = "Put back", kind = "danger", size = Vector2.new(130, 42), layoutOrder = 2 })
	back.Activated:Connect(function()
		TestKitController.putBack()
	end)
	panel.close.Activated:Connect(function()
		TestKitController.putBack()
	end)

	screen.Parent = localPlayer:WaitForChild("PlayerGui")
	return screen
end

-- The rack prompts read "Put back" on the slot of the item in hand.
local function relabelPrompts()
	local racks = Workspace:FindFirstChild("TestRacks")
	if racks == nil then
		return
	end
	for _, d in racks:GetDescendants() do
		if d:IsA("ProximityPrompt") then
			local id = d:GetAttribute("TestItem")
			local long = if typeof(id) == "string" then LONG_GUNS[id] else nil
			if long then
				d.ActionText = if localPlayer:GetAttribute("RackLongGun") == long then "Put back" else "Carry"
			else
				d.ActionText = if held and id == held.item.id then "Put back" else "Take"
			end
		end
	end
end

-- Taking and putting back -------------------------------------------------------

function TestKitController.putBack()
	local h = held
	if h == nil then
		return
	end
	held = nil
	SwingWind.clear()
	for _, track in h.tracks do
		track:Stop(FADE)
		task.delay(FADE + 0.05, track.Destroy, track)
	end
	for _, model in h.props do
		model:Destroy()
	end
	if h.gui then
		h.gui:Destroy()
	end
	panelHint = nil
	relabelPrompts()
end

function TestKitController.take(id: string)
	if held and held.item.id == id then
		TestKitController.putBack()
		return
	end
	TestKitController.putBack()
	local item = items[id]
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if item == nil or animator == nil or root == nil then
		return
	end

	local tracks = {}
	local propNames = {}
	for _, name in item.clips do
		local clip = TestKit.clips[name]
		local entry = Config.Library[clip.key]
		if entry == nil then
			warn(`[TestKit] {name} is not in Config.Library; regenerate Tables.TestKit`)
			continue
		end
		local animation = Instance.new("Animation")
		animation.AnimationId = "rbxassetid://" .. entry.id
		local track = animator:LoadAnimation(animation)
		setLooped(track, clip.loop, name)
		tracks[name] = track
		for _, p in clip.props do
			propNames[p[1]] = true
		end
	end
	if item.show then
		propNames[item.show] = true
	end
	local props = {}
	for name in propNames do
		local shape = TestKit.props[name]
		if shape then
			props[name] = BoxProp.build(name, shape)
		end
	end

	held = {
		item = item,
		character = character,
		humanoid = humanoid,
		root = root,
		tracks = tracks,
		props = props,
		idle = item.idle and tracks[item.idle],
		current = nil,
		ground = {},
		step = 0,
		comboEnds = -math.huge,
		queued = false,
		swinger = {
			character = character,
			root = root,
			props = props,
			grip = function(side: string): CFrame?
				return gripFrame(character, side)
			end,
		},
	}
	if held.idle then
		held.idle:Play(0.2, IDLE_WEIGHT)
	end
	held.gui = buildPanel(item)
	relabelPrompts()
end

function TestKitController.init(_registry) end

function TestKitController.start()
	ProximityPromptService.PromptTriggered:Connect(function(prompt, player)
		if player ~= localPlayer then
			return
		end
		local id = prompt:GetAttribute("TestItem")
		if typeof(id) == "string" and items[id] and not LONG_GUNS[id] then
			TestKitController.take(id)
		end
	end)
	localPlayer:GetAttributeChangedSignal("RackLongGun"):Connect(relabelPrompts)

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or held == nil then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.KeyCode == Enum.KeyCode.ButtonR2 then
			primary()
		elseif input.KeyCode == Enum.KeyCode.X then
			TestKitController.putBack()
		end
	end)

	localPlayer.CharacterAdded:Connect(function()
		TestKitController.putBack()
	end)
	RunService.RenderStepped:Connect(update)
end

return TestKitController
