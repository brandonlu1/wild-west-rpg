--!strict
--[[
	Posse: your mates, as on the "HUD, the remaining pieces" canvas. On PC a
	plate each under the minimap, your own vitals smaller: the headshot, the
	name, how far when far off and the health tube; a mate knocked out shows
	a red rim, a grey head and the time left to revive them. On phones a
	round head each under Roblox's buttons, ringed by its health, with the
	revive time under it while down.

	Data, from the server's hud bit (ScreenController.claimHud):
	  "PosseBar"  { members = { { name, userId?, health, state, seconds? } } }
	              health 0 to 100; state "down" while knocked out, with
	              `seconds` to revive (counted down here)

	A private part of Hud.
]]

local Players = game:GetService("Players")

local UiFolder = script:FindFirstAncestor("Client").Ui
local Bars = require(UiFolder.Glass.Bars)
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local ClockWords = require(game:GetService("ReplicatedStorage").Shared.Util.ClockWords)
local Kit = require(script.Parent.Kit)

local Posse = {}

local C = Core.C
local F = Core.F

local MOST = 4 -- a posse is up to four: you and three mates
local ROW_RADIUS = 14
local ROW_EDGE = 4
local TILE_INSET = 6 -- the headshot tile's margin in its row
local TILE_RADIUS = 10
local TILE_FILL_ALPHA = 0.08
local TILE_RIM_ALPHA = 0.4
local HEAD_RADIUS = 8
local NAME_TOP = 10
local FAR_TOP = 11
local FAR_RIGHT = 12
local TUBE_TOP = 31
local TUBE_HEIGHT = 9
local TUBE_RIGHT = 14
local DOWN_TOP = 30
local FAR_FROM = 60 -- studs: nearer mates show no distance
local DOWN_HEAD = 0.5 -- a knocked-out mate's head: dimmed and greyed
local GREY = Color3.new(0.6, 0.6, 0.6)
local RING = 3 -- px: a phone head's health ring, outside its plate
local RING_HEALTH = Color3.fromHex("ff6a60")
local HEAD_ICON_SHARE = 0.6 -- the stand-in icon when a mate has no headshot

export type Member = { name: string, userId: number?, health: number, down: boolean, endsAt: number? }
export type Posse = {
	set: (data: any?) -> (),
	update: (character: Model?, clock: number) -> (),
	members: () -> { Member },
}

type Row = {
	root: GuiObject,
	plate: Core.Plate,
	head: ImageLabel,
	stand: ImageLabel,
	name: Core.Text?,
	far: Core.Text?,
	tube: Bars.Tube?,
	arc: Bars.Arc?,
	down: Core.Text,
}

local function headshot(parent: Instance, inset: number, round: boolean, iconSize: number): (ImageLabel, ImageLabel)
	local head = Core.image(parent, "Head", 4)
	head.Position = UDim2.fromOffset(inset, inset)
	head.Size = UDim2.new(1, -2 * inset, 1, -2 * inset)
	Core.corner(head, if round then nil else UDim.new(0, HEAD_RADIUS))
	local stand = Core.icon(parent, "character", iconSize, C.silverHi, 4)
	return head, stand
end

function Posse.new(gui: Instance, layout: HudLayout.Layout): Posse
	local spot = layout.posse
	local group = HudLayout.group(gui, layout.anchors.posse, layout)
	group.Name = "Posse"
	local texts = layout.text
	local rows: { Row } = {}
	local members: { Member } = {}

	local function pcRow(i: number): Row
		local w, h = assert(spot.w, "HudLayout: posse rows need a width"), spot.size
		local plate = Core.plate(group, `Mate{i}`, { radius = ROW_RADIUS, edge = ROW_EDGE, z = 2 })
		Core.place(plate.root, spot.x, spot.y + (i - 1) * (h + spot.gap), w, h)
		local tileSize = h - 2 * TILE_INSET
		local tile = Core.frame(plate.root, "Tile", 3)
		tile.Position = UDim2.fromOffset(TILE_INSET, TILE_INSET)
		tile.Size = UDim2.fromOffset(tileSize, tileSize)
		Core.slice(tile, Core.Art.plate, "fill", TILE_RADIUS, C.silver, 1 - TILE_FILL_ALPHA, 3)
		Core.slice(tile, Core.Art.plate, "rim", TILE_RADIUS, C.silver, 1 - TILE_RIM_ALPHA, 5)
		local head, stand = headshot(tile, 1, false, math.round(tileSize * HEAD_ICON_SHARE))

		local function word(name: string, options: Core.TextOptions, x: number, y: number, width: number): Core.Text
			local t = Core.text(plate.root, name, options)
			t.label.Position = UDim2.fromOffset(x, y)
			t.label.Size = UDim2.fromOffset(width, options.size)
			return t
		end
		local name = word("Name", { font = F.semibold, size = texts.posseName, colour = C.text, alignX = Enum.TextXAlignment.Left, z = 3 }, h, NAME_TOP, w - h - FAR_RIGHT)
		local far = word("Far", { font = F.semibold, size = texts.posseFar, colour = C.toneLight, alignX = Enum.TextXAlignment.Right, z = 3 }, h, FAR_TOP, w - h - FAR_RIGHT)
		local down = word("Down", { font = F.semibold, size = texts.posseTime, colour = C.warn, alignX = Enum.TextXAlignment.Left, z = 3 }, h, DOWN_TOP, w - h - FAR_RIGHT)
		local tube = Bars.tube(plate.root, "Health", { height = TUBE_HEIGHT, fill = Kit.HEALTH_FILL, trail = Kit.HEALTH_TRAIL, z = 3 })
		tube.root.Position = UDim2.fromOffset(h, TUBE_TOP)
		tube.root.Size = UDim2.fromOffset(w - h - TUBE_RIGHT, TUBE_HEIGHT)
		return { root = plate.root, plate = plate, head = head, stand = stand, name = name, far = far, tube = tube, arc = nil, down = down }
	end

	local function phoneHead(i: number): Row
		local size = spot.size
		local plate = Core.plate(group, `Mate{i}`, { radius = size / 2, edge = 3, round = true, z = 2 })
		Core.place(plate.root, spot.x + (i - 1) * (size + spot.gap), spot.y, size, size)
		local ringHolder = Core.frame(plate.root, "Ring", 5)
		ringHolder.Position = UDim2.fromOffset(-RING, -RING)
		ringHolder.Size = UDim2.new(1, 2 * RING, 1, 2 * RING)
		local arc = Bars.arc(ringHolder, RING, RING_HEALTH, 5)
		local head, stand = headshot(plate.root, RING, true, math.round(size * HEAD_ICON_SHARE))
		local down = Core.text(plate.root, "Down", { font = F.semibold, size = texts.posseTime, colour = C.warn, shadow = 0.3, z = 5 })
		down.label.AnchorPoint = Vector2.new(0.5, 0)
		down.label.Position = UDim2.new(0.5, 0, 1, RING)
		down.label.Size = UDim2.fromOffset(size + spot.gap, texts.posseTime)
		return { root = plate.root, plate = plate, head = head, stand = stand, name = nil, far = nil, tube = nil, arc = arc, down = down }
	end

	local function rowAt(i: number): Row
		local row = rows[i]
		if row == nil then
			row = if spot.rows then pcRow(i) else phoneHead(i)
			rows[i] = row
		end
		return row
	end

	local function paintRow(row: Row, member: Member, clock: number)
		row.root.Visible = true
		if member.userId then
			row.head.Image = string.format(Kit.HEADSHOT, member.userId)
		end
		row.head.Visible = member.userId ~= nil
		row.stand.Visible = member.userId == nil
		row.head.ImageColor3 = if member.down then GREY else Color3.new(1, 1, 1)
		row.head.ImageTransparency = if member.down then DOWN_HEAD else 0
		row.plate.setLook(if member.down then "warn" else "idle")
		local name = row.name
		if name then
			name.set(member.name)
		end
		local share = math.clamp(member.health / 100, 0, 1)
		local tube = row.tube
		if tube then
			tube.root.Visible = not member.down
			tube.set(share, clock)
		end
		local arc = row.arc
		if arc then
			arc.setColour(if member.down then C.warn else RING_HEALTH)
			arc.set(if member.down then 1 else share)
		end
		row.down.label.Visible = member.down
	end

	return {
		set = function(data: any?)
			table.clear(members)
			local list = if type(data) == "table" and type(data.members) == "table" then data.members else {}
			local clock = os.clock()
			for _, m in list do
				if type(m) ~= "table" or m.name == nil then
					continue
				end
				if #members == MOST then
					warn(`[Hud] PosseBar lists more than {MOST} members; the rest aren't drawn`)
					break
				end
				local seconds = Kit.num(m.seconds)
				local userId = Kit.num(m.userId)
				table.insert(members, {
					name = tostring(m.name),
					userId = if userId and userId > 0 then userId else nil,
					health = Kit.num(m.health) or 100,
					down = m.state == "down",
					endsAt = if seconds then clock + seconds else nil,
				})
			end
			for i, member in members do
				paintRow(rowAt(i), member, clock)
			end
			for i = #members + 1, #rows do
				rows[i].root.Visible = false
			end
		end,
		update = function(character: Model?, clock: number)
			local body = character and character.PrimaryPart
			for i, member in members do
				local row = rows[i]
				local tube = row.tube
				if tube then
					tube.step(clock)
				end
				local endsAt = member.endsAt
				if member.down then
					local left = if endsAt then ClockWords.countdown(endsAt - clock) else ""
					row.down.set(if row.name then `Knocked out · {left}` else left)
				end
				local far = row.far
				if far then
					local player = member.userId and Players:GetPlayerByUserId(member.userId)
					local part = player and player.Character and player.Character.PrimaryPart
					local d = if part and body then (part.Position - body.Position).Magnitude else 0
					far.label.Visible = d >= FAR_FROM
					if d >= FAR_FROM then
						far.set(Kit.metres(d))
					end
				end
			end
		end,
		members = function(): { Member }
			return members
		end,
	}
end

return Posse
