--!strict
--[[
	LongGunProp (client): every character's carried long gun, drawn on this
	device (2026-12-02). GunProp's sibling for key 2; GunProp keeps the
	pistols.

	The gun is the review reel's box prop (Tables.TestKit.props, built by
	Util.BoxProp), the same shape the clips were made around, so the hands
	land on it exactly. It rides on the back at the shape's `stow` (a spot
	on the UpperTorso) and sits in the right hand's RightGripAttachment
	(grip space: -Z the muzzle) while the gun is out.

	When it moves comes from the clips' own prop timelines (Tables.TestKit),
	so it is always the moment the clip shows: the draw takes it off the back
	at its swap time, the holster puts it back at its own, and the clips with
	more than one prop show them too (the shotgun broken open through its
	reload, the cartridges and shells in the left hand). Outside those clips:
	in the hand while LongGun.inHands, else on the back. During a Brand the
	hands are on the Brand's own things, so it goes onto the back.

	Client only: each device builds the props for every character it sees
	(anchored, no collision, never hit by a ray: CanQuery is off) in the
	Workspace folder "LongGunProps", and places them every frame.

	  update(character, now, handsBusy)  LoadoutController, every frame, every character
	  sweep()                            drops props of characters that have gone
	  tip(character)                     the muzzle (CFrame, -Z out of the barrel)
	                                     while the gun is in a hand, else nil
]]

local Workspace = game:GetService("Workspace")

local BoxProp = require(script.Parent.Parent.Util.BoxProp)
local LongGun = require(script.Parent.LongGun)
local TestKit = require(script.Parent.Parent.Tables.TestKit)

local LongGunProp = {}

local PROPS: { [string]: any } = (TestKit :: any).props

type Entry = {
	key: string,
	models: { [string]: Model },
	where: { [string]: string },
}

local entries: { [Model]: Entry } = {}
local folder: Folder? = nil

local function propsFolder(): Folder
	if folder == nil or folder.Parent == nil then
		local f = Instance.new("Folder")
		f.Name = "LongGunProps"
		f.Parent = Workspace
		folder = f
	end
	return folder :: Folder
end

local function clear(character: Model)
	local entry = entries[character]
	if entry then
		for _, model in entry.models do
			model:Destroy()
		end
		entries[character] = nil
	end
end

local function whereAt(timeline: { any }, t: number): string
	local where = "hide"
	for _, key in timeline do
		if t + 1e-6 >= key[1] then
			where = key[2]
		end
	end
	return where
end

local function numbers(text: string): { number }
	local out = {}
	for _, piece in string.split(text, ",") do
		table.insert(out, tonumber(piece) or 0)
	end
	return out
end

-- A hand's grip attachment (Roblox's RightGripAttachment, -Z out of the fist).
local function gripFrame(character: Model, side: string): CFrame?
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

local function placement(character: Model, name: string, where: string): CFrame?
	if where == "R" or where == "L" then
		return gripFrame(character, if where == "R" then "Right" else "Left")
	end
	local head = string.sub(where, 1, 2)
	if head == "R@" or head == "L@" then
		local grip = gripFrame(character, if head == "R@" then "Right" else "Left")
		local v = numbers(string.sub(where, 3))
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
	return nil -- "hide", and the ground spots no long-gun clip uses
end

-- Where every prop of the gun is right now.
local function wanted(character: Model, spec: LongGun.Spec, now: number, handsBusy: boolean): { [string]: string }
	local out: { [string]: string } = {}
	if handsBusy then
		out[spec.prop] = "stow"
		return out
	end
	local action, t = LongGun.action(character, now)
	local row = action and spec.rows[action]
	if row then
		for _, entry in row.props do
			out[entry[1]] = whereAt(entry[2], t)
		end
	end
	if out[spec.prop] == nil then
		-- Not in the clip's timeline (or no clip): wherever the gun is.
		local open = false
		for name, where in out do
			if where ~= "hide" and name ~= spec.prop and string.find(name, spec.prop, 1, true) == 1 then
				open = true -- another version of the gun is showing (the shotgun broken open)
			end
		end
		if not open then
			out[spec.prop] = if LongGun.inHands(character, now) then "R" else "stow"
		end
	end
	return out
end

-- Shows the long gun `character` carries where it is now (nothing if it
-- carries none). `handsBusy`: a Brand has the hands.
function LongGunProp.update(character: Model, now: number, handsBusy: boolean?)
	local spec = LongGun.of(character)
	if spec == nil or character.Parent == nil then
		clear(character)
		return
	end
	local entry = entries[character]
	if entry and entry.key ~= spec.key then
		clear(character)
		entry = nil
	end
	if entry == nil then
		entry = { key = spec.key, models = {}, where = {} }
		entries[character] = entry
	end
	local e = entry :: Entry

	local where = wanted(character, spec, now, handsBusy == true)
	for name, spot in where do
		local model = e.models[name]
		if model == nil and spot ~= "hide" and PROPS[name] then
			model = BoxProp.build(name, PROPS[name])
			e.models[name] = model
		end
		if model then
			local frame = placement(character, name, spot)
			if frame then
				model:PivotTo(frame)
				if model.Parent == nil then
					model.Parent = propsFolder()
				end
			elseif model.Parent ~= nil then
				model.Parent = nil
			end
		end
	end
	for name, model in e.models do
		if where[name] == nil and model.Parent ~= nil then
			model.Parent = nil
		end
	end
	e.where = where
end

-- Drops the props of characters that have left the game or respawned.
function LongGunProp.sweep()
	for character in entries do
		if character.Parent == nil then
			clear(character)
		end
	end
end

-- The muzzle of the gun in `character`'s hand (its shape's `tip`, -Z along
-- the barrel), or nil while it is on the back or not shown.
function LongGunProp.tip(character: Model): CFrame?
	local spec = LongGun.of(character)
	local entry = entries[character]
	if spec == nil or entry == nil or entry.key ~= spec.key then
		return nil
	end
	local where = entry.where[spec.prop]
	local model = entry.models[spec.prop]
	if model == nil or model.Parent == nil or where == nil or (string.sub(where, 1, 1) ~= "R" and string.sub(where, 1, 1) ~= "L") then
		return nil
	end
	local tip = PROPS[spec.prop].tip
	return model:GetPivot() * CFrame.new(tip[1], tip[2], tip[3])
end

return LongGunProp
