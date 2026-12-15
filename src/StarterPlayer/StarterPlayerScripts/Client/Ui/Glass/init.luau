--!strict
--[[
	Glass: the fantasy glass look (style A of the menu and HUD canvases) for
	the menu shell, the HUD, toasts, title cards and boss bars. The paper
	Surfaces stay for the placeholder screens and popups.

	  Core     tokens (C colours, F fonts, T timings) and the small parts:
	           plate, keyBadge, button, icon, sprite, text, rule, fader
	  Bars     tube (health, stamina, XP, boss) and sweep (cooldowns)
	  Window   the menu shell's window
	  Pane     that window's glass in its layers, at any size (popups too)
	  Tile     the bag's item tile: an item's picture on glass in its rarity
	  Moments  bossBar and titleCard (placed by Ui.HudLayout)
	  MenuButton  the HUD's glass button into a hub tab, its key in a cap

	Buttons  the talk screen's button faces (gold, glass, off, warn), also
	         the shop counter's and the trade window's

	Pictures come from GlassArt (tools/ui/draw_glass.py draws and lists them).
]]

local Bars = require(script.Bars)
local Buttons = require(script.Buttons)
local Close = require(script.Close)
local Core = require(script.Core)
local MenuButton = require(script.MenuButton)
local Moments = require(script.Moments)
local Pane = require(script.Pane)
local Tile = require(script.Tile)
local Window = require(script.Window)

return {
	C = Core.C,
	F = Core.F,
	T = Core.T,
	Core = Core,
	Bars = Bars,
	Window = Window,
	Close = Close,
	Pane = Pane,
	Tile = Tile,
	Buttons = Buttons,
	MenuButton = MenuButton,
	plate = Core.plate,
	button = Core.button,
	keyBadge = Core.keyBadge,
	icon = Core.icon,
	sprite = Core.sprite,
	text = Core.text,
	rule = Core.rule,
	tube = Bars.tube,
	sweep = Bars.sweep,
	window = Window.new,
	bossBar = Moments.bossBar,
	bossBarShowing = Moments.bossBarShowing,
	titleCard = Moments.titleCard,
}
