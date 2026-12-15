--!strict
--[[
	Minimap: the top right on PC, the tracked quest under it (the "HUD, the
	remaining pieces" canvas drew it top left; Ui.HudLayout says why it
	moved): the Map page's picture (Ui.MapArt) round the player, north up,
	with the player's arrow turned to where they face, the marks the server
	sends and the posse's mates as dots. A click opens the Map. Phones have
	none (the compass's tap opens the Map there).

	Data, from the server's hud bit (ScreenController.claimHud):
	  "Minimap"   { markers = { { name, kind, x, z } } }   kind "quest" (gold,
	              with its distance, held at the edge when off the map),
	              "town" or "event" (shown while on the map)
	Mates come from the posse (setMates): a dot each, red while down.

	A private part of Hud.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MapView = require(ReplicatedStorage.Shared.Progression.MapView)
local WorldMap = require(ReplicatedStorage.Shared.Tables.WorldMap)
local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local MapArt = require(UiFolder.MapArt)
local Kit = require(script.Parent.Kit)

local Minimap = {}

local C = Core.C
local F = Core.F

local RADIUS = 20
local EDGE = 5
local INSET = 6 -- px between the plate's edge and the map
local VIEW_STUDS = 720 -- world studs across the map's window
local MAP_SHADE = Color3.new(0.8, 0.8, 0.8) -- the canvas's brightness(.8), so the marks stand out
local INNER_SHADOW_ALPHA = 0.55
local MARK_ICON = 18
local ME_ICON = 20
local MATE_DOT = 12
local MATE_RING = 2
local MATE_RING_ALPHA = 0.75
local EDGE_KEEP = 10 -- px a quest mark held at the edge keeps from it
local DISTANCE_GAP = 3
local NORTH_TOP = 3
local TILE_OVERLAP = 1 -- px, so no seam shows between tiles

type Kind = "quest" | "town" | "event"
local KINDS: { [Kind]: { icon: string, colour: Color3, held: boolean } } = {
	quest = { icon = "quests", colour = C.gold, held = true },
	town = { icon = "town", colour = C.cream, held = false },
	event = { icon = "shard", colour = C.cream, held = false },
}

export type Mate = { userId: number, down: boolean }
export type Minimap = {
	update: (character: Model?) -> (),
	setMarks: (data: any?) -> (),
	setMates: (mates: { Mate }) -> (),
}

type Mark = { x: number, z: number, icon: ImageLabel, kind: Kind, distance: Core.Text? }

function Minimap.new(gui: Instance, layout: HudLayout.Layout, actions: { openTab: (tab: string) -> () }): Minimap?
	local box = layout.minimap
	if box == nil then
		return nil
	end
	local group = HudLayout.group(gui, layout.anchors.minimap, layout)
	group.Name = "Minimap"
	local plate = Core.plate(group, "Plate", { radius = RADIUS, edge = EDGE, button = true, z = 2 })
	local root = plate.root :: TextButton
	Core.place(root, box.x, box.y, box.w, box.h)
	Core.pressable(root, 1.02, 0.98, function(over: boolean)
		plate.setLook(if over then "hover" else "idle")
	end)
	root.Activated:Connect(function()
		actions.openTab("Map")
	end)
	root.Visible = false

	local side = box.w - 2 * INSET
	local view = Core.frame(root, "View", 3)
	view.Position = UDim2.fromOffset(INSET, INSET)
	view.Size = UDim2.fromOffset(side, side)
	view.ClipsDescendants = true

	-- The whole territory at the minimap's scale, moved under the window each frame.
	local mapPx = side * WorldMap.SIZE / VIEW_STUDS
	local map = Core.frame(view, "Map", 3)
	map.Size = UDim2.fromOffset(mapPx, mapPx)
	local across = MapArt.tilesAcross
	local tilePx = mapPx / across
	for i, image in MapArt.tiles do
		local column, row = (i - 1) % across, (i - 1) // across
		local tile = Core.image(map, `Tile{i}`, 3)
		tile.Image = image
		tile.ImageColor3 = MAP_SHADE
		tile.Position = UDim2.fromOffset(column * tilePx, row * tilePx)
		tile.Size = UDim2.fromOffset(tilePx + TILE_OVERLAP, tilePx + TILE_OVERLAP)
	end
	local shade = Core.atlasImage(view, "Shade", Core.Art.vignette, 4)
	shade.Size = UDim2.fromScale(1, 1)
	shade.ImageColor3 = C.night
	shade.ImageTransparency = 1 - INNER_SHADOW_ALPHA

	local north = Core.text(view, "North", { font = F.display, size = layout.text.mapMark, colour = C.gold, shadow = 0.4, z = 6 })
	north.label.AnchorPoint = Vector2.new(0.5, 0)
	north.label.Position = UDim2.new(0.5, 0, 0, NORTH_TOP)
	north.label.Size = UDim2.fromOffset(layout.text.mapMark * 2, layout.text.mapMark)
	north.set("N")

	local me = Core.icon(view, "arrow", ME_ICON, C.cream, 7)

	local marks: { Mark } = {}
	local mates: { Mate } = {}
	local mateDots: { Frame } = {}

	local function clearMarks()
		for _, mark in marks do
			mark.icon:Destroy()
		end
		table.clear(marks)
	end

	local function mateDot(i: number): Frame
		local dot = mateDots[i]
		if dot == nil then
			dot = Core.frame(view, `Mate{i}`, 5)
			dot.AnchorPoint = Vector2.new(0.5, 0.5)
			dot.Size = UDim2.fromOffset(MATE_DOT, MATE_DOT)
			dot.BackgroundTransparency = 0
			Core.corner(dot)
			Core.stroke(dot, C.night, MATE_RING, 1 - MATE_RING_ALPHA)
			mateDots[i] = dot
		end
		return dot
	end

	-- Window px of a world spot, with the player at the middle.
	local function project(x: number, z: number, px: number, pz: number): (number, number)
		local k = side / VIEW_STUDS
		return side / 2 + (x - px) * k, side / 2 + (z - pz) * k
	end

	local function inside(x: number, y: number, keep: number): boolean
		return x >= keep and y >= keep and x <= side - keep and y <= side - keep
	end

	return {
		update = function(character: Model?)
			local body = character and character.PrimaryPart
			root.Visible = body ~= nil
			if body == nil then
				return
			end
			local at = body.Position
			local fx, fz = MapView.fraction(at.X, at.Z)
			map.Position = UDim2.fromOffset(side / 2 - fx * mapPx, side / 2 - fz * mapPx)
			local look = body.CFrame.LookVector
			me.Rotation = MapView.bearing(look.X, look.Z)

			for _, mark in marks do
				local x, y = project(mark.x, mark.z, at.X, at.Z)
				local spec = KINDS[mark.kind]
				local shown = spec.held or inside(x, y, 0)
				mark.icon.Visible = shown
				if shown and spec.held then
					-- Off the map, the quest's mark waits at the edge on its way.
					local dx, dy = x - side / 2, y - side / 2
					local reach = side / 2 - EDGE_KEEP
					local over = math.max(math.abs(dx), math.abs(dy)) / reach
					if over > 1 then
						x, y = side / 2 + dx / over, side / 2 + dy / over
					end
				end
				mark.icon.Position = UDim2.fromOffset(x, y)
				local distance = mark.distance
				if distance then
					distance.set(Kit.metres(math.sqrt((mark.x - at.X) ^ 2 + (mark.z - at.Z) ^ 2)))
					distance.label.Visible = shown
				end
			end

			local shownDots = 0
			for _, mate in mates do
				local player = Players:GetPlayerByUserId(mate.userId)
				local part = player and player.Character and player.Character.PrimaryPart
				if part == nil then
					continue
				end
				local x, y = project(part.Position.X, part.Position.Z, at.X, at.Z)
				if not inside(x, y, MATE_DOT / 2) then
					continue
				end
				shownDots += 1
				local dot = mateDot(shownDots)
				dot.Visible = true
				dot.Position = UDim2.fromOffset(x, y)
				dot.BackgroundColor3 = if mate.down then C.warn else C.silverHi
			end
			for i = shownDots + 1, #mateDots do
				mateDots[i].Visible = false
			end
		end,
		setMarks = function(data: any?)
			clearMarks()
			local list = if type(data) == "table" and type(data.markers) == "table" then data.markers else {}
			for _, row in list do
				local kind = if type(row) == "table" then row.kind else nil
				local spec = if type(kind) == "string" then (KINDS :: any)[kind] else nil
				local x, z = if type(row) == "table" then Kit.num(row.x) else nil, if type(row) == "table" then Kit.num(row.z) else nil
				if spec == nil or x == nil or z == nil then
					warn(`[Hud] a Minimap marker needs a kind (quest, town, event), x and z: {kind}`)
					continue
				end
				local icon = Core.icon(view, spec.icon, MARK_ICON, spec.colour, 5)
				icon.Name = tostring(row.name or kind)
				local distance: Core.Text? = nil
				if kind == "quest" then
					local d = Core.text(icon, "Distance", {
						font = F.bold,
						size = layout.text.mapMark,
						colour = C.goldHi,
						shadow = 0.3,
						alignX = Enum.TextXAlignment.Left,
						z = 6,
					})
					d.label.AutomaticSize = Enum.AutomaticSize.X
					d.label.AnchorPoint = Vector2.new(0, 0.5)
					d.label.Position = UDim2.new(1, DISTANCE_GAP, 0.5, 0)
					d.label.Size = UDim2.fromOffset(0, layout.text.mapMark)
					distance = d
				end
				table.insert(marks, { x = x, z = z, icon = icon, kind = kind :: Kind, distance = distance })
			end
		end,
		setMates = function(list: { Mate })
			mates = list
		end,
	}
end

return Minimap
