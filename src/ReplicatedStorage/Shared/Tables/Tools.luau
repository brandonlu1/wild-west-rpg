--!strict
--[[
	Tools: what each launch tool (design p5) does in the hands. Keys are item
	keys in Tables.Items (kind "Tool"); Services/World/Tools runs them and
	ToolController draws them. Rules over this table: Shared.Tools.Rules.

	  prop      the review reel's box prop in the hand (Tables.TestKit.props):
	            a placeholder until the tool's own model is made (ART)
	  hold      where that prop sits while the tool is out: "R" or "L" (a
	            hand's grip), "R@x,y,z,rx,ry,rz" (an offset from it), as
	            Tables.TestKit spells it. A tool with no prop and hold is
	            never in the hands (the tonic is drunk from the slot; the
	            saddlebags go on a horse)
	  holdClip  a TestKit clip looped on the upper body while it is out
	  use       what it does now:
	              "drink"  used straight from the hotbar: one is used up,
	                       useClip plays (its props timed for everyone) and
	                       `heal` health comes back over `healSeconds`,
	                       starting `healAt` seconds into the clip
	              "mine"   the ore veins take it out (Services/World/Mining)
	              "light"  lights the ground round it while out (`light`)
	              "lens"   narrows the holder's view to `lensFov` while out
	              nil      nothing yet: `later` names who will use it, through
	                       Tools.takeOut / Tools.carries (docs/tools.md)
	  later     the feature that will give it its use

	First-guess numbers to tune in playtests.
]]

export type Light = { range: number, brightness: number, colour: Color3 }

export type Tool = {
	prop: string?,
	hold: string?,
	holdClip: string?,
	use: ("drink" | "mine" | "light" | "lens")?,
	useClip: string?,
	heal: number?,
	healSeconds: number?,
	healAt: number?,
	light: Light?,
	lensFov: number?,
	later: string?,
}

local Tools: { [string]: Tool } = {
	Pick = {
		prop = "pick",
		hold = "R@0,0,0.85,0,0,0", -- the swing's grip, so the pick doesn't jump when a swing starts
		use = "mine",
	},
	Lantern = {
		prop = "lantern",
		hold = "R",
		holdClip = "LanternRaise",
		use = "light",
		light = { range = 20, brightness = 1.6, colour = Color3.fromRGB(255, 190, 120) },
	},
	Spyglass = {
		prop = "spyglass",
		hold = "R",
		holdClip = "Spyglass",
		use = "lens",
		lensFov = 24,
	},
	FieldTonic = {
		use = "drink",
		useClip = "DrinkTonic",
		heal = 40,
		healSeconds = 4,
		healAt = 0.78, -- the long chug
	},
	GoldPan = {
		prop = "goldpan",
		hold = "R",
		later = "F12 panning: river gravel spots",
	},
	Shovel = {
		prop = "shovel",
		hold = "R@0,0,0.60,0,0,0",
		later = "F31 treasure maps: map caches and buried strongboxes",
	},
	Lockpicks = {
		prop = "lockpick",
		hold = "R",
		later = "F47 holdups and F30 heists: strongboxes and cell doors",
	},
	Lasso = {
		prop = "lasso_coil",
		hold = "L",
		later = "F46 lasso",
	},
	CampKit = {
		prop = "bedroll",
		hold = "R@-0.966,-0.148,0.606,-168.50,-76.70,-88.07", -- as the pitch clip carries it
		later = "T46 camp kit",
	},
	BearTrap = {
		prop = "beartrap_hang",
		hold = "R",
		later = "T46 bear trap",
	},
	Saddlebags = {
		later = "F45 horses",
	},
}

return Tools
