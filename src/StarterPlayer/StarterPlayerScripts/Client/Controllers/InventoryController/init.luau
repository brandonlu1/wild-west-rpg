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
	      devVault { unlocked } (both Studio only)
	      `done` gets (false, "timeout") if no answer comes in REQUEST_TIMEOUT.
	  InventoryController.describe(error)        the error code in plain words

	The server sends one whole snapshot, then only patches of what changed,
	each numbered (Shared.Inventory.Sync keeps the copy in step). A patch
	that doesn't follow the last message asks for a whole snapshot again.

	  InventoryController.mountSatchel(parent)   builds the inventory page
	      (the Satchel folder) into the menu shell; ScreenController calls it
	  InventoryController.setSatchelOpen(on), isSatchelOpen()

	Roblox's own backpack (its hotbar and its ` key) is switched off: the
	game's items aren't Tools, and the bag is this page (B, in ScreenController).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")

local Net = require(ReplicatedStorage.Shared.Net)
local Sync = require(ReplicatedStorage.Shared.Inventory.Sync)
local Satchel = require(script.Satchel)

local InventoryController = {}

local REQUEST_TIMEOUT = 10

local copy = Sync.copy()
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
	["overflow full"] = "Too much is waiting for room. Make space first.",
	["locked"] = "It's locked. Unlock it first.",
	["vault locked"] = "The Vault needs the Vault Unlock pass.",
	["vault full"] = "Your Vault is full.",
	["not in vault"] = "That isn't in your Vault.",
	["not loaded"] = "Your save is still loading.",
	["bad request"] = "That didn't work.",
	["timeout"] = "No answer from the server. Try again.",
}

function InventoryController.describe(err: string?): string
	return if err then WORDS[err] or err else ""
end

function InventoryController.get(): any
	return copy.snapshot
end

function InventoryController.onChanged(fn: (any) -> ())
	table.insert(listeners, fn)
	if copy.snapshot then
		task.spawn(fn, copy.snapshot)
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
	if kind == "result" then
		local callback = waiting[a]
		if callback then
			waiting[a] = nil
			callback(b == true, c)
		end
		return
	end
	local outcome, reason = Sync.receive(copy, kind, a, b)
	if outcome == "changed" then
		for _, fn in listeners do
			task.spawn(fn, copy.snapshot)
		end
	elseif outcome == "gap" then
		if reason then
			warn(`[Inventory] a patch didn't fit this device's copy ({reason}); asking for the whole bag`)
		end
		InventoryController.request("resync", nil, function(ok)
			if not ok then
				Sync.gapUnanswered(copy) -- ask again at the next patch
			end
		end)
	end
end

function InventoryController.mountSatchel(parent: Frame)
	Satchel.mount(parent)
end

function InventoryController.setSatchelOpen(on: boolean)
	Satchel.setOpen(on)
end

function InventoryController.isSatchelOpen(): boolean
	return Satchel.isOpen()
end

-- Wired in init so the menu shell can mount the page from its own start.
function InventoryController.init(_registry)
	Satchel.bind(InventoryController)
end

function InventoryController.start()
	local ok, err = pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.Backpack, false)
	if not ok then
		warn(`[Inventory] couldn't turn off Roblox's backpack: {err}`)
	end
	Net.listen("Inventory", onMessage)
end

return InventoryController
