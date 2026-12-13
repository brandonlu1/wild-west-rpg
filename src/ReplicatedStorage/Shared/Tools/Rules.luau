--!strict
--[[
	Tools.Rules: the rules of tools in the hands, as plain functions shared by
	Services/World/Tools (which decides) and ToolController (which asks and
	draws). Data in Tables.Tools; clip lengths and prop timelines in
	Tables.TestKit.

	State on the character, written only by the server:
	  Tool    item key of the tool in the hands (nil: none)
	  ToolAt  Workspace:GetServerTimeNow() when it came out or its use began

	The hands hold one thing: a tool only comes out while neither gun is out
	(Armed, LongOut from Shared.Movement), and drawing a gun puts it away.
]]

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

export type Press = "hold" | "stow" | "use"
export type Placement = { prop: string, where: string }

-- Shared, never changed by a caller: read every frame for every hand that holds something.
local NONE: { Placement } = {}
local holds: { [string]: { Placement } } = {}

function Rules.def(key: string?): ToolTable.Tool?
	return if key then ToolTable[key] else nil
end

-- Used straight from the hotbar slot (the tonic), never held.
function Rules.usedFromSlot(key: string?): boolean
	local def = Rules.def(key)
	return def ~= nil and def.use == "drink"
end

-- Can be taken out and held.
function Rules.holdable(key: string?): boolean
	local def = Rules.def(key)
	return def ~= nil and def.hands ~= false and def.use ~= "drink" and def.prop ~= nil
end

function Rules.handsFree(character: Instance): boolean
	return character:GetAttribute("Armed") ~= true and character:GetAttribute("LongOut") ~= true
end

-- Seconds a use keeps the hands busy: its clip's length.
function Rules.useSeconds(key: string?): number
	local def = Rules.def(key)
	local clip = def and def.useClip and CLIPS[def.useClip]
	return if clip then clip.length else 0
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

-- Where each of the tool's props sits `t` seconds after ToolAt: a use plays
-- its clip's prop timeline (then nothing once it ends); a held tool keeps
-- its prop at `hold`.
function Rules.props(key: string?, t: number): { Placement }
	local def = Rules.def(key)
	if def == nil then
		return NONE
	end
	local clip = def.useClip and CLIPS[def.useClip]
	if clip then
		if t < 0 or t >= clip.length then
			return NONE
		end
		local out = {}
		for _, entry in clip.props do
			table.insert(out, { prop = entry[1], where = PropSpot.whereAt(entry[2], t) })
		end
		return out
	end
	if def.prop and def.hold and key then
		local held = holds[key]
		if held == nil then
			held = { { prop = def.prop, where = def.hold } }
			holds[key] = held
		end
		return held
	end
	return NONE
end

return Rules
