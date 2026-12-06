--!strict
--[[
	NpcOwnership: the server takes an NPC's physics so it can move it
	(server only).

	Under workspace.AuthorityMode = Server the server already simulates
	every part, and the network ownership API throws ("Can not call Network
	Ownership API when workspace.AuthorityMode = Server"). Every monster
	used to call it inside a pcall, which still stopped each playtest while
	Studio breaks on all exceptions (user, 2026-12-04: "canine:709: can not
	call network ownership API ..."). So it is only called when clients can
	own parts.

	  NpcOwnership.claim(part)  the server owns `part`'s assembly from now on
]]

local Workspace = game:GetService("Workspace")

local NpcOwnership = {}

function NpcOwnership.claim(part: BasePart)
	if Workspace.AuthorityMode == Enum.AuthorityMode.Server then
		return -- the server owns it already
	end
	part:SetNetworkOwner(nil)
end

return NpcOwnership
