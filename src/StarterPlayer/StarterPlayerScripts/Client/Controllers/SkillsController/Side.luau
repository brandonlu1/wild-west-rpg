--!strict
--[[
	Side: the Skills page's right-hand column: the points to spend, the picked
	skill's card (what it does, why it can't be learned yet, Learn, Undo and
	Wear) and the worn slots. A private part of SkillsController.

	  Side.new(parent, layout, actions) -> side
	  side.render(state, picked, now)   picked is a node id; now is os.clock(),
	                                    for the undo window
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SkillTrees = require(ReplicatedStorage.Shared.Tables.SkillTrees)
local Ui = require(script:FindFirstAncestor("Client").Ui)
local Layouts = require(script.Parent.Layout)
local Looks = require(script.Parent.Looks)
local TabData = require(script.Parent.TabData)

local Glass = Ui.Glass
local Core = Glass.Core
local C = Glass.C
local F = Glass.F

local WAITING = "Waiting for your skills from the server…"
local MAX_BUTTONS = 3

export type Actions = {
	learn: (id: string) -> (),
	undo: (id: string) -> (),
	wear: (id: string) -> (),
	takeOff: (slot: number) -> (),
	pick: (id: string) -> (),
}

export type Side = { render: (state: TabData.State, picked: string?, now: number) -> () }

type Status = { words: string, colour: Color3 }

local Side = {}

local function plural(count: number, word: string): string
	return `{count} {word}{if count == 1 then "" else "s"}`
end

-- Why `id` can't take another rank, in the player's words (nil: it can).
local function statusOf(state: TabData.State, id: string): Status
	local node = SkillTrees.nodes[id]
	local rank = state.ranks[id] or 0
	local problem = state.problems[id]
	if not state.loaded then
		return { words = WAITING, colour = C.toneLight }
	elseif rank >= node.maxRank then
		return { words = if node.maxRank > 1 then "Learned in full." else "Learned.", colour = C.toneLight }
	elseif problem == nil then
		return { words = "Ready to learn.", colour = C.goldRim }
	elseif problem == "level too low" then
		return { words = `Opens at level {node.level}. You're level {state.level}.`, colour = C.warn }
	elseif problem == "needs a skill" then
		for need, needed in node.needs or {} do
			if (state.ranks[need] or 0) < needed then
				return { words = `Needs {SkillTrees.nodes[need].name} at rank {needed}.`, colour = C.warn }
			end
		end
	elseif problem == "not enough points" then
		return { words = `Needs {plural(node.cost, "point")}. You have {state.points}.`, colour = C.toneLight }
	end
	return { words = problem, colour = C.warn }
end

local function text(parent: Instance, name: string, font: Font, size: number, colour: Color3, alignX: Enum.TextXAlignment?): Core.Text
	return Core.text(parent, name, { font = font, size = size, colour = colour, alignX = alignX or Enum.TextXAlignment.Left, z = 3 })
end

function Side.new(parent: Instance, layout: Layouts.Layout, actions: Actions): Side
	local spec = layout.side
	local phone = layout.phone
	local c = spec.card
	local w = spec.box.w
	local root = Core.frame(parent, "Side", 2)
	Core.place(root, spec.box.x, spec.box.y, w, spec.box.h)

	---------------------------------------------------------------- points

	local points: Core.Text
	local level: Core.Text
	if phone then
		points = text(root, "Points", F.bold, spec.big, C.gold)
		Core.place(points.label, 2, 0, w / 2, spec.points)
		level = text(root, "Level", F.semibold, spec.small, C.toneLight, Enum.TextXAlignment.Right)
		Core.place(level.label, w / 2, 0, w / 2 - 2, spec.points)
	else
		local strip = Core.plate(root, "Points", { radius = 16, glass = 0.4, glow = false, z = 2 })
		Core.place(strip.root, 0, 0, w, spec.points)
		-- the display face draws 1 as a Roman I, so numbers use the bold body face
		points = text(strip.root, "Number", F.bold, spec.big, C.gold, Enum.TextXAlignment.Center)
		Core.place(points.label, 8, 0, 76, spec.points)
		local name = text(strip.root, "Name", F.display, 17, C.title)
		Core.place(name.label, 92, 14, w - 104, 22)
		name.set("SKILL POINTS TO SPEND")
		level = text(strip.root, "Level", F.body, spec.small, C.toneLight)
		Core.place(level.label, 92, 40, w - 104, 18)
	end

	---------------------------------------------------------------- card

	local cardTop = spec.points + (if phone then 4 else 12)
	local cardBottom = spec.worn.y - (if phone then 6 else 34)
	local inner = w - 2 * c.pad
	local cardPlate = Core.plate(root, "Card", { radius = if phone then 12 else 16, glass = 0.45, glow = false, z = 2 })
	local card = cardPlate.root
	local title = text(card, "Title", F.display, c.title, C.title)
	title.label.TextTruncate = Enum.TextTruncate.AtEnd
	local meta = text(card, "Meta", F.semibold, c.meta, C.toneLight)
	local about = text(card, "About", F.body, c.text, C.text)
	about.label.TextWrapped = true
	about.label.TextYAlignment = Enum.TextYAlignment.Top
	local status = text(card, "Status", F.semibold, c.status, C.goldRim)
	status.label.TextWrapped = true
	status.label.TextYAlignment = Enum.TextYAlignment.Top

	local buttons: { [string]: Core.Button } = {}
	local shownId: string? = nil
	local function cardButton(key: string, kind: string, run: (string) -> ())
		local b = Glass.button(card, "", kind, Vector2.new(inner, c.button), 0)
		b.root.ZIndex = 3
		b.button.Activated:Connect(function()
			if shownId then
				run(shownId)
			end
		end)
		buttons[key] = b
	end
	cardButton("learn", "primary", actions.learn)
	cardButton("undo", "secondary", actions.undo)
	cardButton("wear", "secondary", actions.wear)

	-- the card's lines top down; on phones the buttons sit at the card's foot
	local function layoutCard(id: string, state: TabData.State, now: number)
		local node = SkillTrees.nodes[id]
		local rank = state.ranks[id] or 0
		title.label.TextColor3 = Looks.TREES[node.tree].colour
		title.set(node.name)
		if phone then
			meta.set(`{if node.kind == "stat" then "Stat" else "Skill"} · rank {rank}/{node.maxRank}`)
		else
			meta.set(`{if node.kind == "stat" then "Stat · always on" else "Skill · works while worn"} · rank {rank} of {node.maxRank}`)
		end
		about.set(node.text)
		local said = statusOf(state, id)
		status.set(said.words)
		status.label.TextColor3 = said.colour

		local y = c.pad
		Core.place(title.label, c.pad, y, inner, c.title + 6)
		y += c.title + 6 + c.gap / 2
		Core.place(meta.label, c.pad, y, inner, c.meta + 4)
		y += c.meta + 4 + c.gap
		local aboutLines = if phone then 2 else 3
		Core.place(about.label, c.pad, y, inner, aboutLines * (c.text + 4))
		y += aboutLines * (c.text + 4) + c.gap / 2
		Core.place(status.label, c.pad, y, inner, 2 * (c.status + 3))

		local learnable = state.loaded and state.problems[id] == nil and rank < node.maxRank
		local undoable = (state.undoUntil[id] or 0) > now
		local wearable = node.kind ~= "stat" and rank > 0
		local wornSlot: number? = nil
		for _, slot in state.slots do
			if slot.skill == id and slot.open then
				wornSlot = slot.slot
			end
		end
		buttons.learn.label.Text = `LEARN · {plural(node.cost, "PT")}`
		buttons.wear.label.Text = if wornSlot then "TAKE OFF" else "WEAR"
		buttons.undo.label.Text = "UNDO"
		local row: { Core.Button } = {}
		for key, on in { learn = learnable, undo = undoable, wear = wearable } do
			buttons[key].root.Visible = on
		end
		for _, key in { "learn", "undo", "wear" } do
			if buttons[key].root.Visible then
				table.insert(row, buttons[key])
			end
		end
		assert(#row <= MAX_BUTTONS, "SkillsController.Side: too many card buttons")
		local by = (cardBottom - cardTop) - c.pad - c.button
		local each = if #row > 0 then (inner - (#row - 1) * c.gap) / #row else inner
		for i, b in row do
			b.root.Size = UDim2.fromOffset(each, c.button)
			b.root.Position = UDim2.fromOffset(c.pad + (i - 1) * (each + c.gap), by)
		end
		Core.place(card, 0, cardTop, w, cardBottom - cardTop)
	end

	---------------------------------------------------------------- worn

	local slotCount = #SkillTrees.SLOT_LEVELS + SkillTrees.PASS_SLOTS
	if not phone then
		local head = text(root, "WornHead", F.display, 15, C.title)
		Core.place(head.label, 2, spec.worn.y - 28, w / 2, 22)
		head.set("WORN")
		local hint = text(root, "WornHint", F.body, 12, C.toneLight, Enum.TextXAlignment.Right)
		Core.place(hint.label, w / 2, spec.worn.y - 28, w / 2 - 2, 22)
		hint.set("Skills work only while worn")
	end
	type SlotView = { plate: Core.Plate, icon: ImageLabel, lock: ImageLabel, note: Core.Text, name: Core.Text? }
	local slots: { SlotView } = {}
	local slotState: { TabData.Slot } = {}
	local wide = spec.worn.slot
	for i = 1, slotCount do
		local plate = Core.plate(root, "Slot" .. i, { radius = if phone then 10 else 12, glass = 0.35, glow = false, button = true, z = 2 })
		local button = plate.root :: TextButton
		Core.place(button, (i - 1) * (wide + spec.worn.gap), spec.worn.y, wide, wide)
		local icon = Core.icon(button, "skills", wide * 0.46, C.text, 3)
		local lock = Core.icon(button, "lock", wide * 0.3, C.tone, 3)
		lock.Position = UDim2.fromScale(0.5, 0.4)
		local note = Core.text(button, "Note", { font = F.semibold, size = math.max(9, wide * 0.15), colour = C.toneLight, z = 3 })
		Core.place(note.label, 0, wide * 0.62, wide, wide * 0.26)
		local name: Core.Text? = nil
		if spec.worn.names then
			local n = Core.text(root, "SlotName" .. i, { font = F.body, size = 11, colour = C.toneLight, z = 2 })
			Core.place(n.label, (i - 1) * (wide + spec.worn.gap) - 4, spec.worn.y + wide + 2, wide + 8, 14)
			n.label.TextTruncate = Enum.TextTruncate.AtEnd
			name = n
		end
		Core.pressable(button, 1.04, 0.96)
		button.Activated:Connect(function()
			local s = slotState[i]
			if s and s.skill then
				actions.pick(s.skill)
			end
		end)
		slots[i] = { plate = plate, icon = icon, lock = lock, note = note, name = name }
	end

	local function renderSlots(state: TabData.State, picked: string?)
		slotState = state.slots
		for i, view in slots do
			local s = state.slots[i]
			local id: string? = if s and s.open then s.skill else nil
			view.icon.Visible = id ~= nil
			view.lock.Visible = not (s and s.open)
			view.note.label.Visible = view.lock.Visible
			view.plate.setLook(if id and id == picked then "selected" else "idle")
			if id then
				local node = SkillTrees.nodes[id]
				local look = Looks.ICONS[id]
				Core.setIcon(view.icon, look.name)
				view.icon.Rotation = look.rotation
				view.icon.ImageColor3 = Looks.TREES[node.tree].colour
			end
			if view.lock.Visible then
				view.note.set(if i <= #SkillTrees.SLOT_LEVELS then `LV {SkillTrees.SLOT_LEVELS[i]}` else "PASS")
			end
			if view.name then
				view.name.set(if id then SkillTrees.nodes[id].name elseif s and s.open then "Empty" else "")
			end
		end
	end

	local function render(state: TabData.State, picked: string?, now: number)
		points.set(if phone then plural(state.points, "POINT") else tostring(state.points))
		level.set(if phone then `LEVEL {state.level}` else `Level {state.level} · one more point each level`)
		shownId = picked
		card.Visible = picked ~= nil
		if picked then
			layoutCard(picked, state, now)
		end
		renderSlots(state, picked)
	end

	return { render = render }
end

return Side
