--!strict
--[[
	TownNpc: what marks a town NPC model and the 3D pieces it wears, shared by
	the server that builds them (NpcBody, Townsfolk) and the devices that
	draw them (TownsfolkLod). Kept apart from NpcBody so devices don't load
	the builder and its generated look tables just for these names.
]]

local TownNpc = {}

TownNpc.TAG = "Townsfolk" -- CollectionService tag on every town NPC model
TownNpc.VENDOR = "Vendor" -- attribute: the Tables.Vendors counter this townsperson keeps
TownNpc.TICKETS = "Tickets" -- attribute: the Tables.Railway station whose tickets this townsperson sells
TownNpc.PIECE = "NpcPiece" -- attribute on each worn 3D piece (hats, hair, gear)

function TownNpc.isPiece(instance: Instance): boolean
	return instance:IsA("BasePart") and instance:GetAttribute(TownNpc.PIECE) == true
end

return TownNpc
