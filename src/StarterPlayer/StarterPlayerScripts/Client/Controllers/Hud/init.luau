--!strict
--[[
	Hud: the in-game HUD in the glass look, as drawn on the HUD canvas
	(https://claude.ai/artifact/R8Ke1QC5D6tAGhCSViZHzR; user, 2026-12-13:
	"can we build these UI's so they show up in my game?"). Placed by
	Ui.HudLayout: PC drawn at 1920x1080, phones (landscape) at 844x390, each
	piece pinned to its corner and scaled to the screen.

	  bottom left    level badge, health, stamina, the XP line, status
	                 effects and boosts above them (Vitals; top left on phones)
	  bottom middle  the hotbar: items, a starred divider, moves (Hotbar)
	  bottom right   the magazine of the gun in hand (Ammo; the pad's Load
	                 button on phones)
	  top middle     the compass, the zone chip with the clock, the zone
	                 banner, a live event's chip (Compass)
	  top right      PC: the minimap (Minimap) over the tracked quest
	                 (Corner); phones: money, the menu buttons and the quest
	                 (Corner). A run's objective takes the quest's place
	                 (Objective)
	  top left       the posse (Posse)
	  phones         round touch buttons by the jump button (Pad); in town
	                 the fight buttons step aside for TALK (TownPad)
	  middle         the tool wheel (ToolWheel) and the spyglass's view
	                 (Spyglass), both driven by ToolController

	The later pieces are the "HUD, the remaining pieces" canvas's
	(https://claude.ai/artifact/1fpLzKq5qv9APKfwBYfNvh; user, 2026-12-14:
	"sure lets do it").

	Key caps show the input actions' own keys (Keys): keyboard keys, or
	gamepad buttons when a gamepad is the preferred input, none on touch.
	While the menu is open everything but the hotbar steps aside.

	Health, stamina, the dash and the magazine are read every frame. The
	rest is the server's hud bits (Shared/Screens/Hud: Level, Working,
	StatusEffects, Boosts, Money, Compass, ZoneStatus, EventBanner,
	TrackedQuest, Objective, Minimap, PosseBar, Spyglass, TownPad), claimed
	from ScreenController, so a backend's UiBridge.set(player, id, data)
	lands straight in the HUD. The clock is the client's own (DayClock) and
	the tool wheel ToolController's, so Clock and ToolWheel are claimed with
	nothing to draw. In Studio the dev list (F6) shows a bit's sample, and a
	small note in the bottom right lists the samples showing.

	Other controllers put their own slot in the hotbar and keep driving it:

		local slot = controllers.Hud.slot("Brand", { name = "Brand", order = 5, side = "moves", action = "Brand" })
		slot.setCooldown(left, total); slot.setLit(true); ...

	(call it from start(), after every init). Orders: 1 to 4 are the
	loadout's (1 the pistols and 2 the long gun, LoadoutController; 3 and 4
	kept for the blade and the throwable), 7 the tool (ToolController); on
	the moves side 5 the Brand, 6 Dodge. `action` shows that input's keys
	and makes a tap or click on the slot that input (its Touch binding).
	On phones a move whose action has a pad spot (HudLayout.PHONE.pad) is a
	pad button instead; the slot methods drive it the same way.

	  Hud.padButton(action, spec) -> PadButton?   a touch button on phones
	      (Fire, Aim...), nil on PC; MovementController makes its own
	  Hud.hide(reason, hidden)   the whole HUD steps away while any reason
	      holds it (a talk, DialogueController)
	  Hud.toolWheel() -> ToolWheel.Wheel   the wheel ToolController opens
	  Hud.setLens(share)   the spyglass's view, 0 to 1 as the glass comes to
	      the eye; all but the vitals step aside while it shows
	  Hud.spyglass() -> Spyglass.Lens      its onClose (the phone's CLOSE)

	Hud owns the Dodge slot and replaces Roblox's own health bar.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")

local Movement = require(ReplicatedStorage.Shared.Movement)
local Dodge = require(ReplicatedStorage.Shared.Movement.Dodge)
local UiFolder = script:FindFirstAncestor("Client").Ui
local Core = require(UiFolder.Glass.Core)
local HudLayout = require(UiFolder.HudLayout)
local Ammo = require(script.Ammo)
local Compass = require(script.Compass)
local Corner = require(script.Corner)
local Hotbar = require(script.Hotbar)
local Keys = require(UiFolder.Keys)
local Kit = require(script.Kit)
local Minimap = require(script.Minimap)
local Objective = require(script.Objective)
local Pad = require(script.Pad)
local Posse = require(script.Posse)
local Spyglass = require(script.Spyglass)
local ToolWheel = require(script.ToolWheel)
local TownPad = require(script.TownPad)
local Vitals = require(script.Vitals)

local Hud = {}

export type Slot = Kit.Slot
export type SlotSpec = Kit.SlotSpec
export type PadButton = Pad.PadButton
export type PadSpec = Pad.ButtonSpec

local DISPLAY_ORDER = 4 -- over the world's labels, under ScreenController's screens (12+)
local DODGE_ORDER = 6
local NOTE_TEXT = 12
local NOTE_MARGIN = Vector2.new(12, 6)
local TOOL_INPUT = "Tool" -- the wheel's hint shows its keys
-- Roblox's parts this HUD stands in for: the health bar (Vitals), and the player list,
-- which opens over the minimap on PC and on Tab, the hub's key.
local ROBLOX_PARTS_OFF = { Enum.CoreGuiType.Health, Enum.CoreGuiType.PlayerList }
local NAMES = { -- for the Studio note
	Level = "Level",
	Working = "Trade",
	StatusEffects = "Effects",
	Boosts = "Boosts",
	Money = "Money",
	Compass = "Compass",
	ZoneStatus = "Zone",
	EventBanner = "Event",
	TrackedQuest = "Quest",
	Objective = "Run",
	Minimap = "Minimap",
	PosseBar = "Posse",
	Spyglass = "Spyglass",
	TownPad = "Town pad",
}

local localPlayer = Players.LocalPlayer
local layout = HudLayout.current()
local controllers: any
local gui: ScreenGui
local main: Frame -- every piece but the hotbar: steps aside while the menu is open
local rest: Frame -- every piece in main but the vitals: steps aside while the spyglass is up
local pad: Pad.Pad
local hotbar: Hotbar.Hotbar
local vitals: Vitals.Vitals
local ammo: Ammo.Ammo
local compass: Compass.Compass
local corner: Corner.Corner
local minimap: Minimap.Minimap?
local posse: Posse.Posse
local objective: Objective.Objective
local townPad: TownPad.TownPad?
local wheel: ToolWheel.Wheel
local lens: Spyglass.Lens
local dodgeSlot: Slot
local dodge: Dodge.Kind -- what the slot shows
local sampleNote: TextLabel
local onSamples: { [string]: boolean } = {}
local hiders: { [string]: true } = {}

function Hud.slot(id: string, spec: SlotSpec): Slot
	local action = spec.action
	if spec.side == "moves" and action and pad.has(action) then
		-- A pad button keeps the picture it starts with unless setIcon names a known one.
		local button = pad.button(action, {
			icon = spec.icon or "brand",
			label = spec.name,
			tint = spec.tint,
			renames = spec.renames,
		})
		return assert(button, `Hud.slot '{id}': the pad has no {action} spot`)
	end
	return hotbar.add(id, spec)
end

function Hud.padButton(action: string, spec: PadSpec): PadButton?
	return pad.button(action, spec)
end

-- The whole HUD, hotbar and pad buttons too, steps away while any `reason` holds it.
function Hud.hide(reason: string, hidden: boolean)
	hiders[reason] = if hidden then true else nil
	gui.Enabled = next(hiders) == nil
end

function Hud.toolWheel(): ToolWheel.Wheel
	return wheel
end

function Hud.spyglass(): Spyglass.Lens
	return lens
end

local function setMode(mode: Keys.Mode)
	hotbar.setMode(mode)
	ammo.setMode(mode)
	vitals.setMode(mode)
	corner.setMode(mode)
	wheel.setMode(mode)
	lens.setMode(mode)
end

local function openTab(tab: string)
	controllers.ScreenController.toggleSatchel(tab)
end

local function request(intent: string)
	controllers.ScreenController.request(intent)
end

-- The glass at the eye: only the vitals stay.
function Hud.setLens(share: number)
	lens.set(share)
	local up = lens.shown()
	rest.Visible = not up
	hotbar.group.Visible = not up
end

local function setPosse(data: any?)
	posse.set(data)
	local map = minimap
	if map then
		local mates: { Minimap.Mate } = {}
		for _, member in posse.members() do
			if member.userId then
				table.insert(mates, { userId = member.userId, down = member.down })
			end
		end
		map.setMates(mates)
	end
end

local function setObjective(data: any?)
	objective.set(data)
	corner.setQuestHidden(objective.active())
end

function Hud.init(registry)
	controllers = registry
	gui = HudLayout.screen("Hud", DISPLAY_ORDER)
	main = Core.frame(gui, "Main")
	main.Size = UDim2.fromScale(1, 1)

	rest = Core.frame(main, "Rest")
	rest.Size = UDim2.fromScale(1, 1)

	local actions = { openTab = openTab, request = request }
	pad = Pad.new(rest, layout)
	hotbar = Hotbar.new(gui, layout)
	vitals = Vitals.new(main, layout)
	ammo = Ammo.new(rest, layout, pad)
	compass = Compass.new(rest, layout, actions)
	corner = Corner.new(rest, layout, actions)
	objective = Objective.new(rest, layout)
	minimap = Minimap.new(rest, layout, actions)
	posse = Posse.new(rest, layout)
	townPad = TownPad.new(rest, layout, pad)
	wheel = ToolWheel.new(gui, layout, TOOL_INPUT)
	lens = Spyglass.new(gui, layout, request)

	local note = Core.text(gui, "SampleNote", {
		font = Core.F.body,
		size = NOTE_TEXT,
		colour = Core.C.text,
		shadow = 0.3,
		alignX = Enum.TextXAlignment.Right,
	})
	sampleNote = note.label
	sampleNote.AnchorPoint = Vector2.new(1, 1)
	sampleNote.Position = UDim2.new(1, -NOTE_MARGIN.X, 1, -NOTE_MARGIN.Y)
	sampleNote.AutomaticSize = Enum.AutomaticSize.X
	sampleNote.Size = UDim2.fromOffset(0, NOTE_TEXT)
	sampleNote.Visible = false

	-- Phones: a pad button (the Dodge input); PC: the slot right of the Brand.
	dodge = Dodge.of(localPlayer)
	dodgeSlot = Hud.slot("Dodge", {
		name = dodge,
		icon = string.lower(dodge),
		order = DODGE_ORDER,
		side = "moves",
		action = "Dodge",
		renames = true,
	})
	localPlayer:GetAttributeChangedSignal(Dodge.ATTRIBUTE):Connect(function()
		dodge = Dodge.of(localPlayer)
		dodgeSlot.setName(dodge)
		dodgeSlot.setIcon(string.lower(dodge))
	end)
	Keys.onMode(setMode)
end

local function noteSamples()
	local names = {}
	for id in onSamples do
		table.insert(names, NAMES[id] or id)
	end
	table.sort(names)
	sampleNote.Visible = #names > 0
	sampleNote.Text = `Sample data, no backend yet: {table.concat(names, ", ")}`
end

-- A hud bit the server fills (Shared/Screens/Hud) drawn by one of the parts.
local function claim(id: string, paint: (any) -> ())
	controllers.ScreenController.claimHud(id, function(data: any, isSample: boolean)
		onSamples[id] = if isSample and data ~= nil then true else nil
		paint(data)
		noteSamples()
	end)
end

local function update()
	local character = localPlayer.Character
	local clock = os.clock()
	local now = time() -- the simulation's clock (Movement's timers)
	vitals.update(character, clock)
	compass.update(character)
	corner.setDistance(compass.distanceText())
	ammo.update(character, now)
	objective.update(clock)
	posse.update(character, clock)
	wheel.update()
	if minimap then
		minimap.update(character)
	end
	if townPad then
		townPad.update(clock)
	end
	if character then
		local move = if dodge == "Roll" then Movement.Roll else Movement.Dash
		local started = move.startedAt(character)
		local total = move.cooldown(character)
		local left = if started then math.max(0, started + total - now) else 0
		dodgeSlot.setCooldown(left, total)
		dodgeSlot.setLit(move.isActive(character, now))
	end
end

function Hud.start()
	local screens = controllers.ScreenController
	claim("Level", vitals.setLevel)
	claim("Working", vitals.setTrade)
	claim("StatusEffects", vitals.setEffects)
	claim("Boosts", vitals.setBoosts)
	claim("Money", corner.setMoney)
	claim("Compass", compass.setObjective)
	claim("ZoneStatus", compass.setZone)
	claim("EventBanner", compass.setEvent)
	claim("TrackedQuest", corner.setQuest)
	claim("Objective", setObjective)
	claim("PosseBar", setPosse)
	claim("Spyglass", lens.setReading)
	local map, town = minimap, townPad
	claim("Minimap", if map then map.setMarks else function() end)
	claim("TownPad", if town then town.set else function() end)
	-- Drawn from the client's own state, not server data; claiming them keeps the placeholder boxes away.
	screens.claimHud("Ammo", function() end)
	screens.claimHud("Clock", function() end)
	screens.claimHud("ToolWheel", function() end)
	corner.setKeys(screens.keysFor)
	screens.onMenu(function(open: boolean)
		main.Visible = not open
	end)
	main.Visible = not screens.isMenuOpen()

	for _, part in ROBLOX_PARTS_OFF do
		local ok, err = pcall(StarterGui.SetCoreGuiEnabled, StarterGui, part, false)
		if not ok then
			warn(`[Hud] couldn't turn off Roblox's {part.Name}: {err}`)
		end
	end
	gui.Parent = localPlayer:WaitForChild("PlayerGui")
	RunService.RenderStepped:Connect(update)
end

return Hud
