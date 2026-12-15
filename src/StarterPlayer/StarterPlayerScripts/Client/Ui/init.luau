--!strict
--[[
	Ui: the game's UI kit.

	  Tokens    every colour, font, size and timing
	  Skin      how each part looks: drawn in code or an uploaded image (edit
	            this to swap art)
	  Face      paints one Skin row into a frame
	  Icons     icons from Skin.icons (drawn shapes, images or initials)
	  Surfaces  slot, bar, panel, button, touchButton, titleCard: what screens use
	  Gallery   one of everything on one screen, for reviewing the look
	  ItemIcons the line icon for each item and empty slot (Glass atlas names)
	  ItemArt   each item's render (its real model), when it has one

	Screens require this and use Ui.Surfaces; only Surfaces and Face read the
	Skin. See Skin.luau for how to put a picture in place of a drawn part.
]]

return {
	Tokens = require(script.Tokens),
	Skin = require(script.Skin),
	Face = require(script.Face),
	Icons = require(script.Icons),
	Surfaces = require(script.Surfaces),
	Gallery = require(script.Gallery),
	Glass = require(script.Glass),
	GlassArt = require(script.GlassArt),
	HudLayout = require(script.HudLayout),
	ItemIcons = require(script.ItemIcons),
	ItemArt = require(script.ItemArt),
}
