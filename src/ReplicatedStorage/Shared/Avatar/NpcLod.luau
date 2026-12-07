--!strict
--[[
	NpcLod: when a device shows a townsperson's 3D pieces (hats, hair, gear:
	TownNpc.isPiece) and when it keeps only the cheap drawn body. A town full
	of townsfolk stays smooth on phones; up close the pieces are back.

	  shown within FAR studs of the camera; once hidden, back within
	  FAR - BAND (so one standing on the edge doesn't flicker)

	Client TownsfolkLod applies it every TICK seconds, never per frame.
]]

local NpcLod = {}

NpcLod.FAR = 100 -- studs: about where a hat shrinks to a few pixels on a phone
NpcLod.BAND = 10 -- studs of give before hidden pieces come back
NpcLod.TICK = 0.5 -- seconds between checks

-- The band: hidden pieces wait until FAR - BAND, so one on the edge doesn't flicker.
function NpcLod.showPieces(wasShown: boolean, distance: number): boolean
	return distance <= (if wasShown then NpcLod.FAR else NpcLod.FAR - NpcLod.BAND)
end

return NpcLod
