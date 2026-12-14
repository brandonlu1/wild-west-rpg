--!strict
--[[
	BoardScreen: the job board in the world, a wooden board of posters with the
	picked job's sheet over it. A private part of QuestController.

	  BoardScreen.claim(screens)   draws the JobBoard screen from then on

	Closing: the X, gamepad B, the Roblox menu, or walking away (WorldModal).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ui = require(script:FindFirstAncestor("Client").Ui)
local WorldModal = require(script:FindFirstAncestor("Client").Ui.WorldModal)
local Layouts = require(script.Parent.Layout)
local Parts = require(script.Parent.Parts)

local Screens = require(ReplicatedStorage.Shared.Screens)

local Glass = Ui.Glass
local Core = Glass.Core
local F = Glass.F

local SCREEN = "JobBoard"
local TITLE = "DUSTWATER JOB BOARD"
local WOOD = Color3.fromHex("6a4426")
local WOOD_EDGE = Color3.fromHex("3a2414")
local PAPER = Color3.fromHex("f1e4c8")
local PAPER_DIM = Color3.fromHex("cdbf9f")
local INK = Color3.fromHex("3a2a1a")
local INK_SOFT = Color3.fromHex("6d5a44")
local TITLE_INK = Color3.fromHex("f4e6c4")
local RED = Color3.fromHex("8e2f22")
local STAMPS = {
	taken = { words = "TAKEN", colour = Color3.fromHex("2d5a86") },
	collect = { words = "COLLECT", colour = Color3.fromHex("2f6b33") },
	done = { words = "PAID", colour = RED },
}
local BACK_WHEN = { Daily = "BACK TOMORROW", Weekly = "BACK NEXT WEEK" }
local COLUMNS, ROWS = 3, 2
local FIT = 0.96 -- the share of the screen the board may fill

local BoardScreen = {}

local function paper(parent: Instance, name: string, x: number, y: number, w: number, h: number, colour: Color3, z: number): TextButton
	local sheet = Instance.new("TextButton")
	sheet.Name = name
	sheet.Text = ""
	sheet.AutoButtonColor = false
	sheet.BorderSizePixel = 0
	sheet.BackgroundColor3 = colour
	sheet.ZIndex = z
	Parts.spot(sheet, x, y, w, h)
	Core.corner(sheet, UDim.new(0, 4))
	Core.stroke(sheet, WOOD_EDGE, 1, 0.5)
	sheet.Parent = parent
	return sheet
end

local function stamp(parent: Instance, words: string, colour: Color3, x: number, y: number, w: number, h: number, size: number)
	local label = Parts.text(parent, words, x, y, w, h, {
		font = F.display,
		size = size,
		colour = colour,
		alignX = Enum.TextXAlignment.Center,
		z = 5,
	})
	label.Rotation = -7
	Core.stroke(label, colour, 2, 0.2).ApplyStrokeMode = Enum.ApplyStrokeMode.Border
end

local function goalLine(goal: any): string
	return if goal.need > 1 then `{goal.label}  {goal.have}/{goal.need}` else goal.label
end

local function poster(board: Instance, layout: Layouts.Layout, job: any, x: number, y: number, w: number, h: number, pick: () -> ())
	local spec = layout.board
	local faded = job.status == "locked" or job.status == "done"
	local sheet = paper(board, job.quest, x, y, w, h, if faded then PAPER_DIM else PAPER, 2)
	sheet.Activated:Connect(pick)
	Core.pressable(sheet, 1.025, 0.98)
	local pad = spec.pad / 2
	local inner = w - 2 * pad
	local centre = Enum.TextXAlignment.Center
	local top = pad / 2 + 2
	Parts.text(sheet, job.tag, pad, top, inner, spec.tag + 4, {
		font = F.bold,
		size = spec.tag,
		colour = if job.wanted then RED else INK_SOFT,
		alignX = centre,
	})
	top += spec.tag + 6
	Parts.text(sheet, job.name, pad, top, inner, spec.name + 6, { font = F.display, size = spec.name, colour = INK, alignX = centre })
	top += spec.name + (if layout.phone then 8 else 18)
	for _, goal in job.goals do
		Parts.text(sheet, goalLine(goal), pad, top, inner, spec.text + 4, { size = spec.text, colour = INK_SOFT, alignX = centre })
		top += spec.text + (if layout.phone then 3 else 8)
	end
	local rewardsTop = h - spec.text - (if layout.phone then 14 else 26)
	Parts.chips(sheet, job.rewards, pad, rewardsTop, inner, spec.text - 1, true, INK)

	local mark = STAMPS[job.status]
	local words = if job.status == "locked" then string.upper(job.lock) elseif mark then mark.words else nil
	if words then
		local size = spec.name + 2
		local high = size + 8
		-- between the goals and the rewards, so it never prints over either
		stamp(sheet, words, if mark then mark.colour else INK_SOFT, w * 0.18, (top + rewardsTop - high) / 2, w * 0.64, high, size)
	end
end

export type Actions = {
	pick: (quest: string?) -> (),
	take: (quest: string) -> (),
	giveUp: (quest: string) -> (),
	collect: (quest: string) -> (),
}

-- Solid, because the glass buttons wash out on paper.
local function sheetButton(sheet: Instance, content: string, fill: Color3, ink: Color3, size: number, x: number, y: number, w: number, h: number, press: () -> ())
	local button = paper(sheet, content, x, y, w, h, fill, 4)
	button.AutoButtonColor = true
	button.Activated:Connect(press)
	Parts.text(button, content, 0, 0, w, h, { font = F.bold, size = size, colour = ink, alignX = Enum.TextXAlignment.Center })
end

local function sheetFor(board: Instance, layout: Layouts.Layout, job: any, armed: boolean, actions: Actions)
	local spec = layout.board
	local size = spec.sheet
	-- everything behind it is dimmed, and a tap there puts the sheet back
	local veil = paper(board, "Veil", 0, 0, spec.size.X, spec.size.Y, WOOD_EDGE, 6)
	veil.BackgroundTransparency = 0.35
	veil.Activated:Connect(function()
		actions.pick(nil)
	end)
	local sheet = paper(veil, "Sheet", (spec.size.X - size.X) / 2, (spec.size.Y - size.Y) / 2, size.X, size.Y, PAPER, 7)
	local pad = spec.pad + 8
	local inner = size.X - 2 * pad
	local centre = Enum.TextXAlignment.Center
	local y = spec.pad
	Parts.text(sheet, `{job.tag} · {string.upper(job.repeats)}`, pad, y, inner, spec.tag + 4, {
		font = F.bold,
		size = spec.tag,
		colour = if job.wanted then RED else INK_SOFT,
		alignX = centre,
	})
	y += spec.tag + 8
	Parts.text(sheet, job.name, pad, y, inner, spec.name + 12, { font = F.display, size = spec.name + 6, colour = INK, alignX = centre })
	y += spec.name + (if layout.phone then 16 else 26)
	local aboutHeight = 2 * (spec.text + 4)
	Parts.text(sheet, job.about, pad, y, inner, aboutHeight, { size = spec.text, colour = INK, wrap = true, alignX = centre })
	y += aboutHeight + (if layout.phone then 6 else 20)
	for _, goal in job.goals do
		Parts.text(sheet, goalLine(goal), pad, y, inner, spec.text + 6, { font = F.semibold, size = spec.text + 1, colour = INK, alignX = centre })
		y += spec.text + (if layout.phone then 6 else 12)
	end
	Parts.chips(sheet, job.rewards, pad, y + (if layout.phone then 4 else 12), inner, spec.text, true, INK)

	local button = spec.button
	local bottom = size.Y - button - spec.pad
	local half = (inner - layout.gap) / 2
	sheetButton(sheet, "BACK", PAPER_DIM, INK, spec.text, pad, bottom, half, button, function()
		actions.pick(nil)
	end)
	local right = pad + half + layout.gap
	if job.status == "open" then
		sheetButton(sheet, "TAKE THE JOB", WOOD_EDGE, TITLE_INK, spec.text, right, bottom, half, button, function()
			actions.take(job.quest)
		end)
	elseif job.status == "taken" then
		sheetButton(sheet, if armed then "SURE?" else "GIVE IT UP", RED, TITLE_INK, spec.text, right, bottom, half, button, function()
			actions.giveUp(job.quest)
		end)
	elseif job.status == "collect" then
		sheetButton(sheet, "COLLECT PAY", WOOD_EDGE, TITLE_INK, spec.text, right, bottom, half, button, function()
			actions.collect(job.quest)
		end)
	else
		local words = if job.status == "locked" then `NEEDS {string.upper(job.lock)}` else BACK_WHEN[job.repeats] or "DONE"
		Parts.text(sheet, words, right, bottom, half, button, { font = F.bold, size = spec.text, colour = RED, alignX = centre })
	end
end

local function draw(board: Instance, layout: Layouts.Layout, data: any, picked: string?, armed: string?, actions: Actions, close: () -> ())
	local spec = layout.board
	local size = spec.size
	Parts.text(board, TITLE, 0, 0, size.X, spec.head, {
		font = F.display,
		size = spec.title,
		colour = TITLE_INK,
		alignX = Enum.TextXAlignment.Center,
	})
	local side = math.min(44, spec.head - 4)
	Parts.button(board, "X", "secondary", size.X - side - 6, 4, side, side, close)

	local pad = spec.pad
	local foot = spec.text + pad
	local w = math.floor((size.X - (COLUMNS + 1) * pad) / COLUMNS)
	local h = math.floor((size.Y - spec.head - foot - (ROWS - 1) * pad) / ROWS)
	local chosen: any = nil
	for i, job in data.jobs do
		local column, rowAt = (i - 1) % COLUMNS, math.floor((i - 1) / COLUMNS)
		if rowAt >= ROWS then
			break
		end
		poster(board, layout, job, pad + column * (w + pad), spec.head + rowAt * (h + pad), w, h, function()
			actions.pick(job.quest)
		end)
		if job.quest == picked then
			chosen = job
		end
	end
	Parts.text(board, `Your jobs: {data.mine} · follow them in your Quests tab`, pad, size.Y - foot, size.X - 2 * pad, foot - 4, {
		size = spec.text,
		colour = TITLE_INK,
		alignX = Enum.TextXAlignment.Center,
	})
	if chosen then
		sheetFor(board, layout, chosen, armed == chosen.quest, actions)
	end
end

function BoardScreen.claim(screens: any)
	local layout = Layouts[Ui.HudLayout.current().name]
	assert(layout, "BoardScreen: no layout for this screen")
	local spec = layout.board
	local data: any = nil
	local picked: string? = nil
	local armed: string? = nil
	local root: Frame
	local board: TextButton
	local scale: UIScale
	local modal: WorldModal.Modal
	local redraw: () -> ()

	local function close()
		screens.dismiss(SCREEN)
	end

	local function ask(intent: string, quest: string)
		screens.request(intent, { quest = quest }, function(ok, err)
			if not ok then
				screens.toast(screens.describe(intent, err), "bad")
			end
		end)
	end

	local actions: Actions = {
		pick = function(quest)
			picked, armed = quest, nil
			redraw()
		end,
		take = function(quest)
			ask("JobBoard.Take", quest)
		end,
		giveUp = function(quest)
			if armed == quest then
				armed = nil
				ask("JobBoard.GiveUp", quest)
			else
				armed = quest
				redraw()
			end
		end,
		collect = function(quest)
			ask("JobBoard.Collect", quest)
		end,
	}

	redraw = function()
		board:ClearAllChildren()
		scale = Instance.new("UIScale")
		local room = root.AbsoluteSize
		if room.X > 0 and room.Y > 0 then
			scale.Scale = math.min(1, room.X * FIT / spec.size.X, room.Y * FIT / spec.size.Y)
		end
		scale.Parent = board
		Core.corner(board, UDim.new(0, 10))
		Core.stroke(board, WOOD_EDGE, 6, 0)
		if data then
			draw(board, layout, data, picked, armed, actions, close)
		end
	end

	local host = screens.claimScreen(SCREEN, {
		show = function(sent: any, isSample: boolean)
			if data == nil then
				picked, armed = nil, nil
			end
			data = if type(sent) == "table" and sent.jobs then sent else Screens.get(SCREEN).sample
			root.Visible = true
			local spot = if not isSample and typeof(data.spot) == "Vector3" then data.spot else nil
			modal.open(spot, data.reach)
			redraw()
		end,
		hide = function()
			data = nil
			root.Visible = false
			modal.close()
		end,
	})

	root = Core.frame(host, "JobBoardScreen")
	root.Size = UDim2.fromScale(1, 1)
	root.Visible = false
	board = Instance.new("TextButton")
	board.Name = "Board"
	board.Text = ""
	board.AutoButtonColor = false
	board.Modal = true -- frees the mouse (aiming locks it to the centre)
	board.BorderSizePixel = 0
	board.BackgroundColor3 = WOOD
	board.AnchorPoint = Vector2.new(0.5, 0.5)
	board.Position = UDim2.fromScale(0.5, 0.5)
	board.Size = UDim2.fromOffset(spec.size.X, spec.size.Y)
	board.Parent = root
	modal = WorldModal.new(host, SCREEN, close)
	root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if data then
			redraw()
		end
	end)
end

return BoardScreen
