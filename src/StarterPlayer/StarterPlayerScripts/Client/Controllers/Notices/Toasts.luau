--!strict
--[[
	Toasts: short notes on HUD plates on the right (the top middle on
	phones), newest on top, two at a time: an icon in the note's tone, then
	the words. The same words again while one shows count up on it ("×2"); a
	"bad" one takes the warn plate and shakes as it lands. On a phone a big
	moment covers the lane: its toasts fade under it and come back after. A
	private part of Notices.

	  Toasts.new(gui, layout) -> View
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Motion = require(ReplicatedStorage.Shared.Notices.Motion)
local Queue = require(ReplicatedStorage.Shared.Notices.Queue)
local T = require(ReplicatedStorage.Shared.Notices.Times)
local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local Parts = require(script.Parent.Parts)
local Piece = require(script.Parent.Piece)
local View = require(script.Parent.View)

local Toasts = {}

local C = Core.C

local EDGE = 4
local BUMP = 0.06
local SETTLE = 0.075 -- seconds for a toast moving down the lane to close most of the way (CSS .22 s ease-out)
local COUNT_ROOM = 2.6 -- the count's room at the right, in text sizes
local GOOD = Color3.fromHex("8fe3a0") -- the canvas's good tone
-- The shake: offsets at 20%, 40%, 60% and 80% of Times.shake (the canvas's keyframes).
local SHAKE = { 0, -3, 3, -2, 1, 0 }

type Tone = { look: Core.Look, colour: Color3 }
local TONES: { [Queue.Tone]: Tone } = {
	plain = { look = "idle", colour = C.silverHi },
	good = { look = "idle", colour = GOOD },
	gift = { look = "idle", colour = C.gold },
	bad = { look = "warn", colour = C.warn },
}

type Slot = {
	piece: Piece.Piece,
	plate: Core.Plate,
	icon: ImageLabel,
	words: Core.Text,
	count: Core.Text,
	shownId: number?,
	shownText: string?,
	shownTone: string?,
	shownIcon: string?,
	shownCount: number?,
	y: number,
}

local function shakeAt(t: number): number
	if t <= 0 or t >= 1 then
		return 0
	end
	local at = t * (#SHAKE - 1)
	local i = math.floor(at)
	return SHAKE[i + 1] + (SHAKE[i + 2] - SHAKE[i + 1]) * (at - i)
end

function Toasts.new(gui: Instance, layout: HudLayout.Layout): View.View
	local lane = layout.notices.toasts
	local countRoom = math.round(lane.font * COUNT_ROOM)
	local group = HudLayout.group(gui, layout.anchors.toasts, layout)
	group.Name = "Toasts"

	local slots: { Slot } = {}
	for i = 1, lane.most + 1 do -- one more than show, for the one leaving
		local piece = Piece.new(group, `Toast{i}`, Vector2.new(1, 0.5), 5)
		local plate = Core.plate(piece.root, "Plate", { radius = lane.radius, edge = EDGE, z = 5 })
		plate.root.Size = UDim2.fromScale(1, 1)
		local icon = Core.icon(plate.root, "check", lane.icon, GOOD, 6)
		icon.AnchorPoint = Vector2.new(0, 0.5)
		icon.Position = UDim2.new(0, lane.padLeft, 0.5, 0)
		local words = Parts.text(plate.root, "Words", "say", lane.font, 6)
		words.label.TextXAlignment = Enum.TextXAlignment.Left
		words.label.TextTruncate = Enum.TextTruncate.AtEnd
		words.label.AnchorPoint = Vector2.new(0, 0.5)
		local count = Parts.text(plate.root, "Count", "value", lane.font, 6)
		count.label.TextXAlignment = Enum.TextXAlignment.Right
		count.label.AnchorPoint = Vector2.new(1, 0.5)
		count.label.Position = UDim2.new(1, -lane.padRight, 0.5, 0)
		count.label.Size = UDim2.fromOffset(countRoom, Parts.lineHeight("value", lane.font))
		slots[i] = {
			piece = piece,
			plate = plate,
			icon = icon,
			words = words,
			count = count,
			shownId = nil,
			shownText = nil,
			shownTone = nil,
			shownIcon = nil,
			shownCount = nil,
			y = 0,
		}
	end

	-- Lays out the words between the icon and the count, as each shows.
	local function arrange(slot: Slot, hasIcon: boolean, hasCount: boolean)
		local left = lane.padLeft + (if hasIcon then lane.icon + lane.gapIn else 0)
		local right = lane.padRight + (if hasCount then countRoom + lane.gapIn else 0)
		slot.words.label.Position = UDim2.new(0, left, 0.5, 0)
		slot.words.label.Size = UDim2.new(1, -left - right, 0, Parts.lineHeight("say", lane.font))
	end

	local function fill(slot: Slot, toast: Queue.Toast)
		local tone = TONES[toast.tone] or TONES.plain
		local hasIcon = toast.icon ~= "" and Core.hasIcon(toast.icon)
		slot.piece.restyle(function()
			slot.plate.setLook(tone.look)
			slot.icon.Visible = hasIcon
			if hasIcon then
				Core.setIcon(slot.icon, toast.icon)
			end
			slot.icon.ImageColor3 = tone.colour
			slot.count.label.TextColor3 = tone.colour
			slot.count.label.Visible = toast.count > 1
		end)
		slot.words.set(toast.text)
		slot.count.set(`×{toast.count}`)
		arrange(slot, hasIcon, toast.count > 1)
		slot.shownId = toast.id
		slot.shownText = toast.text
		slot.shownTone = toast.tone
		slot.shownIcon = toast.icon
		slot.shownCount = toast.count
	end

	local lastNow: number? = nil
	local function draw(state: View.Now)
		local now = state.now
		local dt = if lastNow then math.max(0, now - lastNow) else 0
		lastNow = now
		local follow = 1 - math.exp(-dt / SETTLE)
		local cover = state.queue:laneCover(now)
		local open = if cover then 1 - Motion.moment(now - (cover.start :: number)) else 1
		local taken: { [number]: boolean } = {}
		for _, shown in state.queue:shownToasts(now, state.level) do
			local toast = shown.item
			local slot = slots[toast.slot or 0]
			if slot == nil or taken[toast.slot :: number] then
				continue
			end
			taken[toast.slot :: number] = true
			local target = shown.rank * (lane.h + lane.gap)
			local changed = slot.shownTone ~= toast.tone or slot.shownIcon ~= toast.icon or slot.shownCount ~= toast.count
			if slot.shownId ~= toast.id then
				fill(slot, toast)
				slot.y = target
			elseif changed then
				fill(slot, toast)
			elseif slot.shownText ~= toast.text then
				slot.words.set(toast.text)
				slot.shownText = toast.text
			end
			slot.y += (target - slot.y) * follow
			local start = toast.start :: number
			local inT = Motion.ease((now - start) / T.toastIn)
			local fading = Motion.clamp01((now - (Queue.toastEnd(toast) - T.toastFade)) / T.toastFade)
			local scale = if toast.bumpAt then Motion.pop(now - toast.bumpAt, T.pop, BUMP) else 1
			local shake = if toast.tone == "bad" then shakeAt((now - start - T.toastIn) / T.shake) else 0
			slot.piece.place(lane.x, lane.y + slot.y, lane.w, lane.h)
			slot.piece.draw(inT * (1 - fading) * open, scale, (1 - inT) * lane.slide + shake, 0)
		end
		for i, slot in slots do
			if not taken[i] then
				slot.piece.draw(0)
				slot.shownId = nil
			end
		end
	end

	return { draw = draw }
end

return Toasts
