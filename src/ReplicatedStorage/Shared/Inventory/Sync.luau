--!strict
--[[
	Inventory.Sync: keeps the device's copy of an inventory in step with the
	server's over the Inventory remote. Plain state, no network, so the
	server's Inventory service, the client's InventoryController and the
	tests all run the same code.

	Server, one Sender per player:
	  Sync.sender() -> Sender
	  Sync.nextMessage(sender, now) -> (kind, rev, body)?   what to send so the
	      client's copy becomes `now` (a Model.snapshot): "snapshot" (whole)
	      first and after a restart, else "patch" (Shared.Inventory.Snapshot);
	      nothing when nothing the client sees changed
	  Sync.restart(sender)          the next message is whole (the client missed one)
	  Sync.sendsWholeNext(sender)   whether it is

	Client, one Copy:
	  Sync.copy() -> Copy           copy.snapshot is nil until the first whole one
	  Sync.receive(copy, kind, rev, body) -> ("changed" | "gap" | nil), reason?
	      "changed": copy.snapshot is the new copy. "gap": a patch didn't
	      follow the last message or didn't fit the copy (the reason says
	      how), so ask the server for a whole snapshot (said once per gap).
	      nil: nothing to do
	  Sync.gapUnanswered(copy)      the whole snapshot asked for won't come:
	      say "gap" again at the next patch

	Every message is numbered (rev). Roblox delivers one remote's events in
	order, so a whole snapshot is the newest state when it arrives and is
	always taken, even with a lower number (a Sender made after a reload
	counts from 1 again). A patch is taken only right after the message it
	was made against and only if it fits; anything else means the copy
	can't be trusted.
]]

local Snapshot = require(script.Parent.Snapshot)

local Sync = {}

export type Kind = "snapshot" | "patch"
export type Sender = { rev: number, sent: { [string]: any }? }
export type Copy = { rev: number, snapshot: { [string]: any }?, askedForWhole: boolean }

function Sync.sender(): Sender
	return { rev = 0, sent = nil }
end

function Sync.nextMessage(sender: Sender, now: { [string]: any }): (Kind?, number?, { [string]: any }?)
	local kind: Kind, body: { [string]: any }? = "snapshot", now
	if sender.sent then
		kind, body = "patch", Snapshot.diff(sender.sent, now)
	end
	sender.sent = now
	if body == nil then
		return nil, nil, nil
	end
	sender.rev += 1
	return kind, sender.rev, body
end

function Sync.restart(sender: Sender)
	sender.sent = nil
end

function Sync.sendsWholeNext(sender: Sender): boolean
	return sender.sent == nil
end

function Sync.copy(): Copy
	return { rev = 0, snapshot = nil, askedForWhole = false }
end

function Sync.receive(copy: Copy, kind: any, rev: any, body: any): (("changed" | "gap")?, string?)
	if type(rev) ~= "number" or type(body) ~= "table" then
		return nil, nil
	end
	if kind == "snapshot" then
		copy.rev, copy.snapshot, copy.askedForWhole = rev, body, false
		return "changed", nil
	elseif kind ~= "patch" then
		return nil, nil
	end
	local base = copy.snapshot
	local reason: string?
	if base ~= nil and rev == copy.rev + 1 then
		local applied, misfit = Snapshot.apply(base, body)
		if applied then
			copy.rev, copy.snapshot = rev, applied
			return "changed", nil
		end
		reason = misfit
	end
	if copy.askedForWhole then
		return nil, nil -- the whole snapshot asked for is on its way
	end
	copy.askedForWhole = true
	return "gap", reason
end

function Sync.gapUnanswered(copy: Copy)
	copy.askedForWhole = false
end

return Sync
