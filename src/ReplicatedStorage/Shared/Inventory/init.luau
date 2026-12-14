--!strict
--[[
	Inventory (shared): the rules of a player's items and gear, used by the
	server's Inventory service (which owns the real data) and by the client
	(which only reads the snapshots it is sent).

	  Slots     where things are worn or carried, in screen order
	  Model     the data and every change to it, as plain functions
	  Snapshot  the client's copy sent as changes (diff on the server, apply on the client)
	  Sync      numbers those messages and keeps the client's copy in step
]]

return {
	Slots = require(script.Slots),
	Model = require(script.Model),
	Snapshot = require(script.Snapshot),
	Sync = require(script.Sync),
}
