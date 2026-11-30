# Wild West RPG (working title: Meridian Territory)

Roblox experience: place 90935943938329, universe 10779906067.

The code follows the architecture diagram *How the Meridian Territory runs*:
the server decides, devices draw, the cloud is shared. Every box on that
diagram has a file here. Most are shells (a header saying what the box does and
a "To build" list); only the Loader and Net are working code so far.

## Layout

| Diagram column | Folder in this repo | In Studio |
| --- | --- | --- |
| Each player's device | `src/StarterPlayer/StarterPlayerScripts/Client/Controllers` | `StarterPlayerScripts.Client.Controllers` |
| Network | `src/ReplicatedStorage/Shared/Net` (`Remotes.luau` lists every remote) | `ReplicatedStorage.Shared.Net` |
| Server: the source of truth | `src/ServerScriptService/Server/Services/<Npc, Groups, Combat, Trading, Core>` | `ServerScriptService.Server.Services` |
| Roblox cloud | `src/ServerScriptService/Server/Cloud` | `ServerScriptService.Server.Cloud` |
| Shared tables | `src/ReplicatedStorage/Shared/Tables` | `ReplicatedStorage.Shared.Tables` |

## Box to file

| Section | Device (client) | Network (`Net.Remotes`) | Server |
| --- | --- | --- | --- |
| NPCs move | NpcRenderer | NpcEvents, NpcSnapshots | NpcDirector, Perception, Brain, Navigation, NpcMovement, InterestManager |
| Groups move as one | FormationPlacer | GroupSnapshot | Groups (Asleep, Formation, Fight) |
| A shot is fired | WeaponController, EffectsHud | FireRequest, Results | WeaponService, HitCheck, DamageChain, Projectiles |
| Trading and auctions | TradeWindow, AuctionHouse | TradeRequests, MarketRequests | TradeService, TradeRules, Inventory, TradeLog, MarketService; Cloud: EscrowStore, ListingsStore |
| Underneath everything | DeviceMemory | Net (the Networking module) | Entities, Scheduler, Metrics, Saves, CrossServer; Cloud: PlayerStore |
| Player movement (not on the diagram) | MovementController | | |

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
(server) or `Net.send` / `Net.listen` (client). Client sends are flood-limited per
player; handlers still check their own arguments.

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
