--!strict
--[[
	TradeLayouts: where each skill sits on a station screen, as on the
	approved "Trade Screens Mock". The client (StationScreens) draws from
	this; the unit test checks every skill of a laid-out tree has a spot.

	  shaft      Mining's claim board: the tree is the mine. Each depth is a
	             row labelled with the level it opens at (depths, top to
	             bottom); x runs across the shaft (0 to 1).
	  blueprint  a trade bench: x and y across the paper (0 to 1). Square
	             spots are the recipe line (Gun Parts); links are the lines
	             drawn between spots.
]]

export type ShaftSpot = { x: number, depth: number }
export type Shaft = { depths: { number }, spots: { [string]: ShaftSpot } }
export type BlueprintSpot = { x: number, y: number, square: boolean? }
export type Blueprint = { spots: { [string]: BlueprintSpot }, links: { { string } } }

local TradeLayouts = {}

TradeLayouts.shaft = {
	mining = {
		depths = { 2, 5, 8, 12, 15 },
		spots = {
			SureSwing = { x = 0.3, depth = 1 },
			RichSeams = { x = 0.66, depth = 1 },
			ProspectorsEye = { x = 0.3, depth = 2 },
			PanMaster = { x = 0.66, depth = 2 },
			HardRock = { x = 0.5, depth = 3 },
			LuckyStrike = { x = 0.3, depth = 4 },
			Blasting = { x = 0.66, depth = 5 },
		},
	},
} :: { [string]: Shaft }

TradeLayouts.blueprint = {
	gunsmithing = {
		spots = {
			GunPartsI = { x = 0.08, y = 0.5, square = true },
			ThriftyBench = { x = 0.24, y = 0.16 },
			QuickBench = { x = 0.24, y = 0.84 },
			FineGuns = { x = 0.64, y = 0.16 },
			GunPartsII = { x = 0.46, y = 0.5, square = true },
			Engraving = { x = 0.64, y = 0.84 },
			GunPartsIII = { x = 0.86, y = 0.5, square = true },
		},
		links = {
			{ "GunPartsI", "GunPartsII" },
			{ "GunPartsII", "GunPartsIII" },
			{ "GunPartsI", "ThriftyBench" },
			{ "GunPartsI", "QuickBench" },
			{ "ThriftyBench", "FineGuns" },
			{ "GunPartsII", "Engraving" },
		},
	},
} :: { [string]: Blueprint }

return TradeLayouts
