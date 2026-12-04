--!strict
--[[
	InventoryController (client)
	This player's inventory as the server last sent it, and the way to ask
	for changes. The server's Inventory service decides everything; this
	never changes the snapshot itself, it waits for the next one.

	  InventoryController.get()                  the latest snapshot or nil:
	      { items = { [serial] = { key, count } }, bag = { serial },
	        equipped = { [slot] = serial }, looks = { [slot] = serial },
	        capacity, overflow, stats = { maxHealth, armor } }
	  InventoryController.onChanged(fn(snapshot))
	  InventoryController.request(op, args, done?(ok, error))
	      ops: equip { id }, unequip { slot, look? }, move { id, index },
	      sort {}, discard { id, count? }, devGrant { key, count } (Studio)
	      `done` gets (false, "timeout") if no answer comes in REQUEST_TIMEOUT.
	  InventoryController.describe(error)        the error code in plain words

	Snapshots carry a revision number; an older one arriving late is dropped.

	Roblox's own backpack is switched off: the game's items aren't Tools.
	The inventory screen is a plain working screen for now (Satchel.luau),
	shown as the Inventory tab of the Satchel hub; its look comes later.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")

local Net = require(ReplicatedStorage.Shared.Net)
local Satchel = require(script.Satchel)

local InventoryController = {}

local REQUEST_TIMEOUT = 10

local snapshot: any = nil
local rev = -1
local listeners: { (any) -> () } = {}
local waiting: { [number]: (boolean, string?) -> () } = {}
local nextRequest = 0

local WORDS = {
	["unknown item"] = "That item doesn't exist.",
	["bad count"] = "That amount doesn't work.",
	["not found"] = "That item isn't there any more.",
	["bag full"] = "Your bag is full.",
	["wrong slot"] = "That can't be worn there.",
	["level"] = "Your level is too low for that.",
	["not in bag"] = "Take it off first.",
	["not enough"] = "You don't have enough.",
	["already owned"] = "You already have that.",
	["not loaded"] = "Your save is still loading.",
	["bad request"] = "That didn't work.",
	["timeout"] = "No answer from the server. Try again.",
}

function InventoryController.describe(err: string?): string
	return if err then WORDS[err] or err else ""
end

function InventoryController.get(): any
	return snapshot
end

function InventoryController.onChanged(fn: (any) -> ())
	table.insert(listeners, fn)
	if snapshot then
		task.spawn(fn, snapshot)
	end
end

function InventoryController.request(op: string, args: { [string]: any }?, done: ((boolean, string?) -> ())?)
	nextRequest += 1
	local id = nextRequest
	if done then
		waiting[id] = done
		task.delay(REQUEST_TIMEOUT, function()
			local callback = waiting[id]
			if callback then
				waiting[id] = nil
				callback(false, "timeout")
			end
		end)
	end
	Net.send("InventoryRequests", id, op, args or {})
end

local function onMessage(kind: string, a: any, b: any, c: any)
	if kind == "snapshot" then
		if type(a) == "number" and a > rev then
			rev = a
			snapshot = b
			for _, fn in listeners do
				task.spawn(fn, snapshot)
			end
		end
	elseif kind == "result" then
		local callback = waiting[a]
		if callback then
			waiting[a] = nil
			callback(b == true, c)
		end
	end
end

function InventoryController.setSatchelOpen(on: boolean)
	Satchel.setOpen(on)
end

function InventoryController.isSatchelOpen(): boolean
	return Satchel.isOpen()
end

function InventoryController.onSatchelClosed(fn: () -> ())
	Satchel.onClosed(fn)
end

function InventoryController.init(_registry) end

function InventoryController.start()
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
	end)
	Net.listen("Inventory", onMessage)
	Satchel.start(InventoryController)
end

return InventoryController
