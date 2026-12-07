--!strict
--[[
	Details: the card beside a station's tree for the picked skill, as on the
	Trade Screens Mock: its name, rank and level, rank pips, what it does,
	the cost, and a "Hold to learn" button whose ring of dots fills while
	held (tap a node to read it, hold to learn it). When it can't be learned
	the button shows why instead. A private part of StationScreens.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)
local Draw = require(script.Parent.Draw)
local Nodes = require(script.Parent.Nodes)

local C, F = Draw.C, Draw.F

local Details = {}

local HOLD_SECONDS = 0.6
local RING_DOTS = 12
local RING_SIZE = 26
local RING_RADIUS = RING_SIZE / 2 - 3 -- the dots' centres, inside the holder
local DOT_SIZE = 5
local BUTTON_HEIGHT = 48
local PAD = 12
local HOLD_INPUTS = {
	[Enum.UserInputType.MouseButton1] = true,
	[Enum.UserInputType.Touch] = true,
}
local HOLD_KEYS = { [Enum.KeyCode.ButtonA] = true, [Enum.KeyCode.Return] = true }

export type Options = {
	row: Nodes.Row,
	tradeName: string,
	compact: boolean,
	recipeLine: boolean, -- a square spot on a bench: says what the middle line is for
	onLearn: () -> (),
}

local function line(parent: Instance, name: string, text: string, order: number, font: Font?, size: number?, colour: Color3?): TextLabel
	local l = Draw.text(parent, name, text, font or F.body, size or 14, colour or C.ink, 3)
	l.AutomaticSize = Enum.AutomaticSize.Y
	l.Size = UDim2.new(1, 0, 0, 0)
	l.TextWrapped = true
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.LayoutOrder = order
	return l
end

local function pips(parent: Instance, rank: number, maxRank: number, order: number)
	local row = Draw.box(parent, "Pips", 0, 0, 0, 16, nil, 3)
	row.Size = UDim2.new(1, 0, 0, 16)
	row.LayoutOrder = order
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.Padding = UDim.new(0, 7)
	list.Parent = row
	for i = 1, maxRank do
		local pip = Draw.box(row, "Pip", 0, 0, 11, 11, if i <= rank then C.sun else nil, 3)
		pip.Rotation = 45
		pip.LayoutOrder = i
		Draw.stroke(pip, C.ink, 2)
	end
end

-- Twelve dots round a circle; `share` of them lit.
local function ring(parent: Instance): (number) -> ()
	local holder = Draw.box(parent, "Ring", 0, 0, RING_SIZE, RING_SIZE, nil, 5)
	holder.LayoutOrder = 1
	local dots = {}
	for i = 1, RING_DOTS do
		local angle = (i - 1) / RING_DOTS * math.pi * 2 - math.pi / 2
		local dot = Draw.box(holder, "Dot", 0, 0, DOT_SIZE, DOT_SIZE, C.ink, 5)
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Position = UDim2.fromOffset(RING_SIZE / 2 + math.cos(angle) * RING_RADIUS, RING_SIZE / 2 + math.sin(angle) * RING_RADIUS)
		Draw.corner(dot)
		dots[i] = dot
	end
	return function(share: number)
		local lit = math.floor(math.clamp(share, 0, 1) * RING_DOTS + 0.0001)
		for i, dot in dots do
			dot.BackgroundTransparency = if i <= lit then 0 else 0.78
		end
	end
end

local function learnButton(card: Frame, reason: string?, onLearn: () -> ()): () -> ()
	local button = Instance.new("TextButton")
	button.Name = "Learn"
	button.Text = ""
	button.AutoButtonColor = false
	button.AnchorPoint = Vector2.new(0, 1)
	button.Position = UDim2.fromScale(0, 1)
	button.Size = UDim2.new(1, 0, 0, BUTTON_HEIGHT)
	button.BackgroundColor3 = if reason then C.paper else C.brass
	button.BorderSizePixel = 0
	button.ZIndex = 4
	button.Parent = card
	Draw.corner(button, 3)
	Draw.stroke(button, C.ink, 2)
	Draw.shadow(button, 4, 0.5)
	local lip = Draw.box(button, "Lip", 0, BUTTON_HEIGHT - 4, 0, 4, if reason then C.paperShade else C.brassDeep, 4)
	lip.Size = UDim2.new(1, 0, 0, 4)
	local inside = Draw.box(button, "Inside", 0, 0, 0, 0, nil, 5)
	inside.Size = UDim2.new(1, 0, 1, -4)
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.Padding = UDim.new(0, 10)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = inside
	if reason then
		button.Active = false
		button.Selectable = false
		local why = Draw.text(inside, "Reason", reason, F.number, 14, C.emberDeep, 5)
		why.AutomaticSize = Enum.AutomaticSize.X
		why.Size = UDim2.fromOffset(0, 20)
		return function() end
	end
	local setRing = ring(inside)
	setRing(0)
	local word = Draw.text(inside, "Word", "HOLD TO LEARN", F.heading, 15, C.ink, 5)
	word.AutomaticSize = Enum.AutomaticSize.X
	word.Size = UDim2.fromOffset(0, 20)
	word.LayoutOrder = 2

	local holding: RBXScriptConnection? = nil
	local function stop()
		if holding then
			holding:Disconnect()
			holding = nil
		end
	end
	-- Watches the press itself: a finger lifted off the button ends no event on the button.
	local function start(press: InputObject)
		stop()
		local began = os.clock()
		holding = RunService.RenderStepped:Connect(function()
			local state = press.UserInputState
			if state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
				stop()
				setRing(0)
				return
			end
			local share = (os.clock() - began) / HOLD_SECONDS
			setRing(share)
			if share >= 1 then
				stop()
				onLearn()
			end
		end)
	end
	local function isHold(input: InputObject): boolean
		return HOLD_INPUTS[input.UserInputType] == true or HOLD_KEYS[input.KeyCode] == true
	end
	button.InputBegan:Connect(function(input)
		if isHold(input) then
			start(input)
		end
	end)
	button.InputEnded:Connect(function(input)
		if isHold(input) and holding then
			stop()
			setRing(0)
		end
	end)
	button.MouseLeave:Connect(function()
		if holding then
			stop()
			setRing(0)
		end
	end)
	return stop
end

-- Draws the card; returns a function that drops a hold in progress.
function Details.draw(parent: Instance, x: number, y: number, w: number, h: number, opts: Options): () -> ()
	local row = opts.row
	local node = SkillTrees.nodes[row.skill]
	local card = Draw.box(parent, "Details", x, y, w, h, C.paperShade, 3)
	Draw.corner(card, 2)
	Draw.stroke(card, C.ink, 1)
	local pad = Instance.new("UIPadding")
	for _, side in { "PaddingLeft", "PaddingRight", "PaddingTop", "PaddingBottom" } do
		(pad :: any)[side] = UDim.new(0, PAD)
	end
	pad.Parent = card

	local lines = Draw.box(card, "Lines", 0, 0, 0, 0, nil, 3)
	lines.Size = UDim2.new(1, 0, 1, -BUTTON_HEIGHT - 6)
	lines.ClipsDescendants = true
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 6)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = lines

	local trade = string.upper(opts.tradeName)
	line(lines, "Name", node.name, 1, F.heading, 18)
	line(lines, "Kind", `RANK {row.rank} / {node.maxRank} · {trade} {node.level}`, 2, F.number, 12, C.inkSoft)
	pips(lines, row.rank, node.maxRank, 3)
	line(lines, "Does", node.text, 4)
	if not opts.compact then
		if node.needs then
			local names = {}
			for id in node.needs do
				table.insert(names, SkillTrees.nodes[id].name)
			end
			table.sort(names)
			line(lines, "Needs", `<b>Needs:</b> {table.concat(names, ", ")}`, 5)
		end
		if opts.recipeLine then
			line(lines, "Recipes", "Square skills on the middle line unlock new recipes.", 6)
		end
	end
	local word = string.lower(opts.tradeName)
	line(lines, "Cost", `<b>Costs</b> {node.cost} {word} point{if node.cost == 1 then "" else "s"}`, 7)

	return learnButton(card, Nodes.reason(row, opts.tradeName), opts.onLearn)
end

return Details
