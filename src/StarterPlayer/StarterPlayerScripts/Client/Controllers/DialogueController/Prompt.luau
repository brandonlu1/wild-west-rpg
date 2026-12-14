--!strict
--[[
	DialogueController.Prompt: what floats over a townsperson's head (the
	approved talk screen).
	  The Talk pill: the server's Talk prompt (Style Custom) drawn as a glass
	  pill, its key cap, TALK over the speaker's name, and a tail pointing
	  down at them. Phones show the talk icon in place of a key; a tap or a
	  click talks too.
	  The marker: a gold diamond with ! (a quest to offer) or ? (one to hand
	  in) over the townsfolk the TalkMarks hud bit names. While the pill
	  shows, the marker rides above it; both hide while a talk is up.

	  Prompt.new(playerGui) -> Prompt
	  prompt.setMarks(marks)    { [npc key]: "offer" | "ready" }
	  prompt.setHidden(hidden)
]]

local CollectionService = game:GetService("CollectionService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Rules = require(ReplicatedStorage.Shared.Dialogue)
local TownNpc = require(ReplicatedStorage.Shared.Avatar.TownNpc)
local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local Keys = require(UiFolder.Keys)
local Layout = require(script.Parent.Layout)

local C = Core.C
local F = Core.F
local ART = Core.Art.plate

local GALLERY = "gallery" -- the demo station's rows of every townsperson: no talks there
local PILL_RADIUS = 16
local PILL_EDGE = 4
local PILL_LIFT = Vector3.new(0, 0.5, 0) -- studs between the head and the tail's tip
local TAIL = Vector2.new(16, 9) -- the tail under the pill
local TAIL_GAP = 1 -- px between the pill and its tail
local TAIL_ALPHA = 0.7
local GLOW_ROOM = 24 -- px kept round the pill for its glow
local LEAD_LEFT = 12 -- the key cap's or talk icon's left edge
local WORDS_GAP = 4 -- between TALK and the name
local TALK_TRACKING = Layout.headingTracking(0.12, "capitals")
local HOVER_SCALE = 1.05
local MARK_LIFT = Vector3.new(0, 1, 0) -- studs between the head and the diamond
local MARK_SEEN = 150 -- studs: further off, no marker
local MARK_RADIUS = 7
local MARK_RING = 1 -- px of light gold round the diamond
local MARK_GLOW = 0.6
local MARK_GLOW_SPREAD = 1.3 -- the glow's side over the diamond's bobbing box
local MARK_BOB = 5 -- px
local MARK_GLYPH = Color3.fromHex("1d1609")
local MARK_GOLD = Core.stops({ { 0, "fff0c4" }, { 0.5, "f2d07c" }, { 1, "c99a45" } })
local GLYPHS = { offer = "!", ready = "?" }

export type Prompt = {
	setMarks: (marks: { [string]: Rules.Mark }) -> (),
	setHidden: (hidden: boolean) -> (),
}

type MarkArt = { root: Frame, glyph: TextLabel, bob: Tween }
type Marker = { gui: BillboardGui, art: MarkArt }
type Pill = { gui: BillboardGui, mark: MarkArt }

local Prompt = {}

local function billboard(name: string, size: Vector2): BillboardGui
	local gui = Instance.new("BillboardGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.LightInfluence = 0
	gui.Size = UDim2.fromOffset(size.X, size.Y)
	gui.SizeOffset = Vector2.new(0, 0.5) -- its bottom sits on the spot
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	return gui
end

-- The px square the marker's art (its glow round its bobbing diamond) needs.
local function markRoom(layout: Layout.Layout): number
	local reach = math.ceil(layout.marker * math.sqrt(2)) -- the turned square's width
	return math.ceil((reach + 2 * MARK_BOB) * MARK_GLOW_SPREAD) + 2 * MARK_BOB
end

-- The gold ! or ? diamond, bobbing about `at` in `parent`.
local function markArt(parent: Instance, layout: Layout.Layout, at: UDim2): MarkArt
	local side = layout.marker
	local reach = math.ceil(side * math.sqrt(2))
	local root = Core.frame(parent, "Mark", 1)
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Position = at
	root.Size = UDim2.fromOffset(reach, reach)
	local glow = Core.atlasImage(root, "Glow", Core.Art.roundGlow, 1)
	glow.AnchorPoint = Vector2.new(0.5, 0.5)
	glow.Position = UDim2.fromScale(0.5, 0.5)
	local glowSide = (reach + 2 * MARK_BOB) * MARK_GLOW_SPREAD
	glow.Size = UDim2.fromOffset(glowSide, glowSide)
	glow.ImageColor3 = C.gold
	glow.ImageTransparency = 1 - MARK_GLOW
	-- A leaf-cornered gold square turned on its point, as the shell's plates are cornered.
	local diamond = Core.frame(root, "Diamond", 2)
	diamond.AnchorPoint = Vector2.new(0.5, 0.5)
	diamond.Position = UDim2.fromScale(0.5, 0.5)
	diamond.Size = UDim2.fromOffset(side, side)
	diamond.Rotation = 45
	local face = Core.slice(diamond, ART, "fill", MARK_RADIUS, C.white, 0, 1)
	Core.gradient(face, MARK_GOLD, nil, 45)
	local ringRadius = MARK_RADIUS + MARK_RING
	Core.slice(diamond, ART, "rim", ringRadius, C.goldRim, Core.rimTransparency(1, ringRadius / ART.big, MARK_RING), 2, -MARK_RING)
	local glyph = Core.text(root, "Glyph", { font = F.interHeavy, size = layout.text.markGlyph, colour = MARK_GLYPH, z = 3 }).label
	glyph.Size = UDim2.fromScale(1, 1)
	local info = TweenInfo.new(Layout.READY_PULSE / 2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
	local bob = TweenService:Create(root, info, { Position = at - UDim2.fromOffset(0, MARK_BOB) })
	bob:Play()
	return { root = root, glyph = glyph, bob = bob }
end

-- The Talk pill for one shown prompt, with room above it for the townsperson's marker.
local function pill(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType, layout: Layout.Layout): Pill
	local size = layout.pill
	local text = layout.text
	local room = markRoom(layout)
	local above = math.max(GLOW_ROOM, layout.markAbove + room / 2)
	-- Built at design size and scaled as the HUD is, so it matches the talk screen on any screen.
	local design = Vector2.new(size.X + 2 * GLOW_ROOM, above + size.Y + TAIL_GAP + TAIL.Y + GLOW_ROOM)
	local fitScale = HudLayout.scaleFor(HudLayout.current(), Workspace.CurrentCamera.ViewportSize)
	local gui = billboard("TalkPill", design * fitScale)
	gui.AlwaysOnTop = true
	gui.StudsOffsetWorldSpace = PILL_LIFT
	gui.Adornee = prompt.Parent :: Attachment
	local fit = Core.frame(gui, "Fit", 1)
	fit.AnchorPoint = Vector2.new(0.5, 1)
	fit.Position = UDim2.fromScale(0.5, 1)
	fit.Size = UDim2.fromOffset(design.X, design.Y)
	local fitter = Instance.new("UIScale")
	fitter.Scale = fitScale
	fitter.Parent = fit

	local plate = Core.plate(fit, "Pill", { radius = PILL_RADIUS, edge = PILL_EDGE, button = true, z = 2 })
	local button = plate.root :: TextButton
	-- Anchored on its bottom edge, so it grows away from its tail as the pointer lands on it.
	button.AnchorPoint = Vector2.new(0.5, 1)
	button.Position = UDim2.fromOffset(design.X / 2, above + size.Y)
	button.Size = UDim2.fromOffset(size.X, size.Y)
	-- The tail: the lower half of a turned square, clipped so none of it shows through the glass.
	local tail = Core.frame(fit, "Tail", 1)
	tail.AnchorPoint = Vector2.new(0.5, 0)
	tail.Position = UDim2.fromOffset(design.X / 2, above + size.Y + TAIL_GAP)
	tail.Size = UDim2.fromOffset(TAIL.X, TAIL.Y)
	tail.ClipsDescendants = true
	local tip = Core.frame(tail, "Tip", 1)
	tip.AnchorPoint = Vector2.new(0.5, 0.5)
	tip.Position = UDim2.fromScale(0.5, 0)
	local side = TAIL.X / math.sqrt(2)
	tip.Size = UDim2.fromOffset(side, side)
	tip.Rotation = 45
	tip.BackgroundTransparency = 1 - TAIL_ALPHA
	tip.BackgroundColor3 = C.silver

	-- What starts the talk: the key, or the talk icon where there are no keys.
	local lead = layout.pillLead
	if inputType == Enum.ProximityPromptInputType.Touch or not layout.keycaps then
		local icon = Core.icon(button, "talk", lead.icon, C.gold, 3)
		icon.AnchorPoint = Vector2.new(0, 0.5)
		icon.Position = UDim2.new(0, LEAD_LEFT, 0.5, 0)
	else
		local key = if inputType == Enum.ProximityPromptInputType.Gamepad then prompt.GamepadKeyCode else prompt.KeyboardKeyCode
		local badge = Core.keyBadge(button, Keys.text(key), lead.cap, lead.capFont, 3)
		badge.AnchorPoint = Vector2.new(0, 0.5)
		badge.Position = UDim2.new(0, LEAD_LEFT, 0.5, 0)
	end

	local words = Core.frame(button, "Words", 3)
	words.Position = UDim2.fromOffset(lead.words, 0)
	words.Size = UDim2.new(1, -(lead.words + LEAD_LEFT), 1, 0)
	local stack = Instance.new("UIListLayout")
	stack.SortOrder = Enum.SortOrder.LayoutOrder
	stack.VerticalAlignment = Enum.VerticalAlignment.Center
	stack.Padding = UDim.new(0, WORDS_GAP)
	stack.Parent = words
	local talk = Core.text(words, "Talk", {
		font = F.heading,
		size = text.pillTalk,
		colour = C.silverHi,
		tracking = TALK_TRACKING,
		alignX = Enum.TextXAlignment.Left,
		z = 3,
	})
	talk.label.Size = UDim2.new(1, 0, 0, Layout.lineBox(text.pillTalk, Layout.EM.heading))
	talk.label.LayoutOrder = 1
	talk.set(Layout.LABELS.talk)
	local who = Core.text(words, "Who", { font = F.inter, size = text.pillName, colour = C.toneLight, alignX = Enum.TextXAlignment.Left, z = 3 })
	who.label.Size = UDim2.new(1, 0, 0, Layout.lineBox(text.pillName, Layout.EM.inter))
	who.label.TextTruncate = Enum.TextTruncate.AtEnd
	who.label.LayoutOrder = 2
	who.set(prompt.ObjectText)

	local mark = markArt(fit, layout, UDim2.fromOffset(design.X / 2, above - layout.markAbove))
	mark.root.Visible = false

	Core.pressable(button, HOVER_SCALE, 0.96, function(on)
		plate.setLook(if on then Layout.LOOKS.prompt else "idle")
	end)
	button.Activated:Connect(function()
		prompt:InputHoldBegin()
		prompt:InputHoldEnd()
	end)
	return { gui = gui, mark = mark }
end

-- The marker over a townsperson while no pill shows over them.
local function marker(root: BasePart, layout: Layout.Layout): Marker
	local room = markRoom(layout)
	local gui = billboard("TalkMark", Vector2.new(room, room))
	gui.MaxDistance = MARK_SEEN
	gui.StudsOffsetWorldSpace = Rules.PROMPT_AT + MARK_LIFT
	gui.Adornee = root
	return { gui = gui, art = markArt(gui, layout, UDim2.fromScale(0.5, 0.5)) }
end

local function drop(m: Marker)
	m.art.bob:Cancel()
	m.gui:Destroy()
end

function Prompt.new(playerGui: Instance): Prompt
	local layout = Layout.current()
	local hidden = false
	local marks: { [string]: Rules.Mark } = {}
	local markers: { [Model]: Marker } = {}
	local watched: { [Model]: RBXScriptConnection } = {}
	local pills: { [ProximityPrompt]: Pill } = {}

	local function refresh(model: Model)
		local key = model:GetAttribute("Npc")
		local mark = if typeof(key) == "string" then marks[key] else nil
		local root = model.PrimaryPart
		local shown = mark ~= nil and model:GetAttribute("Where") ~= GALLERY
		-- A pill over this townsperson carries the marker while it shows.
		local overPill = false
		for prompt, p in pills do
			if prompt:IsDescendantOf(model) then
				overPill = true
				p.mark.root.Visible = shown
				if mark then
					p.mark.glyph.Text = GLYPHS[mark]
				end
			end
		end
		local current = markers[model]
		if not shown or root == nil then
			if current then
				drop(current)
				markers[model] = nil
			end
			return
		end
		if current == nil or current.gui.Adornee ~= root then
			if current then
				drop(current)
			end
			current = marker(root :: BasePart, layout)
			markers[model] = current
			current.gui.Parent = playerGui
		end
		local m = current :: Marker
		m.art.glyph.Text = GLYPHS[mark :: Rules.Mark]
		m.gui.Enabled = not hidden and not overPill
	end

	local function refreshAll()
		for model in watched do
			refresh(model)
		end
	end

	local function watch(instance: Instance)
		if not instance:IsA("Model") or watched[instance] then
			return
		end
		-- The tag can come before the parts do: the marker waits for the root.
		watched[instance] = instance:GetPropertyChangedSignal("PrimaryPart"):Connect(function()
			refresh(instance)
		end)
		refresh(instance)
	end

	local function unwatch(instance: Instance)
		if not instance:IsA("Model") then
			return
		end
		local connection = watched[instance]
		if connection then
			connection:Disconnect()
			watched[instance] = nil
		end
		local m = markers[instance]
		if m then
			drop(m)
			markers[instance] = nil
		end
	end

	local function dropPill(prompt: ProximityPrompt)
		local p = pills[prompt]
		if p then
			p.mark.bob:Cancel()
			p.gui:Destroy()
			pills[prompt] = nil
		end
	end

	CollectionService:GetInstanceAddedSignal(TownNpc.TAG):Connect(watch)
	CollectionService:GetInstanceRemovedSignal(TownNpc.TAG):Connect(unwatch)
	for _, instance in CollectionService:GetTagged(TownNpc.TAG) do
		watch(instance)
	end

	ProximityPromptService.PromptShown:Connect(function(prompt, inputType)
		if prompt.Name ~= Rules.PROMPT or prompt.Style ~= Enum.ProximityPromptStyle.Custom then
			return
		end
		dropPill(prompt)
		local p = pill(prompt, inputType, layout)
		p.gui.Enabled = not hidden
		p.gui.Parent = playerGui
		pills[prompt] = p
		refreshAll()
	end)
	ProximityPromptService.PromptHidden:Connect(function(prompt)
		if pills[prompt] then
			dropPill(prompt)
			refreshAll()
		end
	end)

	return {
		setMarks = function(newMarks: { [string]: Rules.Mark })
			marks = newMarks
			refreshAll()
		end,
		setHidden = function(on: boolean)
			hidden = on
			for _, p in pills do
				p.gui.Enabled = not on
			end
			refreshAll()
		end,
	}
end

return Prompt
