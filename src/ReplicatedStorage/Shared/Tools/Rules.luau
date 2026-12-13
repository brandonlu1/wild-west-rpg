--!strict
--[[
	Tools.Rules: the rules of tools in the hands, as plain functions shared by
	Services/World/Tools (which decides) and ToolController (which asks and
	draws). Data in Tables.Tools; clip lengths and prop timelines in
	Tables.TestKit. The character attributes Tool and ToolAt are written only
	by the server (docs/tools.md); read them with Rules.held.

	The hands hold one thing: a tool only comes out while neither gun is out
	(Movement.Equip, Movement.LongGun), and drawing a gun puts it away.
]]

local Equip = require(script.Parent.Parent.Movement.Equip)
local LongGun = require(script.Parent.Parent.Movement.LongGun)
local PropSpot = require(script.Parent.Parent.Util.PropSpot)
local TestKit = require(script.Parent.Parent.Tables.TestKit)
local ToolTable = require(script.Parent.Parent.Tables.Tools)

local Rules = {}

-- TestKit's clips by name (generated as a sealed table).
type Clip = { length: number, props: { { any } } }
local CLIPS: { [string]: Clip } = TestKit.clips :: any

Rules.TOOL = "Tool"
Rules.TOOL_AT = "ToolAt"
Rules.SLOT = "Tool" -- the Inventory slot the hotbar's tool key takes out
Rules.PICK = "Pick" -- the tool an ore vein takes out and a swing needs in the hands (Services/World/Mining)
Rules.GUN_ATTRIBUTES = { "Armed", "LongOut" } -- what Equip.isArmed and LongGun.isOut read: a change may take the hands
Rules.OWNED_PROMPT = "OwnedPrompt" -- tag of a prompt on something a player placed: only theirs shows
Rules.OWNER = "OwnerUserId" -- that prompt's attribute

export type Press = "hold" | "stow" | "use"
export type Spots = { [string]: string } -- prop name -> spot (Util.PropSpot)

type Moment = { at: number, spots: Spots }
type Use = { length: number, moments: { Moment } }

-- Built once and never changed by a caller: read every frame for every hand that holds something.
local NONE: Spots = {}
local holds: { [string]: Spots } = {}
local uses: { [string]: Use } = {} -- a use clip's spots from each moment a prop moves

local function momentsOf(clip: Clip): { Moment }
	local times = { 0 }
	for _, entry in clip.props do
		for _, key in entry[2] do
			if not table.find(times, key[1]) then
				table.insert(times, key[1])
			end
		end
	end
	table.sort(times)
	local moments = {}
	for _, at in times do
		local spots = {}
		for _, entry in clip.props do
			spots[entry[1]] = PropSpot.whereAt(entry[2], at)
		end
		table.insert(moments, { at = at, spots = spots })
	end
	return moments
end

for key, def in ToolTable do
	if def.prop and def.hold then
		holds[key] = { [def.prop] = def.hold }
	end
	local clip = def.useClip and CLIPS[def.useClip]
	if clip then
		uses[key] = { length = clip.length, moments = momentsOf(clip) }
	end
end

function Rules.def(key: string?): ToolTable.Tool?
	return if key then ToolTable[key] else nil
end

-- The tool in the character's hands, and when it came out or its use began (0 when unset).
function Rules.held(character: Instance): (string?, number)
	local key = character:GetAttribute(Rules.TOOL)
	local at = character:GetAttribute(Rules.TOOL_AT)
	return (if type(key) == "string" then key else nil), (if type(at) == "number" then at else 0)
end

-- Used straight from the hotbar slot (the tonic, camp kit and bear trap), never held.
function Rules.usedFromSlot(key: string?): boolean
	local def = Rules.def(key)
	return def ~= nil and (def.use == "drink" or def.use == "place")
end

-- Can be taken out and held: it has a hold spot.
function Rules.holdable(key: string?): boolean
	return key ~= nil and holds[key] ~= nil
end

function Rules.handsFree(character: Model): boolean
	return not Equip.isArmed(character) and not LongGun.isOut(character)
end

-- Seconds a use keeps the hands busy: its clip's length.
function Rules.useSeconds(key: string?): number
	local use = key and uses[key]
	return if use then use.length else 0
end

-- What the hotbar's tool key asks for: put away what is in the hands, use
-- the worn tool from the slot, or take it out. nil: nothing to do (no tool
-- worn, or a use still under way).
function Rules.press(worn: string?, inHand: string?): Press?
	if inHand ~= nil then
		return if Rules.usedFromSlot(inHand) then nil else "stow"
	end
	if Rules.usedFromSlot(worn) then
		return "use"
	end
	return if Rules.holdable(worn) then "hold" else nil
end

-- Health a drink gives back in all (tonicHealing: the Potent skill's bonus).
function Rules.healing(key: string?, tonicHealing: number): number
	local def = Rules.def(key)
	return if def and def.heal then def.heal * (1 + math.max(0, tonicHealing)) else 0
end

-- Where the props of `key` sit `t` seconds after ToolAt: a use's along its
-- clip (none once it ends), else the held tool at its hold spot.
function Rules.props(key: string?, t: number): Spots
	if key == nil then
		return NONE
	end
	local use = uses[key]
	if use == nil then
		return holds[key] or NONE
	end
	if t < 0 or t >= use.length then
		return NONE
	end
	local spots = NONE
	for _, moment in use.moments do
		if t + 1e-6 < moment.at then
			break
		end
		spots = moment.spots
	end
	return spots
end

return Rules
