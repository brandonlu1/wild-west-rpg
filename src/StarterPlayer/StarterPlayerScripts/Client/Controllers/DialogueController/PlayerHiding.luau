--!strict
--[[
	DialogueController.PlayerHiding: every player's character, yours too,
	hidden on this device while a talk's camera is on a townsperson, so
	nobody stands in the shot (user, 2026-12-14).

	Bodies, faces, worn and held things and their effects stop drawing
	(LocalTransparencyModifier), their shadows go off, and so do the name and
	health over each head. A character that spawns or a piece put on
	meanwhile hides as it comes; a piece taken off shows again at once.
	Turning it off puts back each value it changed, unless something else
	wrote that value since. A rider's horse is its own model and stays.

	The talk's camera is Scriptable while players are hidden, so Roblox's
	camera, the one other writer of your own body's LocalTransparencyModifier
	(its close-up fade), leaves it alone.

	  PlayerHiding.set(hidden)   on or off; the same again changes nothing
]]

local Players = game:GetService("Players")

type Rule = { class: string, hidden: { [string]: any } }
type Hidden = { rule: Rule, was: { [string]: any } } -- was: the values hiding replaced

local NOT_DRAWN = 1 -- LocalTransparencyModifier

-- What hiding writes on each kind of piece, first match wins. Every class here but the Humanoid has
-- LocalTransparencyModifier (checked in Studio, 2026-12-14); this device's writes stay on it.
local RULES: { Rule } = {
	-- the modifier alone leaves the shadow drawn
	{ class = "BasePart", hidden = { LocalTransparencyModifier = NOT_DRAWN, CastShadow = false } },
	{ class = "Decal", hidden = { LocalTransparencyModifier = NOT_DRAWN } }, -- faces, and Textures
	{ class = "ParticleEmitter", hidden = { LocalTransparencyModifier = NOT_DRAWN } },
	{ class = "Trail", hidden = { LocalTransparencyModifier = NOT_DRAWN } },
	{ class = "Beam", hidden = { LocalTransparencyModifier = NOT_DRAWN } },
	{ class = "Fire", hidden = { LocalTransparencyModifier = NOT_DRAWN } },
	{ class = "Smoke", hidden = { LocalTransparencyModifier = NOT_DRAWN } },
	{ class = "Sparkles", hidden = { LocalTransparencyModifier = NOT_DRAWN } },
	-- Roblox's name and health over the head
	{ class = "Humanoid", hidden = { DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None } },
}

local PlayerHiding = {}

local hiding = false
local pieces: { [Instance]: Hidden } = {}
local watched: { [Model]: true } = {}
local links: { RBXScriptConnection } = {}

local function ruleFor(piece: Instance): Rule?
	for _, rule in RULES do
		if piece:IsA(rule.class) then
			return rule
		end
	end
	return nil
end

local function hidePiece(piece: Instance)
	local rule = ruleFor(piece)
	if rule == nil then
		return
	end
	local entry = pieces[piece]
	if entry == nil then
		entry = { rule = rule, was = {} }
		pieces[piece] = entry
	end
	local target: any = piece
	for property, value in rule.hidden do
		local current = target[property]
		if current ~= value then
			-- the first value seen is the one to give back (a piece streamed in again keeps it)
			if entry.was[property] == nil then
				entry.was[property] = current
			end
			target[property] = value
		end
	end
end

local function restore(piece: Instance, entry: Hidden)
	local target: any = piece
	for property, value in entry.was do
		-- a value something else wrote meanwhile stands
		if target[property] == entry.rule.hidden[property] then
			target[property] = value
		end
	end
end

local function showPiece(piece: Instance)
	local entry = pieces[piece]
	if entry then
		pieces[piece] = nil
		restore(piece, entry)
	end
end

local function watchCharacter(character: Model?)
	if character == nil or watched[character] then
		return
	end
	watched[character] = true
	table.insert(links, character.DescendantAdded:Connect(hidePiece))
	table.insert(links, character.DescendantRemoving:Connect(showPiece))
	for _, piece in character:GetDescendants() do
		hidePiece(piece)
	end
end

local function watchPlayer(player: Player)
	table.insert(links, player.CharacterAdded:Connect(watchCharacter))
	watchCharacter(player.Character)
end

function PlayerHiding.set(hidden: boolean)
	if hidden == hiding then
		return
	end
	hiding = hidden
	if hidden then
		table.insert(links, Players.PlayerAdded:Connect(watchPlayer))
		for _, player in Players:GetPlayers() do
			watchPlayer(player)
		end
		return
	end
	for _, link in links do
		link:Disconnect()
	end
	table.clear(links)
	table.clear(watched)
	local shown = pieces
	pieces = {}
	for piece, entry in shown do
		restore(piece, entry)
	end
end

return PlayerHiding
