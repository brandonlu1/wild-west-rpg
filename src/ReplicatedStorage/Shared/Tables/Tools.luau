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
	            never held (the tonic, camp kit and bear trap are used
	            straight from the slot; the saddlebags go on a horse)
	  holdClip  a TestKit clip looped on the upper body while it is out
	  use       what it does now:
	              "drink"  used straight from the hotbar: one is used up,
	                       useClip plays (its props timed for everyone) and
	                       `heal` health comes back over `healSeconds`,
	                       starting `healAt` seconds into the clip
	              "place"  used straight from the hotbar where the player
	                       stands: useClip plays and what it leaves on the
	                       ground is placed (Services/World/Camps, BearTraps);
	                       nothing is used up
	              "mine"   the ore veins take it out (Services/World/Mining)
	              "light"  lights the ground round it while out (`light`)
	              "lens"   narrows the holder's view to `lensFov` while out
	              nil      nothing yet: `later` names who will use it, through
	                       Tools.takeOut / Tools.carries (docs/tools.md)
	  light     the glow it gives off: the held lantern's, or the camp's fire
	  wheel     its place on the tool wheel, clockwise from the top (nil: not
	            on it); `icon` (a GlassArt icon) and `blurb` are what the
	            wheel and the hotbar slot show
	  later     the feature that will give it its use
	  trap      a trap's numbers: how many one player may have set, its
	            `radius` in studs, and what it does to a creature of each rank
	            (Tables.NpcTypes): `hold` seconds it can't move or act (nil:
	            too big to hold), then `slow` seconds limping

	First-guess numbers to tune in playtests.
]]

export type Light = { range: number, brightness: number, colour: Color3 }
export type Catch = { hold: number?, slow: number }
export type Trap = { limit: number, radius: number, catch: { [string]: Catch } } -- catch: by NpcTypes rank

export type Tool = {
	prop: string?,
	hold: string?,
	holdClip: string?,
	use: ("drink" | "place" | "mine" | "light" | "lens")?,
	useClip: string?,
	heal: number?,
	healSeconds: number?,
	healAt: number?,
	light: Light?,
	lensFov: number?,
	trap: Trap?,
	later: string?,
	wheel: number?,
	icon: string?,
	blurb: string?,
}

local Tools: { [string]: Tool } = {
	Pick = {
		wheel = 4,
		icon = "tool",
		blurb = "Mines ore veins",
		prop = "pick",
		hold = "R@0,0,0.85,0,0,0", -- the swing's grip, so the pick doesn't jump when a swing starts
		use = "mine",
	},
	Lantern = {
		wheel = 1,
		icon = "lantern",
		blurb = "Lights the dark",
		prop = "lantern",
		hold = "R",
		holdClip = "LanternRaise",
		use = "light",
		light = { range = 20, brightness = 1.6, colour = Color3.fromRGB(255, 190, 120) },
	},
	Spyglass = {
		wheel = 3,
		icon = "spyglass",
		blurb = "Scout and mark for the posse",
		prop = "spyglass",
		hold = "R",
		holdClip = "Spyglass",
		use = "lens",
		lensFov = 24,
	},
	FieldTonic = {
		wheel = 10,
		icon = "tonic",
		blurb = "Heals over time",
		use = "drink",
		useClip = "DrinkTonic",
		heal = 40,
		healSeconds = 4,
		healAt = 0.78, -- the long chug
	},
	GoldPan = {
		wheel = 5,
		icon = "pan",
		blurb = "Pans a creek for gold",
		prop = "goldpan",
		hold = "R",
		later = "F12 panning: river gravel spots",
	},
	Shovel = {
		wheel = 6,
		icon = "shovel",
		blurb = "Digs up caches",
		prop = "shovel",
		hold = "R@0,0,0.60,0,0,0",
		later = "F31 treasure maps: map caches and buried strongboxes",
	},
	Lockpicks = {
		wheel = 7,
		icon = "picks",
		blurb = "Opens a strongbox quietly",
		prop = "lockpick",
		hold = "R",
		later = "F47 holdups and F30 heists: strongboxes and cell doors",
	},
	Lasso = {
		wheel = 2,
		icon = "lasso",
		blurb = "Ropes outlaws and cattle",
		prop = "lasso_coil",
		hold = "L",
		later = "F46 lasso",
	},
	CampKit = {
		wheel = 9,
		icon = "tent",
		blurb = "Makes camp",
		use = "place",
		useClip = "CampKitPitch",
		light = { range = 16, brightness = 1.2, colour = Color3.fromRGB(255, 150, 70) }, -- the cook fire
	},
	BearTrap = {
		wheel = 8,
		icon = "trap",
		blurb = "Holds what steps in",
		use = "place",
		useClip = "BearTrapSet",
		trap = {
			limit = 3,
			radius = 1.5,
			catch = {
				mob = { hold = 4, slow = 3 },
				elite = { hold = 2.5, slow = 3 },
				boss = { slow = 4 }, -- mini-bosses too: a held boss would break its fight
			},
		},
	},
	Saddlebags = {
		later = "F45 horses",
	},
}

return Tools
