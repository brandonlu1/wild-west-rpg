# Wild West RPG (working title: Meridian Territory)

Roblox experience: place 90935943938329, universe 10779906067.

The code follows the architecture diagram *How the Meridian Territory runs*:
the server decides, devices draw, the cloud is shared. Every box on that
diagram has a file here. Most are shells (a header saying what the box does and
a "To build" list). Working so far: the Loader and Net, player movement,
and the first pass of "A shot is fired" (see [Shots and hits](docs/shots-and-hits.md)).

## Docs

Read this file, then only the doc for the system you are changing. When you
change a system, update its doc in the same commit.

| Doc | What it covers |
| --- | --- |
| [docs/map.md](docs/map.md) | Where things are: every folder and module, by system |
| [docs/design.md](docs/design.md) | Digest of the design PDF with page refs, and the later decisions that override it |
| [docs/npcs.md](docs/npcs.md) | Creatures and bosses: renderers, AI services, bodies and art |
| [docs/movement.md](docs/movement.md) | Walking, running, rolls, dashes, equipping, aiming and the long guns |
| [docs/shots-and-hits.md](docs/shots-and-hits.md) | Projectiles, hit checks, damage, ammo and reloads |
| [docs/armor-and-status.md](docs/armor-and-status.md) | DamageChain, armor, stun, slow and the other status effects |
| [docs/brands.md](docs/brands.md) | The Q ultimates, Deadeye included; Brand rolls and the Brand Seal |
| [docs/ui.md](docs/ui.md) | The UI kit (Client/Ui), screens, popups and the placeholder surfaces |
| [docs/saves.md](docs/saves.md) | Saves service and PlayerStore: what is saved and when |
| [docs/experience.md](docs/experience.md) | XP, levels, Renown, kill credit; how the unit tests run |
| [docs/places.md](docs/places.md) | Places to discover, first-visit XP, the Map tab and compass waypoints |
| [docs/skill-trees.md](docs/skill-trees.md) | The Skills tab's trees (Quick, Tough, Sharp, Blade), Mining and the trades, slots and respecs |
| [docs/inventory.md](docs/inventory.md) | Bag, worn bag, Vault, gear slots, item rules |
| [docs/trading.md](docs/trading.md) | Trades between two players on a server: what may be traded, the swap that can't dupe, what is saved |
| [docs/tools.md](docs/tools.md) | The launch tools: the Tool slot, the hotbar's tool key, the pick, tonic, lantern and spyglass |
| [docs/mining.md](docs/mining.md) | Ore veins, the timing bar, how the server judges each swing and allows for lag |
| [docs/money-and-vendors.md](docs/money-and-vendors.md) | Dollars, the purse, vendors and stables |
| [docs/analytics.md](docs/analytics.md) | Economy events, the onboarding funnel, custom events, server samples (frame time, NPCs, bytes per player) and live config (switches and scales) |
| [docs/robux.md](docs/robux.md) | Game passes, developer products and receipts |
| [docs/eagles.md](docs/eagles.md) | Eagles (earned and bought), the packs, the Eagle shop and XP boosts |
| [docs/loot.md](docs/loot.md) | What creatures drop |
| [docs/quests.md](docs/quests.md) | Quest checklists, the job board, daily jobs, achievements, kill tallies, story facts |
| [docs/worn-gear.md](docs/worn-gear.md) | Gear and looks shown on the player's own avatar |
| [docs/quality-tier.md](docs/quality-tier.md) | Low, medium and high tiers by device memory |
| [docs/townsfolk.md](docs/townsfolk.md) | R6 town NPCs, their bodies and spots |
| [docs/dialogue.md](docs/dialogue.md) | Talking with the townsfolk: the talk screen, lines and answers, quest offers and hand-ins, the ! and ? markers |
| [docs/horses-and-caravans.md](docs/horses-and-caravans.md) | Riding, NPC riders, hitching, the wagon and its route |
| [docs/animations.md](docs/animations.md) | Clips written as code, weapons clips and the review reel |
| [docs/railway.md](docs/railway.md) | Train travel: the ticket window, the boarding cut scene, the ride, skipping and arriving |
| [docs/demo-spots.md](docs/demo-spots.md) | The testers' `\` key: warps between boss fights, the wild dens and the townsfolk gallery |

## Layout

| Diagram column | Folder in this repo | In Studio |
| --- | --- | --- |
| Each player's device | `src/StarterPlayer/StarterPlayerScripts/Client/Controllers` | `StarterPlayerScripts.Client.Controllers` |
| Network | `src/ReplicatedStorage/Shared/Net` (`Remotes.luau` lists every remote) | `ReplicatedStorage.Shared.Net` |
| Server: the source of truth | `src/ServerScriptService/Server/Services/<Folder>` (Avatar, Combat, Core, Economy, Groups, Mounts, Npc, Progression, Quests, Trading, World; see [docs/map.md](docs/map.md)) | `ServerScriptService.Server.Services` |
| Roblox cloud | `src/ServerScriptService/Server/Cloud` | `ServerScriptService.Server.Cloud` |
| Shared tables | `src/ReplicatedStorage/Shared/Tables` | `ReplicatedStorage.Shared.Tables` |

## Box to file

| Section | Device (client) | Network (`Net.Remotes`) | Server |
| --- | --- | --- | --- |
| NPCs move | NpcRenderer and one renderer per creature and boss (see [NPCs](docs/npcs.md)) | NpcEvents, NpcSnapshots | NpcDirector, Perception, Brain, Navigation, NpcMovement, InterestManager; creatures and bosses in [NPCs](docs/npcs.md) |
| Groups move as one | FormationPlacer | GroupSnapshot | Groups (Asleep, Formation, Fight) |
| Horses and caravans | HorseRenderer, CaravanRenderer | (none: hulls and attributes replicate) | Mounts/Horses (riding, NPC riders, hitching), Mounts/Caravans (the wagon, its team, the route); player riding runs in Shared/Movement/Ride; shapes in Shared/Mounts and Tables/HorseMesh, CaravanMesh; Blender pieces from tools/caravan, loaded by ArtService from Tables/MountArt |
| A shot is fired | WeaponController, EffectsHud, BrandController | FireRequest, Results | WeaponService, HitCheck, DamageChain, Projectiles, BrandService |
| Trading and auctions | TradeWindow, AuctionHouse, InventoryController (Satchel) | TradeRequests, MarketRequests, InventoryRequests, Inventory | TradeService, TradeRules, Inventory, TradeLog, MarketService; Cloud: EscrowStore, ListingsStore |
| Money, shops and vendors (see [Money and vendors](docs/money-and-vendors.md), [Eagles](docs/eagles.md)) | the Money chip (Hud), counter screens, the Store tab (ScreenController) | UiIntents, UiPush | Wallet, Vendors, Eagles, EagleShop (Services/Economy), Stables (Services/Mounts), XpBoosts (Services/Progression); rules in Shared/Economy |
| Quests (see [Quests](docs/quests.md)) | the HUD's tracked quest (Hud), the Quests tab and job board (QuestController) | UiIntents, UiPush | Quests, JobBoard, Achievements, KillTallies, StoryFacts (Services/Quests); rules in Shared/Quests |
| Talking with the townsfolk (see [Dialogue](docs/dialogue.md)) | DialogueController (the camera, the talk screen, the Talk pill and the markers) | UiIntents, UiPush | Npc/Dialogue (the Talk prompts and the quest actions, through Quests); lines in Tables/Dialogues, rules in Shared/Dialogue |
| Train travel (see [Railway](docs/railway.md)) | DialogueController (the ticket window), TrainRide (the trip) | UiIntents, UiPush | World/Railway; rules in Shared/Railway, stations in Tables/Railway |
| Underneath everything | DeviceMemory | Net (the Networking module) | Entities, Scheduler, Metrics, ServerHealth (server samples for analytics), Saves, CrossServer, ArtService (effect meshes), AttributeWatch (characters under Roblox's 64 synced attributes), Policy (Roblox's paid-item rules per player); Cloud: PlayerStore |
| Experience, levels and Renown (design p4; see [Experience and levels](docs/experience.md)) | Hud (the level line) | UiPush | Progression/Experience; kill credit in Entities |
| Places, discovery and waypoints (design p3, p4, p9; see [Places](docs/places.md)) | the Map tab (ScreenController), the compass (Hud) | UiIntents, UiPush | Progression/Discovery, Progression/Map; places in Tables/Places |
| Player movement, equipping and aiming (not on the diagram) | MovementController, LoadoutController, AimController | | |
| Tools in the hands (see [Tools](docs/tools.md)) | ToolController (the hotbar's tool slot, props, lantern light, spyglass), PlacedToolPrompts, MiningController | ToolRequest, MiningSwing, MiningBar | World/Tools, World/Camps, World/BearTraps, World/Mining; rules in Shared/Tools |
| HUD, menus and screens (placeholders for every surface in the design doc; see [UI](docs/ui.md)) | ScreenController (Satchel hub, screens, popups, world labels), Notices (toasts, moments, pick-ups, gains, invites, world events, the sell window); the surface list is Shared/Screens | UiIntents, UiPush | UiBridge (the door every backend claims its buttons through) |

## How a service is written

Every ModuleScript whose parent is a Folder under `Services` (server) or
`Controllers` (client) is started by `Shared/Util/Loader.luau`:

```lua
local WeaponService = {}
WeaponService.Needs = { "HitCheck", "Projectiles", "Inventory" } -- initialised first

local services
function WeaponService.init(registry) -- wire up; must not yield
	services = registry -- services.HitCheck, services.Inventory, ...
end

function WeaponService.start() -- begin work; runs after every init
end

return WeaponService
```

Names must be unique on each side. A `Needs` loop or a missing name stops the
server with a message naming the chain.

Remotes: add one to `Shared/Net/Remotes.luau`, then use `Net.on` / `Net.toAll`
(server; `Net.toNear` for something that happens at a place in the world, sent
only to the players within reach) or `Net.send` / `Net.listen` (client). Client sends are flood-limited per
player; handlers still check their own arguments.

## Tests

Unit tests live in `dev/Tests/Cases/<Name>_Test`. Cases that need no running
game also run outside Studio with Lune, from the repo root:
`lune run tools/tests/run_case.luau <Name>_Test`. Both runners share the
assertions in `dev/Tests/Expect`; the Lune runner's CFrame note is under
"Testing" in [Experience and levels](docs/experience.md).

Creature behaviour is pinned by traces: `lune run tools/tests/creature_traces.luau`
runs the creature services on a fake engine through scripted fights and
compares every frame with `tools/tests/golden`. A change to creature code that
should not change behaviour must leave them all passing ([NPCs](docs/npcs.md)
Testing).

## Syncing to Studio

Rojo 7.7.1 on port 34873 (Brainrot Barber keeps 34872):

```
cd ~/WildWestRPG
~/tools/rojo-7.7.1/rojo.exe serve
```

Then press Connect in the Rojo plugin with port 34873. Rojo owns the `Shared`,
`Server` and `Client` folders and deletes anything inside them that isn't in
`src/`, so put Studio-made assets (models, animations, effects) somewhere else,
such as `ReplicatedStorage.Assets`.
