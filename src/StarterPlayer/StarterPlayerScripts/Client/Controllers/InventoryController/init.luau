--!strict
--[[
	InventoryController (client)
	This player's inventory as the server last sent it, and the way to ask
	for changes. The server's Inventory service decides everything; this
	never changes the snapshot itself, it waits for the next one.

	  InventoryController.get()                  the latest snapshot or nil:
	      { items = { [serial] = { key, count } }, bag = { serial },
	        equipped = { [slot] = serial }, looks = { [slot] = serial },
	        vault = { serial }, locked = { [serial] = true },
	        capacity, overflow, stats = { maxHealth, armor },
	        vaultCapacity, vaultUnlocked, vaultMaxed }
	  InventoryController.onChanged(fn(snapshot))
	  InventoryController.request(op, args, done?(ok, error))
	      ops: equip { id }, unequip { slot, look? }, move { id, index },
	      sort {}, discard { id, count? }, lock { id, locked },
	      toVault { id }, fromVault { id }, devGrant { key, count },
	      devVault { unlocked?, expand? } (both Studio only)
	      `done` gets (false, "timeout") if no answer comes in REQUEST_TIMEOUT.
	  InventoryController.describe(error)        the error code in plain words

	The server sends one whole snapshot, then only patches of what changed
	(Shared.Inventory.Snapshot), each with the next revision number. A patch
	that doesn't follow the last revision asks for a whole snapshot again.

	Roblox's own backpack is switched off: the game's items aren't Tools.
	The inventory screen is a plain working screen for now (Satchel.luau),
	shown as the Inventory tab of the Satchel hub; its look comes later.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")

local Net = require(ReplicatedStorage.Shared.Net)
local Snapshot = require(ReplicatedStorage.Shared.Inventory.Snapshot)
local Satchel = require(script.Satchel)

local InventoryController = {}

local REQUEST_TIMEOUT = 10

local snapshot: any = nil
local rev = -1
local listeners: { (any) -> () } = {}
local waiting: { [number]: (boolean, string?) -> () } = {}
local nextRequest = 0
local resyncing = false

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
	["overflow full"] = "Too much is waiting for room. Make space first.",
	["locked"] = "It's locked. Unlock it first.",
	["vault locked"] = "The Vault needs the Vault Unlock pass.",
	["vault full"] = "Your Vault is full.",
	["not in vault"] = "That isn't in your Vault.",
	["maxed"] = "Your Vault is as big as it gets.",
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

local function publish(revision: number, next: any)
	rev = revision
	snapshot = next
	for _, fn in listeners do
		task.spawn(fn, snapshot)
	end
end

local function onMessage(kind: string, a: any, b: any, c: any)
	if kind == "snapshot" then
		if type(a) == "number" and a > rev then
			resyncing = false
			publish(a, b)
		end
	elseif kind == "patch" then
		if type(a) ~= "number" or a <= rev then
			return -- already have it
		end
		if snapshot ~= nil and a == rev + 1 and type(b) == "table" then
			publish(a, Snapshot.apply(snapshot, b))
		elseif not resyncing then
			resyncing = true -- a gap: one whole snapshot puts it right
			InventoryController.request("resync", nil, function(ok)
				if not ok then
					resyncing = false -- ask again at the next patch
				end
			end)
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
