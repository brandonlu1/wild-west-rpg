--!strict
--[[
	PropSpot: where a box prop (Tables.TestKit.props, built by Util.BoxProp)
	sits on a character, in the review reel's spelling:
	  "R", "L"              a hand's grip attachment (-Z out of the fist)
	  "R@x,y,z,rx,ry,rz"    an offset from it (studs, then degrees)
	  "stow"                the prop's own stow spot on the body
	  "hide"                not shown
	  "ground:x,y,z,yaw"    a spot on the ground: studs right, over the ground
	                        (-REEL_HIP is the ground itself) and behind (-Z
	                        ahead). The review reel draws it; in the game the
	                        server places what a use leaves there (Tools.Placement)

	  PropSpot.whereAt(timeline, t)           the spot `t` seconds into a clip's
	                                          prop timeline ({ time, where } keys)
	  PropSpot.numbers(text)                  "1,2,3" -> { 1, 2, 3 }
	  PropSpot.ground(where)                  x, lift over the ground, z, yaw of
	                                          a ground spot; nil for any other
	  PropSpot.onBody(character, name, where) the prop's frame at a hand or stow
	                                          spot; nil for "hide", a ground spot
	                                          or a missing body part
	  PropSpot.place(character, models, where, parent)
	                                          shows each prop at its spot in
	                                          `where` (name -> spot), building it
	                                          the first time; any other hidden
	  PropSpot.tipOf(model, name)             the prop's tip (its shape's `tip`:
	                                          a muzzle, a lantern's glass)
]]

local BoxProp = require(script.Parent.BoxProp)
local TestKit = require(script.Parent.Parent.Tables.TestKit)

local PropSpot = {}

local REEL_HIP = 3.1924 -- the reel's root height over the ground: "ground:" heights are measured from the root

local PROPS: { [string]: any } = (TestKit :: any).props
local HANDS = { R = "RightHand", L = "LeftHand" }
local AT, RIGHT, LEFT = string.byte("@"), string.byte("R"), string.byte("L")
local GRIPS = { R = "RightGripAttachment", L = "LeftGripAttachment" }

local offsets: { [string]: CFrame } = {} -- "R@..." spots parsed once (the tables' strings: bounded)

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

function PropSpot.ground(where: string): (number?, number?, number?, number?)
	if string.sub(where, 1, 7) ~= "ground:" then
		return nil, nil, nil, nil
	end
	local v = PropSpot.numbers(string.sub(where, 8))
	return v[1], v[2] + REEL_HIP, v[3], v[4] or 0
end

-- A hand's grip attachment (Roblox's RightGripAttachment, -Z out of the fist); side "R" or "L".
local function gripFrame(character: Model, side: string): CFrame?
	local hand = character:FindFirstChild(HANDS[side])
	if hand == nil or not hand:IsA("BasePart") then
		return nil
	end
	local attachment = hand:FindFirstChild(GRIPS[side])
	if attachment and attachment:IsA("Attachment") then
		return attachment.WorldCFrame
	end
	return hand.CFrame * CFrame.new(0, -0.1578, 0) * CFrame.Angles(math.rad(-90), 0, 0)
end

local function offsetOf(where: string): CFrame
	local offset = offsets[where]
	if offset == nil then
		local v = PropSpot.numbers(string.sub(where, 3))
		offset = CFrame.new(v[1], v[2], v[3]) * BoxProp.angles({ v[4], v[5], v[6] })
		offsets[where] = offset
	end
	return offset :: CFrame
end

function PropSpot.onBody(character: Model, name: string, where: string): CFrame?
	if where == "R" or where == "L" then
		return gripFrame(character, where)
	end
	if string.byte(where, 2) == AT and (string.byte(where, 1) == RIGHT or string.byte(where, 1) == LEFT) then
		local grip = gripFrame(character, string.sub(where, 1, 1))
		return if grip then grip * offsetOf(where) else nil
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

function PropSpot.place(character: Model, models: { [string]: Model }, where: { [string]: string }, parent: Instance)
	for name, spot in where do
		local model = models[name]
		if model == nil and spot ~= "hide" and PROPS[name] then
			model = BoxProp.build(name, PROPS[name])
			models[name] = model
		end
		if model then
			local frame = PropSpot.onBody(character, name, spot)
			if frame then
				model:PivotTo(frame)
				if model.Parent ~= parent then
					model.Parent = parent
				end
			elseif model.Parent ~= nil then
				model.Parent = nil
			end
		end
	end
	for name, model in models do
		if where[name] == nil and model.Parent ~= nil then
			model.Parent = nil
		end
	end
end

function PropSpot.tipOf(model: Model, name: string): CFrame
	local tip = PROPS[name].tip
	return model:GetPivot() * CFrame.new(tip[1], tip[2], tip[3])
end

-- A light at the prop's tip (a lantern's glass, a fire's flame), casting no shadows.
function PropSpot.lamp(model: Model, name: string, spec: { range: number, brightness: number, colour: Color3 }): PointLight
	local holder = model:FindFirstChildWhichIsA("BasePart") :: BasePart
	local attachment = Instance.new("Attachment")
	attachment.Name = "LightSpot"
	attachment.CFrame = holder.CFrame:ToObjectSpace(PropSpot.tipOf(model, name))
	attachment.Parent = holder
	local light = Instance.new("PointLight")
	light.Range = spec.range
	light.Brightness = spec.brightness
	light.Color = spec.colour
	light.Shadows = false
	light.Parent = attachment
	return light
end

return PropSpot
