--!strict
--[[
	PropSpot: where a box prop (Tables.TestKit.props, built by Util.BoxProp)
	sits on a character, in the review reel's spelling:
	  "R", "L"              a hand's grip attachment (-Z out of the fist)
	  "R@x,y,z,rx,ry,rz"    an offset from it (studs, then degrees)
	  "stow"                the prop's own stow spot on the body
	  "hide"                not shown
	  "ground:..."          a spot on the ground, which only the review reel
	                        places (TestKitController)

	  PropSpot.whereAt(timeline, t)           the spot `t` seconds into a clip's
	                                          prop timeline ({ time, where } keys)
	  PropSpot.numbers(text)                  "1,2,3" -> { 1, 2, 3 }
	  PropSpot.gripFrame(character, side)     "Right" or "Left" hand's grip
	  PropSpot.onBody(character, name, where) the prop's frame at a hand or stow
	                                          spot; nil for "hide", a ground spot
	                                          or a missing body part
]]

local BoxProp = require(script.Parent.BoxProp)
local TestKit = require(script.Parent.Parent.Tables.TestKit)

local PropSpot = {}

local PROPS: { [string]: any } = (TestKit :: any).props

function PropSpot.whereAt(timeline: { any }, t: number): string
	local where = "hide"
	for _, key in timeline do
		if t + 1e-6 >= key[1] then
			where = key[2]
		end
	end
	return where
end

function PropSpot.numbers(text: string): { number }
	local out = {}
	for _, piece in string.split(text, ",") do
		table.insert(out, tonumber(piece) or 0)
	end
	return out
end

-- A hand's grip attachment (Roblox's RightGripAttachment, -Z out of the fist).
function PropSpot.gripFrame(character: Model, side: string): CFrame?
	local hand = character:FindFirstChild(side .. "Hand")
	if hand == nil or not hand:IsA("BasePart") then
		return nil
	end
	local attachment = hand:FindFirstChild(side .. "GripAttachment")
	if attachment and attachment:IsA("Attachment") then
		return attachment.WorldCFrame
	end
	return hand.CFrame * CFrame.new(0, -0.1578, 0) * CFrame.Angles(math.rad(-90), 0, 0)
end

function PropSpot.onBody(character: Model, name: string, where: string): CFrame?
	if where == "R" or where == "L" then
		return PropSpot.gripFrame(character, if where == "R" then "Right" else "Left")
	end
	local head = string.sub(where, 1, 2)
	if head == "R@" or head == "L@" then
		local grip = PropSpot.gripFrame(character, if head == "R@" then "Right" else "Left")
		local v = PropSpot.numbers(string.sub(where, 3))
		return if grip then grip * CFrame.new(v[1], v[2], v[3]) * BoxProp.angles({ v[4], v[5], v[6] }) else nil
	end
	if where == "stow" then
		local stow = PROPS[name] and PROPS[name].stow
		local part = stow and character:FindFirstChild(stow[1])
		if part and part:IsA("BasePart") then
			local p, r = stow[2], stow[3]
			return part.CFrame * CFrame.new(p[1], p[2], p[3]) * BoxProp.angles(r)
		end
	end
	return nil
end

return PropSpot
