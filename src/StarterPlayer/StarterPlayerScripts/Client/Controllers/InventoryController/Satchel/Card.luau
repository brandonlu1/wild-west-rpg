--!strict
--[[
	Card: the picked item's details and what can be done with it. On PC it
	docks beside the grid, clear of the picked tile; on phones it covers the
	character.

	  Card.new(parent, layout) -> card
	  card.set(view?)       nil closes it
]]

local Ui = require(script:FindFirstAncestor("Client").Ui)
local Kit = require(script:FindFirstAncestor("Client").Ui.Glass.Core)
local Layout = require(script.Parent.Layout)

local Card = {}

local Glass = Ui.Glass
local Core = Glass.Core
local C = Glass.C
local F = Glass.F

export type Action = { label: string, kind: "primary" | "secondary" | "danger", run: () -> () }

export type View = {
	name: string,
	meta: string,
	rarity: Color3,
	rows: { { label: string, value: string, change: string, better: boolean } },
	note: string?,
	actions: { Action },
	side: "left" | "right", -- which end of the grid it docks at (PC)
	close: () -> (),
}

export type Card = { set: (view: View?) -> () }

local BETTER = Color3.fromHex("8fe3a0")
local MOST_ROWS = 4
local ACTION_KINDS = { "primary", "secondary", "danger" }
local MOST_PER_KIND = 2
local Z = 20 -- over the grid and the character

function Card.new(parent: Instance, layout: Layout.Layout): Card
	local spec = layout.card
	local small = not spec.beside
	local pad = if small then 10 else 20
	local width = spec.box.w
	local inner = width - 2 * pad

	local plate = Core.plate(parent, "Card", { radius = if small then 9 else 14, glass = 0.95, button = true, z = Z })
	local root = plate.root :: TextButton
	root.Visible = false
	root.Selectable = false

	local function text(name: string, font: Font, size: number, colour: Color3, alignX: Enum.TextXAlignment?)
		local t = Core.text(root, name, { font = font, size = size, colour = colour, alignX = alignX or Enum.TextXAlignment.Left, z = 2 })
		t.label.TextTruncate = Enum.TextTruncate.AtEnd
		return t
	end

	local title = text("Title", F.display, spec.title, C.title)
	local meta = text("Meta", F.semibold, spec.text - 1, C.toneLight)
	local note = text("Note", F.body, spec.text - 1, C.warn)
	note.label.TextWrapped = true

	local rows = {}
	for i = 1, MOST_ROWS do
		local line = Core.frame(root, "Line" .. i, 2)
		line.BackgroundColor3 = C.silver
		line.BackgroundTransparency = 0.86
		local label = text("Label" .. i, F.body, spec.text, C.body)
		local value = text("Value" .. i, F.bold, spec.text, C.text, Enum.TextXAlignment.Right)
		local change = text("Change" .. i, F.bold, spec.text, BETTER, Enum.TextXAlignment.Right)
		table.insert(rows, { line = line, label = label, value = value, change = change })
	end

	local closeRun: (() -> ())? = nil
	local close = Instance.new("TextButton")
	close.Name = "Close"
	close.Text = ""
	close.BackgroundTransparency = 1
	close.ZIndex = 2
	close.Size = UDim2.fromOffset(44, 44)
	close.Position = UDim2.new(1, -44 - pad / 2, 0, pad / 2)
	close.Parent = root
	local cross = Core.sprite(close, "cross", 26, C.silverHi, 2)
	cross.Position = UDim2.fromScale(0.5, 0.5)
	cross.Rotation = 45
	Core.pressable(close, 1.08, 0.94)
	close.Activated:Connect(function()
		if closeRun then
			closeRun()
		end
	end)

	-- Buttons are made once per kind and relabelled, as their colours are fixed by kind.
	local buttons: { [string]: { { button: Kit.Button, run: (() -> ())? } } } = {}
	for _, kind in ACTION_KINDS do
		buttons[kind] = {}
		for i = 1, MOST_PER_KIND do
			local made = Glass.button(root, "", kind, Vector2.new(inner, spec.button), 0)
			local entry: { button: Kit.Button, run: (() -> ())? } = { button = made, run = nil }
			made.root.ZIndex = 2
			made.root.Visible = false
			made.button.Activated:Connect(function()
				if entry.run then
					entry.run()
				end
			end)
			buttons[kind][i] = entry
		end
	end

	local function place(item: GuiObject, x: number, y: number, w: number, h: number)
		item.Position = UDim2.fromOffset(x, y)
		item.Size = UDim2.fromOffset(w, h)
	end

	local function set(view: View?)
		root.Visible = view ~= nil
		closeRun = view and view.close
		if view == nil then
			return
		end
		local y = pad
		title.set(view.name)
		place(title.label, pad, y, inner - 40, spec.title + 6)
		y += spec.title + (if small then 6 else 14)
		meta.set(view.meta)
		meta.label.TextColor3 = view.rarity
		place(meta.label, pad, y, inner, spec.text + 4)
		y += spec.text + (if small then 8 else 16)

		for i, row in rows do
			local data = view.rows[i]
			local on = data ~= nil
			row.line.Visible = on
			row.label.label.Visible = on
			row.value.label.Visible = on
			row.change.label.Visible = on
			if data then
				place(row.line, pad, y, inner, 1)
				row.label.set(data.label)
				place(row.label.label, pad, y, inner / 2, spec.row)
				row.value.set(data.value)
				place(row.value.label, width - pad - 128, y, 64, spec.row)
				row.change.set(data.change)
				row.change.label.TextColor3 = if data.better then BETTER else C.warn
				place(row.change.label, width - pad - 60, y, 60, spec.row)
				y += spec.row
			end
		end

		note.label.Visible = view.note ~= nil
		if view.note then
			note.set(view.note)
			local height = if small then spec.text * 2 + 2 else spec.text * 2 + 6
			place(note.label, pad, y + 4, inner, height)
			y += height + 4
		end

		local shown = {}
		local used: { [string]: number } = {}
		for _, entry in buttons.primary do
			entry.button.root.Visible = false
		end
		for _, entry in buttons.secondary do
			entry.button.root.Visible = false
		end
		for _, entry in buttons.danger do
			entry.button.root.Visible = false
		end
		for _, action in view.actions do
			used[action.kind] = (used[action.kind] or 0) + 1
			local entry = buttons[action.kind][used[action.kind]]
			assert(entry, `Card: too many {action.kind} actions`)
			entry.run = action.run
			entry.button.label.Text = action.label
			entry.button.root.Visible = true
			table.insert(shown, entry.button.root)
		end

		local gap = if small then 4 else 8
		local perLine = spec.perLine
		local lines = math.ceil(#shown / perLine)
		local actionsHeight = lines * spec.button + math.max(0, lines - 1) * gap
		local height = if spec.box.h > 0 then spec.box.h else y + 12 + actionsHeight + pad
		local top = height - pad - actionsHeight
		for i, button in shown do
			local line = math.floor((i - 1) / perLine)
			local inLine = math.min(perLine, #shown - line * perLine)
			local w = (inner - (inLine - 1) * gap) / inLine
			place(button, pad + ((i - 1) % perLine) * (w + gap), top + line * (spec.button + gap), w, spec.button)
		end

		local x = spec.box.x
		if spec.beside and view.side == "right" then
			x = layout.grid.box.x + layout.grid.box.w - width
		end
		place(root, x, spec.box.y, width, height)
	end

	return { set = set }
end

return Card
