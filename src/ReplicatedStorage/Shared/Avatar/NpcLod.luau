--!strict
--[[
	NpcLod: when a device shows a townsperson's 3D pieces (hats, hair, gear:
	TownNpc.isPiece) and when it keeps only the cheap drawn body. A town full
	of townsfolk stays smooth on phones; up close the pieces are back.

	  shown within NpcLod.far() studs of the camera (FAR by this device's
	  quality tier, Shared.Util.Quality); once hidden, back within
	  far - BAND (so one standing on the edge doesn't flicker)

	Client TownsfolkLod applies it every TICK seconds, never per frame.
]]

local Quality = require(script.Parent.Parent.Util.Quality)

local NpcLod = {}

-- Studs: about where a hat shrinks to a few pixels on a phone; nearer on a low-end one.
NpcLod.FAR = { high = 100, medium = 100, low = 60 }
NpcLod.BAND = 10 -- studs of give before hidden pieces come back
NpcLod.TICK = 0.5 -- seconds between checks

function NpcLod.far(): number
	return Quality.at(NpcLod.FAR)
end

function NpcLod.showPieces(wasShown: boolean, distance: number): boolean
	local far = NpcLod.far()
	return distance <= (if wasShown then far else far - NpcLod.BAND)
end

return NpcLod
