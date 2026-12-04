--!strict
--[[
	Skin: how every UI part looks. THIS is the file to edit to swap the art.

	Screens never draw anything themselves. They ask Surfaces for a slot, a
	bar, a panel or a button, and each piece of those is painted from one row
	here (Face.paint). A row is either DRAWN (flat shapes made in code) or an
	IMAGE (an uploaded picture). Swapping drawn art for a picture, e.g. a
	Higgsfield frame later, is one row:

		slot = { fill = "inkSoft", ink = "ink", ... }            -- drawn today
		slot = { image = "rbxassetid://123", slice = Rect.new(24, 24, 104, 104) }

	Drawn fields (all optional; colours are Tokens.colour names):
	  fill, fillAlpha       the face colour and its see-through amount (0 solid)
	  ink, inkWidth         outline colour and width (px)
	  corner                corner radius in px, or "round"
	  shadow                flat drop shadow offset (px, down-right), shadowColour, shadowAlpha
	  lip, lipColour        a flat darker band along the bottom, px tall (a button's edge)
	  rule, ruleInset       a thin inner pinstripe in that colour, inset px from the edge
	  studs                 brass diamonds on the four corners, in that colour

	Image fields:
	  image                 "rbxassetid://..."; art for tinting should be drawn white
	  slice                 9-slice centre Rect in image pixels (omit to stretch)
	  sliceScale            scale for the corners (0.5 for art drawn at 2x)
	  colour, alpha         ImageColor3 token and ImageTransparency
	  shadow                same flat offset shadow, drawn as an ink copy of the image

	states: named overrides merged onto the row (Face:set("lit")). An image
	row's states usually swap `image` or `colour`. Rows used for rarity have
	one state per rarity name.

	Icons: Skin.icons maps an icon name (or a Brand's name) to a row. A row
	with `draw` uses Icons.luau's drawn shape; an `image` row shows the
	picture; a name with no row shows its initials.
]]

export type Row = { [string]: any }

local Skin = {}

Skin.parts = {
	-- Ability slot (the hotbar: PISTOLS, the Brand, DASH) ---------------------
	slot = {
		fill = "inkSoft",
		fillAlpha = 0.08,
		ink = "ink",
		inkWidth = 2,
		corner = 3,
		shadow = 4,
		shadowAlpha = 0.45,
		rule = "leather",
		ruleInset = 4,
		studs = "brass",
		states = {
			lit = { ink = "sun", inkWidth = 3, rule = "sun", studs = "sun" },
		},
	},
	slotKey = { fill = "ink", ink = "brass", inkWidth = 1.5, corner = 2 },
	slotName = { fill = "leather", ink = "ink", inkWidth = 2, corner = 2 },
	slotDim = { fill = "ink", fillAlpha = 0.5 }, -- over the whole slot while it cools
	slotShade = { fill = "ink", fillAlpha = 0.35 }, -- the part still to drain
	slotFlash = { fill = "white" },
	slotRarity = {
		fill = "Common",
		states = {
			Common = { fill = "Common" },
			Rare = { fill = "Rare" },
			Epic = { fill = "Epic" },
			Legendary = { fill = "Legendary" },
		},
	},

	-- Bars (your health; XP later) --------------------------------------------
	barTrack = { fill = "ink", ink = "ink", inkWidth = 2, corner = 2, shadow = 3, shadowAlpha = 0.45 },
	barFill = {
		fill = "sun",
		lip = 3,
		lipColour = "brassDeep",
		states = {
			low = { fill = "ember", lipColour = "emberDeep" },
			heal = { fill = "heal", lipColour = "brassDeep" },
		},
	},
	barChunk = { fill = "white" },
	barFillEnemy = { -- a boss's bar (Surfaces.bossBar)
		fill = "ember",
		lip = 3,
		lipColour = "emberDeep",
		states = { low = { fill = "emberDeep", lipColour = "ink" } },
	},
	-- Energy (paper cream, so it never reads as health or Eagles) and the XP line.
	barFillEnergy = {
		fill = "paper",
		lip = 2,
		lipColour = "paperShade",
		states = { winded = { fill = "paperShade", lipColour = "ink" } },
	},
	barFillXp = { fill = "sun" },

	-- The HUD (Hud) --------------------------------------------------------------
	hudPlate = { fill = "ink", corner = 3, shadow = 3, shadowAlpha = 0.45 }, -- money, ammo, effects
	hudPlateSoft = { fill = "ink", fillAlpha = 0.18, corner = 3 }, -- the tracked quest, over the world
	hudBadge = { -- the level
		fill = "brass",
		ink = "ink",
		inkWidth = 2,
		corner = 3,
		lip = 3,
		lipColour = "brassDeep",
		shadow = 3,
		shadowAlpha = 0.45,
	},
	compass = { fill = "inkSoft", ink = "ink", inkWidth = 2, corner = 3, shadow = 3, shadowAlpha = 0.45 },
	compassPin = { fill = "sun", ink = "ink", inkWidth = 2 },
	zoneChip = { -- Outlaw ground; the states are the other two
		fill = "leather",
		ink = "ink",
		inkWidth = 2,
		corner = 2,
		states = { safe = { fill = "inkSoft" }, lawless = { fill = "emberDeep" } },
	},

	-- Menus ----------------------------------------------------------------------
	panel = {
		fill = "paper",
		ink = "ink",
		inkWidth = 3,
		corner = 3,
		shadow = 6,
		shadowAlpha = 0.4,
		rule = "leather",
		ruleInset = 6,
		studs = "brass",
	},
	panelHeader = { fill = "leather", ink = "ink", inkWidth = 2, corner = 2, lip = 3, lipColour = "ink" },
	panelWell = { fill = "paperShade", ink = "ink", inkWidth = 1, corner = 2 }, -- an inset box on paper

	button = {
		fill = "brass",
		ink = "ink",
		inkWidth = 2,
		corner = 3,
		shadow = 4,
		shadowAlpha = 0.5,
		lip = 4,
		lipColour = "brassDeep",
		states = {
			pressed = { shadow = 1, lip = 1 },
			secondary = { fill = "leather", lipColour = "ink" },
			danger = { fill = "ember", lipColour = "emberDeep" },
			disabled = { fill = "paperShade", lipColour = "inkSoft", fillAlpha = 0.2 },
		},
	},

	-- Touch buttons (phones) ----------------------------------------------------
	touch = {
		fill = "ink",
		fillAlpha = 0.25,
		ink = "paper",
		inkWidth = 2,
		corner = "round",
		states = {
			lit = { fill = "sun", fillAlpha = 0.1, ink = "ink" },
			pressed = { fill = "brass", fillAlpha = 0 },
		},
	},

	-- Title cards (HIGH NOON, LEVEL UP) -----------------------------------------
	card = { fill = "ink", ink = "sun", inkWidth = 3, corner = 0, shadow = 7, shadowColour = "ember", shadowAlpha = 0 },
	cardStreak = { fill = "sun" }, -- the speed lines behind it
}

Skin.icons = {
	pistols = { draw = "pistols" },
	rifle = { draw = "rifle" }, -- the long gun slot (key 2), by Tables.Guns `icon`
	shotgun = { draw = "shotgun" },
	dash = { draw = "dash" },
	star = { draw = "star" },
	close = { draw = "close" },
	["Dust Devil"] = { draw = "dustDevil" },
	-- A Brand with no row (Deadeye, Hailstorm...) shows its initials until it gets one.
}

function Skin.row(name: string): Row
	local row = Skin.parts[name]
	if row == nil then
		error(`Ui.Skin: no part named {name}`, 2)
	end
	return row
end

return Skin
