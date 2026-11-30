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

## Player movement

Players move under Roblox's Server Authority (`Workspace.AuthorityMode = Server`).
`Shared/Movement` runs the same code on the server and the predicting client
inside `RunService:BindToSimulation()`: the dash push and which clips play.
Every number and clip id is in `Shared/Movement/Config.luau`. The client's
`MovementController` only draws (dust, FOV punch, touch button). An empty
`Animate` in StarterCharacterScripts replaces Roblox's default animator.

Walk and run: characters walk (5.5 studs a second, the cowboy swagger clip)
and run only while Sprint is held (18 studs a second, the arms-back run): Left
Ctrl, clicking the left stick on a gamepad, or the on-screen RUN button. The
server sets the speed. The walk and run clips cross-fade by ground speed.
The gun can't come up while running: no aiming and no firing.

The walk is an exaggerated outlaw swagger: left thumb hooked in the belt,
right hand on the gun at the hip, elbows flared, hips swinging. Its boots are
pinned to the ground and its hands to the belt: `walk_cowboy` in
`tools/animations/make_clips.py` moves each planted boot straight back at the
walking speed and solves the hip and knee angles to keep it there, and solves
each arm to keep its wrist on a spot fixed to the hips. So the walk
speed in `Config.Speed` and the clip are a pair. R15 legs are 1.93 studs long,
which caps a swagger-paced walk at about 5.5.

Dash: Q, gamepad Y, or the on-screen button on phones; every 3 seconds.

Roll: E, gamepad B, or the on-screen button; a forward tumble of about 12
studs, from the ground only, every 1.2 seconds. The character commits to one
direction. No invincibility yet. E is also Roblox's default interact key
(ProximityPrompt), so prompts will need another key once NPCs have them.

Pistol (animation only for now, nothing is hit): left mouse button or gamepad
R2 fires, no faster than 2.5 shots a second; right mouse button or gamepad L2
aims while held. A shot from the hip raises the gun by itself. The aim and
fire clips move only the gun arm, shoulders and head, so they play over the
walk. Not during a roll or while running. A placeholder revolver (`GunProp`) sits in the right
hand. Real shots will go WeaponController -> FireRequest -> WeaponService.

## Animations

The Western clips are written as code in `tools/animations/make_clips.py`
(R15 poses per keyframe). Run it from the repo root:

```
python -I tools/animations/make_clips.py
```

It writes `dev/Animations/<Clip>.rbxmx`, which Rojo maps to
`ServerStorage.DevAnimations` for previewing, and which are uploaded to
Roblox as Animation assets. Put each returned id in `Config.Clips`, along with
the clip's ground speed (walk 4.3, run 12.1 studs a second, measured in Studio).

The Roll clip turns the whole body once around the hips, so its hip height at
each keyframe (`ROLL_GROUND_Y`) was measured on a rig in Studio to keep the
body on the ground. Re-measure that list if the roll poses change.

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
