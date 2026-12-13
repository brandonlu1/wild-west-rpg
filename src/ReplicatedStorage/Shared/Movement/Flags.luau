--!strict
--[[
	Flags: on/off state on a character is true or nil, never false, so a flag
	that is off doesn't hold one of the 64 attributes Roblox syncs
	(Util/AttributeBudget). Read one with `== true`.
]]

local Flags = {}

-- Turns `name` on or off, writing only when it changes.
function Flags.set(character: Model, name: string, on: boolean)
	if (character:GetAttribute(name) == true) ~= on then
		character:SetAttribute(name, if on then true else nil)
	end
end

return Flags
