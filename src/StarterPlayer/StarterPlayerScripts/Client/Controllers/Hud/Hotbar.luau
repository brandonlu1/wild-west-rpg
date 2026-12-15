--!strict
--[[
	Hotbar: the slot row at the bottom middle, as on the HUD canvas: items
	(the guns, the tool) on the left, a starred divider, then moves (the
	Brand, Dash). Only shown slots take room and the row stays centred. On
	phones it starts at slots.x, left of the pad, with no divider; moves
	with a pad spot are pad buttons there instead (Pad).

	A slot shows its icon, its input's key cap (Keys), a cooldown sweep with
	the seconds left, and lights up while in use (items gold, moves steel).
	setCover darkens it under a red sun (the Brand at high noon), the key
	cap still on top. The mouse over one names it, with its rarity. Tapping or clicking one
	presses its input action (the action's Touch binding).

	A private part of Hud.
]]

local UiFolder = script:FindFirstAncestor("Client").Ui
local Bars = require(UiFolder.Glass.Bars)
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local Keys = require(script:FindFirstAncestor("Client").Ui.Keys)
local Kit = require(script.Parent.Kit)

local Hotbar = {}

local C = Core.C
local F = Core.F
local T = Core.T

local CAP_HEIGHT_PER_TEXT = 24 / 13 -- the canvas's slot key cap: 24 px tall for 13 px text
local CAP_OFFSET = Vector2.new(-7, -9) -- from the slot's top-left corner
local DIVIDER_INSET = 10 -- px the divider stops short of the slot's top and bottom
local DIVIDER_STAR = 12
local COOLING_ICON = 0.45 -- the icon's transparency while the slot cools down
local SWEEP_STEP = 1e-3 -- smaller cooldown changes than this don't redraw the sweep
local TAG_Z = 20

export type Hotbar = {
	group: Frame,
	add: (id: string, spec: Kit.SlotSpec) -> Kit.Slot,
	setMode: (mode: Keys.Mode) -> (),
}

type Entry = { id: string, spec: Kit.SlotSpec, root: TextButton, shown: boolean }

local function byOrder(a: Entry, b: Entry): boolean
	if a.spec.order ~= b.spec.order then
		return a.spec.order < b.spec.order
	end
	return a.id < b.id
end

function Hotbar.new(gui: Instance, layout: HudLayout.Layout): Hotbar
	local s = layout.slots
	local phone = layout.name == "phone"
	local group = HudLayout.group(gui, layout.anchors.slots, layout)
	group.Name = "Hotbar"
	local tag = Kit.tag(group, TAG_Z)
	local entries: { Entry } = {}
	local capRenders: { (Keys.Mode) -> () } = {}
	local mode = Keys.mode()

	local divider = Core.frame(group, "Divider", 2)
	divider.BackgroundTransparency = 0
	divider.BackgroundColor3 = C.silver
	divider.AnchorPoint = Vector2.new(0.5, 0.5)
	divider.Size = UDim2.fromOffset(2, s.size - 2 * DIVIDER_INSET)
	Core.gradient(
		divider,
		nil,
		NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.3, 0.4),
			NumberSequenceKeypoint.new(0.7, 0.4),
			NumberSequenceKeypoint.new(1, 1),
		}),
		90
	)
	Core.sprite(divider, "star", DIVIDER_STAR, C.gold, 3).Position = UDim2.fromScale(0.5, 0.5)
	divider.Visible = false

	-- Places the shown slots: items, the divider (when both sides have one), moves.
	local function relayout()
		local items: { Entry }, moves: { Entry } = {}, {}
		for _, e in entries do
			if e.shown then
				table.insert(if e.spec.side == "items" then items else moves, e)
			end
		end
		table.sort(items, byOrder)
		table.sort(moves, byOrder)
		local split = not phone and #items > 0 and #moves > 0
		local count = #items + #moves
		local width = if count > 0 then count * s.size + (count - 1) * s.gap else 0
		if split then
			width += s.split - s.gap
		end
		local x = if phone then assert(s.x, "HudLayout: the phone hotbar needs slots.x") else layout.ref.X / 2 - width / 2
		local y = s.y + s.size / 2
		for i, e in items do
			e.root.Position = UDim2.fromOffset(x + s.size / 2, y)
			x += s.size + (if i < #items then s.gap else 0)
		end
		if split then
			divider.Position = UDim2.fromOffset(x + s.split / 2, y)
			x += s.split
		elseif #items > 0 and #moves > 0 then
			x += s.gap
		end
		for _, e in moves do
			e.root.Position = UDim2.fromOffset(x + s.size / 2, y)
			x += s.size + s.gap
		end
		divider.Visible = split
	end

	local function add(id: string, spec: Kit.SlotSpec): Kit.Slot
		for _, e in entries do
			assert(e.id ~= id, `Hud: there is already a slot '{id}'`)
		end
		local moves = spec.side == "moves"
		local fallback = Kit.icon(spec.icon) or (if moves then "brand" else "tool")
		if spec.icon and Kit.icon(spec.icon) == nil then
			error(`Hud.slot '{id}': no icon '{spec.icon}' in GlassArt.icons`, 2)
		end
		local restColour = if spec.tint == "steel" then C.steel else C.silverHi
		local litColour = if moves then C.steel else C.gold
		local ringColour = if moves then C.steel else C.goldRim

		local plate = Core.plate(group, id .. "Slot", { radius = s.radius, edge = s.edge, button = true, z = 2 })
		local root = plate.root :: TextButton
		root.AnchorPoint = Vector2.new(0.5, 0.5)
		root.Size = UDim2.fromOffset(s.size, s.size)
		local icon = Core.icon(root, fallback, layout.text.slotIcon, restColour, 3)
		local sweep = Bars.sweep(root, s.radius, false, 4)
		local seconds = Core.text(root, "Seconds", { font = F.bold, size = layout.text.cd, colour = C.white, shadow = 0.2, z = 5 })
		seconds.label.Size = UDim2.fromScale(1, 1)
		seconds.label.Visible = false
		local cover = Core.slice(root, Core.Art.plate, "fill", s.radius, C.night, 1 - Kit.COVER_ALPHA, 5)
		cover.Name = "Cover"
		Core.icon(cover, "sun", math.round(s.size * Kit.COVER_ICON_SHARE), C.warn, 5)
		cover.Visible = false
		Core.pressable(root)

		local capHolder = Core.frame(root, "Cap", 6)
		capHolder.Position = UDim2.fromOffset(CAP_OFFSET.X, CAP_OFFSET.Y)
		local caps = Keys.forAction(spec.action, spec.key)
		local function renderCap(m: Keys.Mode)
			capHolder:ClearAllChildren()
			local text = Keys.pick(caps, m)
			if text then
				local size = layout.text.key
				Core.keyBadge(capHolder, text, math.round(size * CAP_HEIGHT_PER_TEXT), size, 6)
			end
		end
		renderCap(mode)
		table.insert(capRenders, renderCap)

		local entry: Entry = { id = id, spec = spec, root = root, shown = true }
		table.insert(entries, entry)

		local name, rarity = spec.name, nil :: string?
		local iconShown = fallback
		local lit, cooling = false, false
		local shownSeconds, shownShare = 0, 0

		local function paint()
			plate.setLook(if lit then (if moves then "cast" else "selected") else "idle")
			icon.ImageColor3 = if lit then litColour else restColour
			icon.ImageTransparency = if cooling then COOLING_ICON else 0
		end
		paint()

		root.MouseEnter:Connect(function()
			if mode == "keyboard" then
				tag.show(root, name, rarity)
			end
		end)
		root.MouseLeave:Connect(function()
			tag.hide(root)
		end)
		if spec.action then
			Kit.bindButton(spec.action, "Touch", root)
		end
		relayout()

		return {
			button = root,
			setVisible = function(on: boolean)
				if on ~= entry.shown then
					entry.shown = on
					root.Visible = on
					if not on then
						tag.hide(root)
					end
					relayout()
				end
			end,
			setName = function(text: string)
				if text ~= name then
					name = text
					tag.refresh(root, name, rarity)
				end
			end,
			setIcon = function(wanted: string?)
				local resolved = Kit.icon(wanted) or fallback
				if resolved ~= iconShown then
					iconShown = resolved
					Core.setIcon(icon, resolved)
				end
			end,
			setRarity = function(value: string?)
				if value ~= rarity then
					rarity = value
					tag.refresh(root, name, rarity)
				end
			end,
			setLit = function(on: boolean)
				if on ~= lit then
					lit = on
					if on then
						plate.ring(ringColour, T.selRing)
					end
					paint()
				end
			end,
			setCooldown = function(left: number, total: number)
				local share = if total > 0 then math.clamp(left / total, 0, 1) else 0
				if math.abs(share - shownShare) > SWEEP_STEP or (share == 0) ~= (shownShare == 0) then
					shownShare = share
					sweep.set(share)
				end
				local whole = if left > 0 then math.ceil(left) else 0
				if whole ~= shownSeconds then
					shownSeconds = whole
					seconds.label.Visible = whole > 0
					if whole > 0 then
						seconds.set(tostring(whole))
					end
				end
				local now = left > 0
				if now ~= cooling then
					cooling = now
					if not now then
						plate.ring(ringColour, T.ready)
					end
					paint()
				end
			end,
			setCover = function(on: boolean)
				cover.Visible = on
			end,
		}
	end

	return {
		group = group,
		add = add,
		setMode = function(m: Keys.Mode)
			mode = m
			for _, render in capRenders do
				render(m)
			end
		end,
	}
end

return Hotbar
