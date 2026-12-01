--!strict
--[[
	Inventory (shared): the rules of a player's items and gear, used by the
	server's Inventory service (which owns the real data) and by the client
	(which only reads the snapshots it is sent).

	  Slots   where things are worn or carried, in screen order
	  Model   the data and every change to it, as plain functions
]]

return {
	Slots = require(script.Slots),
	Model = require(script.Model),
}
