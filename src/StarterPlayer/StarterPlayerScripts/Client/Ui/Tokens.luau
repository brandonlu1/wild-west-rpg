--!strict
--[[
	Tokens: every colour, font, size and timing the UI uses, in one place.

	The values are the design document's (page 9, "Colors and type"). Screens
	and the Skin never write a raw Color3 or font: they name a token here, so a
	restyle is an edit to this file.

	Fonts: Studio's built-in families (custom font uploads aren't possible).
	Roboto Slab, which the document asked for, isn't built in, so headings use
	Merriweather until a Creator Store Western face is chosen.
]]

local Tokens = {}

Tokens.colour = {
	ink = Color3.fromHex("2A211B"), -- outlines, dark panels, body text on paper
	inkSoft = Color3.fromHex("3D3027"), -- dark panel faces, one step up from ink
	paper = Color3.fromHex("F1E4C8"), -- menu panels, posters
	paperShade = Color3.fromHex("DCCBA6"), -- paper's flat shadow side
	leather = Color3.fromHex("6B3F26"), -- tab bars, menu frames
	wood = Color3.fromHex("8A5A36"), -- shop counters, signboards
	brass = Color3.fromHex("C9A24B"), -- primary buttons, corners, selection
	brassDeep = Color3.fromHex("9C7A2E"), -- the lip under a brass button
	sun = Color3.fromHex("F2C14E"), -- your health, gold, XP, "lit"
	ember = Color3.fromHex("D9483B"), -- enemy health, danger, cancel
	emberDeep = Color3.fromHex("9E2F26"),
	heal = Color3.fromHex("A8E06B"), -- healing, success
	starsteel = Color3.fromHex("7FE3FF"), -- Brands, Legendaries
	textOnInk = Color3.fromHex("F7EFDF"), -- text on dark panels
	white = Color3.new(1, 1, 1),

	-- Rarity: always paired with a label and a frame shape, never colour alone.
	Common = Color3.fromHex("C9C2B6"),
	Rare = Color3.fromHex("6FB7FF"),
	Epic = Color3.fromHex("B07CFF"),
	Legendary = Color3.fromHex("FFC94A"),
}

export type ColourName = string

local function family(name: string, weight: Enum.FontWeight?): Font
	return Font.new(`rbxasset://fonts/families/{name}.json`, weight or Enum.FontWeight.Regular)
end

Tokens.font = {
	body = family("BuilderSans", Enum.FontWeight.Medium), -- body, small text
	number = family("BuilderSans", Enum.FontWeight.ExtraBold), -- numbers, key letters
	heading = family("Merriweather", Enum.FontWeight.Bold), -- headings, item names
	title = family("Merriweather", Enum.FontWeight.Heavy), -- title cards, caps only
	flavour = family("SpecialElite"), -- telegrams, the Gazette, notes
	impact = family("Bangers"), -- damage numbers, impact words; never sentences
}

Tokens.size = {
	ink = 2, -- outline width on most surfaces
	inkHeavy = 3,
	shadow = 4, -- flat drop shadow offset
	corner = 3, -- corner radius: small, so shapes read cut, not bubbly
	stud = 7, -- brass corner diamond
	text = { small = 13, body = 16, heading = 20, title = 44 },
	touch = 64, -- touch buttons (>= 48 points)
	slot = Vector2.new(76, 76),
	gap = 10,
}

-- Seconds. The VFX rule carries over: things snap on and off, they don't fade.
Tokens.time = {
	pop = 0.12, -- a press or a "ready" punch
	flash = 0.06, -- a white flash frame
	slide = 0.18, -- a panel coming in
}

function Tokens.colourOf(name: ColourName): Color3
	local c = Tokens.colour[name]
	if c == nil then
		error(`Ui.Tokens: no colour named {name}`, 2)
	end
	return c
end

return Tokens
