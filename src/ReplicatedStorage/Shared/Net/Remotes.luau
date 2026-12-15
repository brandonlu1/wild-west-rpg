--!strict
--[[
	Every remote in the game, in one list (the "Network" column of the
	architecture). Net creates them on the server and finds them on the client.
	Add a remote here and nowhere else.

	kind       Event      RemoteEvent: reliable and in order
	           Unreliable UnreliableRemoteEvent: may drop; keep each send under about 900 bytes
	           Function   RemoteFunction: the client waits for an answer
	from       who sends it: "server", "client" or "both"
	perMinute  flood limit per player for client sends (Net drops the rest)
	onlyNear   things that happen at a place in the world: sent only with Net.toNear,
	           to the players within reach (Net.toAll refuses it)
]]

export type Spec = {
	kind: "Event" | "Unreliable" | "Function",
	from: "server" | "client" | "both",
	perMinute: number?,
	onlyNear: boolean?,
	note: string,
}

local Remotes: { [string]: Spec } = {
	-- NPCs move
	NpcEvents = {
		kind = "Event",
		from = "server",
		note = "Spawns, deaths and attack warnings; never dropped",
	},
	NpcSnapshots = {
		kind = "Unreliable",
		from = "server",
		note = "10 to 15 times a second, packed in a buffer; a lost one doesn't matter",
	},

	-- Groups move as one
	GroupSnapshot = {
		kind = "Unreliable",
		from = "server",
		note = "One entry per group: anchor, heading, which members are alive",
	},

	-- A shot is fired
	FireRequest = {
		kind = "Event",
		from = "client",
		perMinute = 900,
		note = "As each pistol or long gun goes off: the crosshair's ray (a point beside the shooter, a direction); a long gun adds its pellets' directions and whether it is the signature; a pistol's Burst Fire shot adds nil, true",
	},
	Results = {
		kind = "Event",
		from = "server",
		note = "One table each, by kind: hit (damage, health, knock-out), impact (bullet meets the world), shot (another player's bullet to draw), brandShot (the targets one shot of a Brand reached)",
		onlyNear = true,
	},
	BrandPick = {
		kind = "Event",
		from = "client",
		perMinute = 60,
		note = "The Legendary test panel: (key) the Brand to carry; Studio or the game's owner only",
	},
	DemoWarp = {
		kind = "Event",
		from = "client",
		perMinute = 60,
		note = "The demo key (\\): (index) the Shared.Tables.DemoStations spot to jump to; Studio or the game's owner only",
	},

	-- Trading and auctions
	TradeRequests = {
		kind = "Event",
		from = "both",
		perMinute = 120,
		note = "Offer, accept, confirm, cancel; the server rechecks each step",
	},
	-- Inventory and gear
	InventoryRequests = {
		kind = "Event",
		from = "client",
		perMinute = 240,
		note = "(requestId, op, args): equip, unequip, move, sort, discard, lock, toVault, fromVault, resync; the server checks each and answers on Inventory",
	},
	Inventory = {
		kind = "Event",
		from = "server",
		note = "('snapshot', rev, snapshot) first and on resync, then ('patch', rev, changes) after any change, at most once a frame (Shared.Inventory.Sync, Snapshot); ('result', requestId, ok, error) per request",
	},

	MarketRequests = {
		kind = "Function",
		from = "client",
		perMinute = 30,
		note = "Search, list, buy; limited per player per minute",
	},

	-- Mining (Services/World/Mining, Controllers/MiningController)
	MiningSwing = {
		kind = "Event",
		from = "client",
		perMinute = 120,
		note = "(seed, swing, pressedAt) one swing at the bar the server opened: its seed, the swing's number in it (1, 2, ...) and the press's server time (workspace:GetServerTimeNow()); the server checks the bar, reach, pace and the pick, judges the timing itself (Shared.Mining.SwingBar) and pays out the ore",
	},
	MiningBar = {
		kind = "Event",
		from = "server",
		note = "('open', vein Model, seed, startedAt, share, swings) the swinger's timing bar, sent on each use of a vein's prompt and when the device's swing count is out of step; ('judged', seed, swing, good) the server's verdict on each swing",
	},

	-- Tools (Services/World/Tools, Controllers/ToolController)
	ToolRequest = {
		kind = "Event",
		from = "client",
		perMinute = 120,
		note = "(op) the hotbar's tool key: 'hold' takes out the tool worn in the Tool slot, 'stow' puts away what is in the hands, 'use' uses the worn tool from the slot (a tonic drunk); the server checks each and sets the character's Tool and ToolAt",
	},

	-- Screens (placeholder UI for every surface in Shared/Screens; UiBridge on the server)
	UiIntents = {
		kind = "Event",
		from = "client",
		perMinute = 240,
		note = "(requestId, intent, payload): a button on a screen, e.g. 'Gunsmith.Buy' {id = 'Peacekeeper'}; the server checks the payload against Shared/Screens and answers on UiPush",
	},
	UiPush = {
		kind = "Event",
		from = "server",
		note = "('result', requestId, ok, error) per intent; ('open', id, data), ('set', id, data), ('close', id), ('toast', text, tone), ('moment', text, sub)",
	},
}

return Remotes
