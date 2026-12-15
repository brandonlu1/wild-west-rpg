--!strict
--[[
	Screens: every UI surface in the design document, in one list, so the
	backends can be built before the real UI is drawn (user, 2026-12-03:
	"build a temporary style'd UI for all of the surfaces we mention in the
	docs ... dont try to make it look good ... add them so i can build the
	backends").

	Each surface is a Spec: what it shows (blocks, filled from its data) and
	what its buttons ask for (actions, each an intent such as "Gunsmith.Buy"
	with typed arguments). `sample` is the data it shows until a backend sends
	real data, and doubles as the shape the backend must send.

	The parts:
	  Hud       always-on bits around the edges (money, XP, compass, quest
	            tracker...); hidden until a backend sends data for them
	  Satchel   the hub's tabs (Tab): Character, Skills, Quests, Map, Posse,
	            Store, Settings (Inventory is the working InventoryController)
	  Town      screens opened from the world: counters, boards, NPC talk
	  Popups    small windows over a screen: confirm, rewards, invites
	  Moments   title cards (LEVEL UP, BOUNTY CLAIMED)
	  World     labels over heads and objects (CollectionService tag)

	How a backend uses it (server, Services/Core/UiBridge):
	  UiBridge.on("Gunsmith.Buy", function(player, payload) ... return true end)
	  UiBridge.open(player, "Gunsmith", data)   UiBridge.set(player, "Money", data)
	  UiBridge.toast(player, "Bounty paid", "good")   UiBridge.moment(player, Words.levelUp(13, reward))
	A button whose intent has no handler answers "no backend yet".

	API:
	  Screens.list            { Spec } in display order
	  Screens.get(id)         Spec?
	  Screens.intent(name)    { surface, args, clientOnly }? for an intent name
	  Screens.clean(name, payload)  -> cleaned payload?, error?   only the declared
	                          args, each of its declared type (strings valid UTF-8,
	                          cut to 200 characters; numbers finite); the server
	                          runs it on every intent
	  Screens.check()         { string } problems (empty = fine); the unit test runs it
]]

export type Arg = "string" | "number" | "boolean"

-- A button. On a list row its args are filled from that row's fields; on the
-- footer or a block, from the screen's inputs and data with the same names.
export type Action = {
	intent: string,
	label: string,
	args: { [string]: Arg }?,
	confirm: string?, -- ask "Are you sure?" with this text first
	clientOnly: boolean?, -- handled on this device (ScreenController.handle), never sent
}

-- One piece of a screen, drawn top to bottom:
--   text    a paragraph: data[key]
--   stat    "label: value" from data[key]
--   bar     a filled bar: data[key] out of data[max]
--   list    rows from data[key] (an array of tables), showing the fields in
--           `show`, each row with `actions`
--   input   a text box; its text goes into actions' args under `key`
--   toggle  an on/off switch for data[key]; flipping it sends `intent` {key, value}
--   note    fixed text (a rule from the design document, a hint)
export type Block = {
	kind: "text" | "stat" | "bar" | "list" | "input" | "toggle" | "note",
	key: string?,
	label: string?,
	max: string?,
	show: { string }?,
	actions: { Action }?,
	intent: string?,
	text: string?,
}

export type Group = "hud" | "satchel" | "screen" | "popup" | "moment" | "world"

export type Spec = {
	id: string,
	group: Group,
	title: string,
	opens: string, -- how the player gets here (for whoever builds the backend)
	doc: string?, -- where the design document asks for it
	place: ("top" | "topLeft" | "topRight" | "left" | "right" | "bottomLeft" | "bottom" | "bottomRight")?, -- hud only
	blocks: { Block },
	actions: { Action }?,
	inMenu: boolean?, -- false keeps a Satchel tab's spec and intents without giving it a tab
	openIntent: string?, -- sent when the player opens it here (a Satchel tab); the backend answers with UiBridge.set
	closeIntent: string?, -- sent when the player closes it (e.g. cancel a trade)
	closeArgs: { [string]: Arg }?, -- what closing sends with it, filled from the data (a popup's token)
	size: Vector2?, -- screen and popup size before phone scaling (default by group)
	sample: { [string]: any },
}

export type IntentInfo = { surface: string, args: { [string]: Arg }, clientOnly: boolean }

local PARTS = { "Hud", "Satchel", "Town", "Popups", "Moments", "World" }

local Screens = {}

Screens.list = {} :: { Spec }

local byId: { [string]: Spec } = {}
local intents: { [string]: IntentInfo } = {}

local function addIntent(surface: string, name: string?, args: { [string]: Arg }?, clientOnly: boolean?)
	if name == nil then
		return
	end
	if intents[name] == nil then
		intents[name] = { surface = surface, args = args or {}, clientOnly = clientOnly == true }
	end
end

for _, part in PARTS do
	local specs = require(script:FindFirstChild(part) :: ModuleScript) :: { Spec }
	for _, spec in specs do
		table.insert(Screens.list, spec)
		byId[spec.id] = byId[spec.id] or spec
		for _, block in spec.blocks do
			for _, action in block.actions or {} do
				addIntent(spec.id, action.intent, action.args, action.clientOnly)
			end
			if block.kind == "toggle" then
				addIntent(spec.id, block.intent, { key = "string", value = "boolean" }, false)
			end
		end
		for _, action in spec.actions or {} do
			addIntent(spec.id, action.intent, action.args, action.clientOnly)
		end
		addIntent(spec.id, spec.openIntent, {}, false)
		addIntent(spec.id, spec.closeIntent, spec.closeArgs, false)
	end
end

function Screens.get(id: string): Spec?
	return byId[id]
end

function Screens.intent(name: string): IntentInfo?
	return intents[name]
end

local MAX_TEXT = 200

function Screens.clean(name: any, payload: any): ({ [string]: any }?, string?)
	if type(name) ~= "string" then
		return nil, "bad request"
	end
	local info = intents[name]
	if info == nil then
		return nil, "unknown intent"
	end
	if info.clientOnly then
		return nil, "bad request"
	end
	if payload ~= nil and type(payload) ~= "table" then
		return nil, "bad request"
	end
	local cleaned = {}
	for arg, kind in info.args do
		local value = payload and payload[arg]
		if type(value) ~= kind then
			return nil, "bad request"
		end
		if kind == "number" and (value ~= value or value == math.huge or value == -math.huge) then
			return nil, "bad request"
		end
		if kind == "string" then
			if utf8.len(value) == nil then
				return nil, "bad request" -- not valid UTF-8 (a DataStore would refuse it)
			end
			local cut = utf8.offset(value, MAX_TEXT + 1)
			if cut then
				value = string.sub(value, 1, cut - 1)
			end
		end
		cleaned[arg] = value
	end
	return cleaned, nil
end

local ARG_TYPES = { string = true, number = true, boolean = true }
local KINDS = { text = true, stat = true, bar = true, list = true, input = true, toggle = true, note = true }
local GROUPS = { hud = true, satchel = true, screen = true, popup = true, moment = true, world = true }
local PLACES = {
	top = true,
	topLeft = true,
	topRight = true,
	left = true,
	right = true,
	bottomLeft = true,
	bottom = true,
	bottomRight = true,
}

function Screens.check(): { string }
	local problems = {}
	local function bad(text: string)
		table.insert(problems, text)
	end
	local seen: { [string]: boolean } = {}
	local argsOf: { [string]: { [string]: Arg } } = {}
	local function checkAction(spec: Spec, action: Action, inputs: { [string]: boolean }, row: { [string]: any }?)
		if type(action.intent) ~= "string" or not string.find(action.intent, "^%u%w*%.%u%w*$") then
			bad(`{spec.id}: intent '{tostring(action.intent)}' should look like 'Surface.Verb'`)
			return
		end
		local before = argsOf[action.intent]
		for name, kind in action.args or {} do
			if not ARG_TYPES[kind] then
				bad(`{spec.id}: {action.intent} arg {name} has type '{kind}'`)
			end
			if before and before[name] ~= kind then
				bad(`{spec.id}: {action.intent} is declared twice with different args`)
			end
			-- the sample must be able to fill it: from the row, an input or the data
			local from = (row and row[name] ~= nil) or inputs[name] or spec.sample[name] ~= nil
			if not from then
				bad(`{spec.id}: {action.intent} arg '{name}' has no row field, input or data to fill it`)
			end
		end
		argsOf[action.intent] = action.args or {}
	end
	for _, spec in Screens.list do
		if seen[spec.id] then
			bad(`{spec.id}: id used twice`)
		end
		seen[spec.id] = true
		if not GROUPS[spec.group] then
			bad(`{spec.id}: unknown group '{tostring(spec.group)}'`)
		end
		if spec.group == "hud" and spec.place == nil then
			bad(`{spec.id}: a hud surface needs a place`)
		end
		if type(spec.title) ~= "string" or type(spec.opens) ~= "string" or type(spec.sample) ~= "table" then
			bad(`{spec.id}: needs title, opens and sample`)
		end
		local inputs: { [string]: boolean } = {}
		for _, block in spec.blocks do
			if block.kind == "input" and block.key then
				inputs[block.key] = true
			end
		end
		for i, block in spec.blocks do
			if not KINDS[block.kind] then
				bad(`{spec.id}: block {i} has unknown kind '{tostring(block.kind)}'`)
				continue
			end
			if block.kind ~= "note" and block.kind ~= "input" and block.key == nil then
				bad(`{spec.id}: block {i} ({block.kind}) needs a key`)
			end
			if block.kind == "note" and type(block.text) ~= "string" then
				bad(`{spec.id}: note block {i} needs text`)
			end
			if block.key and block.kind ~= "input" and spec.sample[block.key] == nil then
				bad(`{spec.id}: sample has no '{block.key}'`)
			end
			if block.kind == "bar" and (block.max == nil or spec.sample[block.max] == nil) then
				bad(`{spec.id}: bar '{tostring(block.key)}' needs a max that the sample has`)
			end
			if block.kind == "toggle" and block.intent == nil then
				bad(`{spec.id}: toggle '{tostring(block.key)}' needs an intent`)
			end
			if spec.group == "world" and (block.kind == "list" or block.kind == "input" or block.kind == "toggle") then
				bad(`{spec.id}: world labels show stats, text and bars only`)
			end
			if block.kind == "list" then
				local rows = block.key and spec.sample[block.key]
				local first = type(rows) == "table" and rows[1] or nil
				if type(first) ~= "table" then
					bad(`{spec.id}: list '{tostring(block.key)}' sample needs at least one row`)
				else
					for _, field in block.show or {} do
						if first[field] == nil then
							bad(`{spec.id}: list '{tostring(block.key)}' rows have no '{field}'`)
						end
					end
				end
				for _, action in block.actions or {} do
					checkAction(spec, action, inputs, first)
				end
			end
		end
		for _, action in spec.actions or {} do
			checkAction(spec, action, inputs, nil)
		end
		for _, name in { spec.openIntent or "Open.Ok", spec.closeIntent or "Close.Ok" } do
			if not string.find(name, "^%u%w*%.%u%w*$") then
				bad(`{spec.id}: intent '{name}' should look like 'Surface.Verb'`)
			end
		end
		if spec.openIntent and spec.group ~= "satchel" then
			bad(`{spec.id}: only Satchel tabs are opened by the player (openIntent)`)
		end
		if spec.closeIntent then
			local info = intents[spec.closeIntent]
			for name, kind in spec.closeArgs or {} do
				if info and info.args[name] ~= kind then
					bad(`{spec.id}: {spec.closeIntent} is declared twice with different args`)
				end
			end
			for name in (info and info.args) or {} do
				if spec.sample[name] == nil then
					bad(`{spec.id}: closing sends {spec.closeIntent}, whose arg '{name}' isn't in the data`)
				end
			end
		end
		if spec.group == "hud" and spec.place and not PLACES[spec.place] then
			bad(`{spec.id}: unknown place '{spec.place}'`)
		end
		if spec.group == "world" then
			-- drawn from the instance's attributes: plain values, nothing to press
			if spec.actions and #spec.actions > 0 then
				bad(`{spec.id}: world labels have no buttons`)
			end
			for key, value in spec.sample do
				local kind = type(value)
				if kind ~= "string" and kind ~= "number" and kind ~= "boolean" then
					bad(`{spec.id}: world field '{key}' must be a plain value (it is an attribute)`)
				end
			end
		end
		if spec.group == "moment" and type(spec.sample.title) ~= "string" then
			bad(`{spec.id}: a moment needs sample.title`)
		end
	end
	return problems
end

return Screens
