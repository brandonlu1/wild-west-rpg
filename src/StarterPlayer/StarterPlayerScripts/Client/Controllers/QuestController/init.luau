--!strict
--[[
	QuestController (client)
	The Quests tab's page in the menu shell (J, or the HUD's quest card), in four
	views: Story, My Quests (jobs taken from the board), Daily and Achievements.
	It also draws the job board screen (BoardScreen).

	Architecture: UI (client side).
	Flow: ScreenController (the tab and its data) -> QuestController -> UiIntents
	      (Quests.*, JobBoard.*) -> Server Quests, Achievements, JobBoard

	The server sends what each view lists; picking, the view shown and the
	achievement category live here. Layout: PC and landscape phones.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Story = require(ReplicatedStorage.Shared.Tables.Story)
local Ui = require(script.Parent.Parent.Ui)
local BoardScreen = require(script.BoardScreen)
local DailyView = require(script.DailyView)
local Entries = require(script.Entries)
local FeatsView = require(script.FeatsView)
local Layouts = require(script.Layout)
local LogView = require(script.LogView)
local Parts = require(script.Parts)

local Glass = Ui.Glass
local Core = Glass.Core
local C = Glass.C
local F = Glass.F

local QuestController = {}

QuestController.Needs = { "ScreenController", "MapController" }

local BOARD_PLACE = "Dustwater"
local CLOCK_SECONDS = 15 -- how often the daily countdown is written again
local WAITING = "Waiting for your quests from the server…"
local VIEWS = {
	{ key = "story", label = "STORY", short = "STORY" },
	{ key = "jobs", label = "MY QUESTS", short = "QUESTS" },
	{ key = "daily", label = "DAILY", short = "DAILY" },
	{ key = "feats", label = "ACHIEVEMENTS", short = "FEATS" },
}

local controllers: any

local function countdown(until_: number): string
	local minutes = math.max(0, math.ceil((until_ - Workspace:GetServerTimeNow()) / 60))
	return `{minutes // 60}h {minutes % 60}m`
end

local function build()
	local layout = Layouts[Ui.HudLayout.current().name]
	assert(layout, "QuestController: no layout for this screen")

	local page: Frame
	local data: any = nil
	local view = "story"
	local category = "all"
	local picked: { [string]: string } = {}
	local armed: string? = nil
	local scrolled: { [string]: Vector2 } = {}
	local scroller: ScrollingFrame? = nil
	local shownView = view
	local info: TextLabel? = nil
	local clock: RBXScriptConnection? = nil
	local sinceTick = 0
	local redraw: () -> ()

	local function ask(intent: string, payload: { [string]: any })
		local screens = controllers.ScreenController
		screens.request(intent, payload, function(ok, err)
			if not ok then
				screens.toast(screens.describe(intent, err), "bad")
			end
		end)
	end

	local function track(quest: string, tracked: boolean)
		ask(if tracked then "Quests.Untrack" else "Quests.Track", { quest = quest })
	end

	local function showOnMap(place: string)
		controllers.MapController.showPlace(place)
	end

	local function infoWords(): string
		if view == "story" then
			return Story.act
		elseif view == "jobs" then
			return `Tracked {data.tracked} / {data.maxTracked}`
		elseif view == "daily" then
			local left = countdown(data.resetAt)
			return if layout.phone then `Resets in {left}` else `{data.dailyDone} of 3 claimed · New jobs in {left}`
		end
		local earned, total = 0, 0
		for _, feat in data.feats or {} do
			earned += feat.claimed
			total += feat.tiers
		end
		return `{earned} of {total} earned`
	end

	local function badge(key: string): number
		if key == "daily" then
			local ready = 0
			for _, card in data.daily do
				if card.status == "ready" then
					ready += 1
				end
			end
			return ready
		end
		return if key == "feats" then FeatsView.waiting(data.feats or {}, "all") else 0
	end

	local function header()
		local width = math.floor(layout.tabsW / #VIEWS)
		for i, entry in VIEWS do
			local label = if layout.phone then entry.short else entry.label
			local tab = Core.button(page, label, if view == entry.key then "primary" else "secondary", Vector2.new(width - 4, layout.bar - 6))
			tab.root.Position = UDim2.fromOffset((i - 1) * width, 3)
			tab.label.TextSize = layout.tabText
			tab.label.Size = UDim2.new(1, -4, 1, 0)
			tab.label.Position = UDim2.fromOffset(2, 0)
			tab.button.Activated:Connect(function()
				view, armed = entry.key, nil
				redraw()
			end)
			local waiting = badge(entry.key)
			if waiting > 0 then
				local dot = Core.frame(tab.root, "Badge", 5)
				dot.BackgroundTransparency = 0
				dot.BackgroundColor3 = C.gold
				dot.AnchorPoint = Vector2.new(0.5, 0.5)
				dot.Position = UDim2.new(1, -5, 0, 4)
				dot.Size = UDim2.fromOffset(16, 16)
				Core.corner(dot)
				Parts.text(dot, tostring(waiting), 0, 0, 16, 16, {
					font = F.bold,
					size = 11,
					colour = C.onCream,
					alignX = Enum.TextXAlignment.Center,
					z = 6,
				})
			end
		end
		info = nil
		-- on phones the list views' detail fills that side, and the cycle button sits at its end
		local x = layout.tabsW + layout.gap
		local room = layout.w - x - (if layout.phone and view == "feats" then layout.feats.cycle + layout.gap else 0)
		if not layout.phone or view == "daily" or view == "feats" then
			info = Parts.text(page, infoWords(), x, 0, room, layout.bar, {
				size = layout.info,
				colour = C.toneLight,
				alignX = Enum.TextXAlignment.Right,
			})
		end
	end

	-- The picked entry of a list view, or its first one.
	local function pickOf(entries: { Entries.Entry }): string?
		local first: string? = nil
		for _, entry in entries do
			if entry.key then
				if entry.key == picked[view] then
					return entry.key
				end
				first = first or entry.key
			end
		end
		return first
	end

	local function list(): ScrollingFrame
		local entries = if view == "story" then Entries.story(data) else Entries.jobs(data)
		return LogView.draw(page, layout, {
			entries = entries,
			picked = pickOf(entries),
			armed = armed,
			board = view == "jobs",
		}, {
			pick = function(key)
				picked[view], armed = key, nil
				redraw()
			end,
			star = track,
			map = showOnMap,
			board = function()
				showOnMap(BOARD_PLACE)
			end,
			abandon = function(quest)
				if armed == quest then
					armed = nil
					ask("Quests.Abandon", { quest = quest })
				else
					armed = quest
					redraw()
				end
			end,
		})
	end

	redraw = function()
		if scroller then
			scrolled[shownView] = scroller.CanvasPosition
		end
		scroller, shownView = nil, view
		page:ClearAllChildren()
		if data == nil then
			info = nil
			Parts.text(page, WAITING, 0, 0, layout.w, layout.h, {
				size = layout.detail.about,
				colour = C.sub,
				alignX = Enum.TextXAlignment.Center,
			})
			return
		end
		header()
		if view == "daily" then
			DailyView.draw(page, layout, data.daily, {
				claim = function(quest)
					ask("Quests.Claim", { quest = quest })
				end,
				map = showOnMap,
				star = track,
			})
		elseif view == "feats" then
			scroller = FeatsView.draw(page, layout, data.feats or {}, category, {
				category = function(key)
					category = key
					scrolled.feats = Vector2.zero
					scroller = nil
					redraw()
				end,
				claim = function(feat)
					ask("Quests.ClaimFeat", { feat = feat })
				end,
			})
		else
			scroller = list()
		end
		local drawn, at = scroller, scrolled[view]
		if drawn and at then
			-- the canvas has its size a frame later
			task.defer(function()
				drawn.CanvasPosition = at
			end)
		end
	end

	local function tick(dt: number)
		sinceTick += dt
		if sinceTick >= CLOCK_SECONDS then
			sinceTick = 0
			if info and data then
				info.Text = infoWords()
			end
		end
	end

	page = controllers.ScreenController.claimPage("Quests", {
		show = function(sent: any, isSample: boolean)
			data = if not isSample and type(sent) == "table" and sent.story then sent else nil
			page.Visible = true
			if clock == nil then
				clock = RunService.Heartbeat:Connect(tick)
			end
			redraw()
		end,
		hide = function()
			page.Visible = false
			armed = nil
			local connection = clock
			if connection then
				connection:Disconnect()
				clock = nil
			end
		end,
	})
end

function QuestController.init(registry)
	controllers = registry
	build()
	BoardScreen.claim(registry.ScreenController)
end

function QuestController.start() end

return QuestController
