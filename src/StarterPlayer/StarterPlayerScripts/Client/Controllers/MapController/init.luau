--!strict
--[[
	MapController (client)
	The Map tab's page in the menu shell (M, or the HUD compass): the territory
	on the left (Chart), the found places and the picked one's card on the
	right (Side).

	Architecture: UI (client side).
	Flow: ScreenController (the tab and its data) -> MapController -> UiIntents
	      (Map.Waypoint, Map.ClearWaypoint) -> Server Progression/Map

	The server sends the found places and the pinned place's id; distances,
	headings and "you are here" are worked out on this device from the
	character, only while the page is up.

	  MapController.showPlace(id)  opens the Map tab on that place, if found
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Format = require(ReplicatedStorage.Shared.Util.Format)
local MapView = require(ReplicatedStorage.Shared.Progression.MapView)
local Places = require(ReplicatedStorage.Shared.Tables.Places)
local Ui = require(script.Parent.Parent.Ui)
local Chart = require(script.Chart)
local Layouts = require(script.Layout)
local Side = require(script.Side)

local MapController = {}

MapController.Needs = { "ScreenController" }

local REFRESH_SECONDS = 0.25 -- how often distances are written again

local controllers: any
local wanted: string? = nil -- a place another page asked to see, until the map has its data

-- The player's (x, z) and compass bearing; nil while there's no character.
local function standing(): (number?, number?, number)
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") then
		return nil, nil, 0
	end
	local look = root.CFrame.LookVector
	return root.Position.X, root.Position.Z, MapView.bearing(look.X, look.Z)
end

local function far(place: Places.Place): (string, string, boolean)
	local x, z = standing()
	if x == nil or z == nil then
		return "-", "", false
	end
	local dx, dz = place.x - x, place.z - z
	return Format.metres(math.sqrt(dx * dx + dz * dz)), MapView.heading(dx, dz), place.contains(x, z)
end

local function build()
	local layout = Layouts[Ui.HudLayout.current().name]
	assert(layout, "MapController: no layout for this screen")

	local page: Frame
	local chart: Chart.Chart
	local side: Side.Side
	local state: MapView.State? = nil
	local selected: Places.Place? = nil
	local ticking: RBXScriptConnection? = nil
	local sinceRefresh = 0

	-- Distances and headings move with the player; the rest only with data and picks.
	local function refresh()
		local pinned = state and state.pinned
		if pinned then
			local distance, towards = far(pinned)
			chart.banner(`{distance} {towards}`)
		end
		side.render({
			places = if state then state.places else nil,
			pinned = pinned,
			selected = selected,
			far = far,
		})
	end

	local function redraw()
		chart.show(state, selected)
		refresh()
	end

	local function ask(intent: string, payload: { [string]: any })
		local screens = controllers.ScreenController
		screens.request(intent, payload, function(ok, err)
			if not ok then
				screens.toast(screens.describe(intent, err), "bad")
			end
		end)
	end

	local function clearWaypoint()
		ask("Map.ClearWaypoint", {})
	end

	local function frame(dt: number)
		chart.player(standing())
		sinceRefresh += dt
		if sinceRefresh >= REFRESH_SECONDS then
			sinceRefresh = 0
			refresh()
		end
	end

	local function open()
		selected = nil
		sinceRefresh = 0
		page.Visible = true
		chart.player(standing())
		local x, z = standing()
		local home = Places.byId.Dustwater
		chart.open(MapView.fraction(x or home.x, z or home.z))
		ticking = RunService.PreRender:Connect(frame)
	end

	-- Picks the asked-for place once the found places are known.
	local function showWanted()
		local id = wanted
		if id == nil or state == nil then
			return
		end
		wanted = nil
		for _, place in state.places do
			if place.id == id then
				selected = place
				chart.centre(MapView.fraction(place.x, place.z))
				return
			end
		end
		local place = Places.byId[id]
		if place then
			controllers.ScreenController.toast("You haven't found that place yet.", "bad")
		end
	end

	page = controllers.ScreenController.claimPage("Map", {
		show = function(data: any, isSample: boolean)
			if ticking == nil then
				open()
			end
			state = nil
			if not isSample then
				local read, problems = MapView.read(data)
				for _, problem in problems do
					warn(`[MapController] {problem}`)
				end
				state = read
			end
			showWanted()
			redraw()
		end,
		hide = function()
			page.Visible = false
			local connection = ticking
			if connection then
				connection:Disconnect()
				ticking = nil
			end
		end,
	})

	chart = Chart.new(page, layout, {
		pick = function(place)
			selected = place
			redraw()
		end,
		clearWaypoint = clearWaypoint,
	})
	side = Side.new(page, layout, {
		choose = function(place)
			selected = place
			chart.centre(MapView.fraction(place.x, place.z))
			redraw()
		end,
		close = function()
			selected = nil
			redraw()
		end,
		set = function(place)
			ask("Map.Waypoint", { place = place.id })
		end,
		clear = clearWaypoint,
	})
end

function MapController.showPlace(id: string)
	wanted = id
	controllers.ScreenController.toggleSatchel("Map")
end

function MapController.init(registry)
	controllers = registry
	build()
end

function MapController.start() end

return MapController
