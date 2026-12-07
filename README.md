# Wild West RPG (working title: Meridian Territory)

Roblox experience: place 90935943938329, universe 10779906067.

The code follows the architecture diagram *How the Meridian Territory runs*:
the server decides, devices draw, the cloud is shared. Every box on that
diagram has a file here. Most are shells (a header saying what the box does and
a "To build" list). Working so far: the Loader and Net, player movement,
and the first pass of "A shot is fired" (see Shots and hits below).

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
| NPCs move | NpcRenderer, ScorpionRenderer, SnakeRenderer, CanineRenderer, SnakeBossRenderer (also the boss bar), ArmadilloRenderer (Ironsides: its bar, warnings, cannonballs, dust), JudgeRenderer (his bar, warnings, effects, sounds, the hall cut scene); how often each creature is posed: Shared/Util/RenderLod (every frame near or on screen close by, less often far away or off screen) | NpcEvents, NpcSnapshots | NpcDirector, Perception, Brain, Navigation, NpcMovement, InterestManager; stand-ins: Gunslingers, Scorpions (a Mother Scorpion and her brood), Snakes (rattlesnakes and a Giant Rattlesnake; one skinned, painted Blender body), Canines (coyotes and wolves on a furred wolf body, a hunched desert Dire Wolf on its own; skinned Blender bodies the client walks, trots and gallops), SnakeBoss (Old Rattlebarrel, the first boss fight, in a sand arena at its home in Shared/Tables/WorldMap (Homes.SnakeBoss): a gatling-gun tail aimed just behind you, a venom volley that leaves burning puddles, a charge into a half-circle tail sweep that throws you through Shared/Movement/Knock; it slithers stretched out in an S along its trail and coils only to taunt, fire and sweep, the body and its hitboxes laid alike on devices and the server by Shared/Monsters/SnakeBossBody; its skinned Blender body from tools/monsters/snakeboss.py, plain parts only until that loads), Judge (The Judge, the second boss: a giant R6 body scaled 2.6 in Blender clothes with the user's own faces, at a desert water hole at his home in Shared/Tables/WorldMap (Homes.Judge); a rifle, an ink ledger that bursts the rock you hide behind, a lunge that hurls you, a thrown lump of starsteel; beaten once he kneels, the screen goes black and everyone is moved through Shared/Movement/Warp into a sealed hall 300 studs under the desert for a fiddle cut scene and a second half of jumpable rings, shade lanes and a coin-flip quick draw; R6 clips from tools/animations/judge_clips.py, body from tools/monsters/judge.py, faces from tools/monsters/judge_face.py), Armadillo (Ironsides, the third boss: a reared starsteel armadillo in a hat and spiked boots on temporary sand 600 studs ahead of the spawn, ringed by posts; a hand-loaded cannon clamped under its arm that fires straight along an aim line, claw combos ending in a held overhead slam, a lunge, a tail sweep, a rolling charge that bounces off the posts and smashes into the last, throwing it back dazed with its belly open, a cannonball pound onto you, a curl against fire that bursts outward, and at half health a roar that blasts everyone back into phase two; its shell turns most of a shot (DamageChain armour, Entities weak points) and its starsteel crystals break, cracking the shell further; body, pieces and ball from tools/monsters/armadillo.py); kinds, shapes and timings in Shared/Monsters, Blender pieces from tools/monsters, loaded by ArtService from Tables/MonsterArt |
| Groups move as one | FormationPlacer | GroupSnapshot | Groups (Asleep, Formation, Fight) |
| Horses and caravans | HorseRenderer, CaravanRenderer | (none: hulls and attributes replicate) | Mounts/Horses (riding, NPC riders, hitching), Mounts/Caravans (the wagon, its team, the route); player riding runs in Shared/Movement/Ride; shapes in Shared/Mounts and Tables/HorseMesh, CaravanMesh; Blender pieces from tools/caravan, loaded by ArtService from Tables/MountArt |
| A shot is fired | WeaponController, EffectsHud, BrandController | FireRequest, Results | WeaponService, HitCheck, DamageChain, Projectiles, BrandService |
| Trading and auctions | TradeWindow, AuctionHouse, InventoryController (Satchel) | TradeRequests, MarketRequests, InventoryRequests, Inventory | TradeService, TradeRules, Inventory, TradeLog, MarketService; Cloud: EscrowStore, ListingsStore |
| Money, shops and vendors (see Money and vendors) | the Money chip (Hud), counter screens (ScreenController) | UiIntents, UiPush | Wallet, Vendors (Services/Economy), Stables (Services/Mounts); rules in Shared/Economy |
| Quests (see Quests) | the HUD's tracked quest (Hud), the Journal tab | UiIntents, UiPush | Quests, KillTallies, StoryFacts (Services/Quests); rules in Shared/Quests |
| Underneath everything | DeviceMemory | Net (the Networking module) | Entities, Scheduler, Metrics, Saves, CrossServer, ArtService (effect meshes); Cloud: PlayerStore |
| Experience, levels and Renown (design p4; see Experience and levels) | Hud (the level line) | UiPush | Progression/Experience; kill credit in Entities |
| Player movement, equipping and aiming (not on the diagram) | MovementController, LoadoutController, AimController | | |
| HUD, menus and screens (placeholders for every surface in the design doc; see UI) | ScreenController (Satchel hub, screens, popups, toasts, title cards, world labels); the surface list is Shared/Screens | UiIntents, UiPush | UiBridge (the door every backend claims its buttons through) |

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
`MovementController`, `LoadoutController` and `AimController` only draw (dust,
FOV punch, touch buttons, the hotbar slot, which pistols show, the aim camera
and crosshair). An empty
`Animate` in StarterCharacterScripts replaces Roblox's default animator.

Clip sets: `Config.Library` names every Western clip, and `Config.Set` picks
which ones the game plays. The game is on the anime set: idle, walk, run,
jump, fall, land, aim, shot and gun spin. `PISTOLS` at the top of the config
is 1 for now: the right pistol only, with `DrawPistol`, `HolsterPistol`, the
duelist aim and shot (`DuelAim`, `DuelShot` and their standing versions) and
the pistol slides. Setting it to 2 brings back the two-gun draw (with its
spin), aim and double shot. Saved in the library for later: `gunslingerWalk`
(a hand on each holster), `animeRun` (arms trailing behind), `cowboyWalk`,
the first pistol idle (`pistolIdle`, a hand on the holster), the square-on
one-pistol aim and shot (`oneGunAim`, `oneGunShot`), and the first
single-pistol aim and fire.

The run is `PowerRun`: the sprint's planted legs and forward lean with the
arms pumping close to the body, fore and aft. (Its first version carried the
forearms level at chest height with the elbows out and twisted the shoulders
hard against the hips; the user called it crab walking.) It is the run with
the pistol out too: there is no pistol run for now (user, 2026-11-30), and
`gunslingerRun` and `pistolSprint` stay in the library.
The sprint with the arms swept back (`AnimeSprint`) is kept for characters
with a high enough speed level: `Animate` plays it instead once the number
attribute `SpeedLevel` on the character reaches `Config.SpeedLevel.animeRun`
(10, a placeholder). Nothing sets that attribute yet; whatever grants speed
levels should set it on the server.

Walk and run: characters walk (6 studs a second) and run only while Sprint is
held (18 studs a second): Left Shift (Roblox's shift lock is turned off so it
doesn't fight the sprint), clicking the left stick on a gamepad, or
the on-screen RUN button. The server sets the speed, which comes from the
set's walk and run clips. The walk and run clips cross-fade by ground speed.

Momentum (`Movement/Momentum.luau`, numbers in `Config.Momentum`): speed is
gained and lost over a moment. Holding a direction climbs to a walk in about
0.13 seconds and to a run in 0.4. Letting go of sprint eases a run down to a
walk over half a second. Letting go of everything coasts to a stop on
Source-style friction: about 0.35 seconds and 2.5 studs from a run, 0.17
seconds and half a stud from a walk. Pushing back against the way you are
moving drops the pace to 3 before it builds again. A dash, roll or slide
hands on the speed it ends at, up to a run. The Humanoid still does the
walking (its WalkSpeed follows the pace); only the coast uses the shared push.

Fluid clips: the idle always plays on the bottom layer and the walk fades in
over it by speed, so stopping settles instead of switching. A roll with its
direction still held keeps the walk or run speed instead of stopping, and
its clip lets go at 0.45 seconds and fades into the stride already cycling
underneath, so it never stands up in between.

Pistol out: while the character is armed, `Animate` plays `GunslingerIdle`
instead of the idle (the `idleArmed` slot in `Config.Set`, left out with two
pistols; `runArmed` is the same kind of slot for a pistol run and is empty).
`GunslingerIdle` is a ten-second pose loop:
weight on one leg, both arms hanging, the pistol pointing at the ground and
the eyes off to the side; then the pistol whirls once around the hand as the
forearm snaps up and it stands upright beside the head, weight on the other
leg, eyes ahead; then it is flipped back down. With the gun up (aiming, or
just after a shot) the plain idle goes underneath instead: the moving aim
and shot sit on top of the hips and need them level and facing forward.
While a direction is held the walk also keeps a trace of weight
(`Config.Locomotion.strideTrace`) so it stays in step when the speed passes
through zero on a change of direction.

The aim is a duelist's: side on to the target, the gun shoulder leading,
the pistol arm straight out along the line of the shoulders, the head turned
to look down it. It comes as two clips and so does the shot. Standing with
the aim held, `DuelAimStand` turns the whole body (hips 34 degrees, chest 68,
right foot ahead, left foot back and turned out, left arm hanging behind).
On the move the walk owns the hips, so `DuelAim` is the upper body alone
with the turn in the waist (44 degrees). A shot from the hip uses the moving
pair even standing still, so the muzzle is on the crosshair from its first
frame. `Animate` keeps two eased numbers in attributes, `Raise` (how far the
gun arm is up) and `Stance` (how far into the standing aim), and sets all
four clips' weights from them each step, so the hips and the chest built on
them always match. Each clip is built for its own hips, so the muzzle points
exactly ahead in both; turning the hips under a clip built for the other
would swing it off the crosshair.

Side steps: with the pistol out the character faces the crosshair, so it
can be walking any way from its own point of view. `Animate` picks the walk
from eight directions (STRIDES): ahead (`StrafeForward`), to either side
(`StrafeLeft`, `StrafeRight`), the forward diagonals (`StrafeForwardLeft`,
`StrafeForwardRight`), and the three backward ones, which are the forward
three played in reverse. They are ordinary heel-to-toe walks at the walk's
6 studs a second with planted feet (`directed_gait` and `turned_walk` in
`make_clips.py`): the legs are turned at the hip joints toward the way they
are going (70 degrees for a side step, 36 for a diagonal), knees and toes
with them, and step across each other along the line of travel. With the
gun down the chest turns part of the way with the legs and the head looks
back at the target. The hips themselves stay level and facing ahead in all
of them, because the aim and shot clips sit on the hips and are built for
hips like that: turn them and the muzzle leaves the crosshair. That is also
why going straight ahead has its own clip here: the everyday walk sways its
hips 6 degrees each way, and the aim swung with them. The direction comes
from the move input, is kept in the `StrideFace` attribute, and only changes
when another fits better by `Config.Aim.strideMargin`. (The first side steps
were a wide, low shuffle with the feet pointing ahead; the user called it
crab walking.) Crouched, there are no side steps yet (the crouch-walk
forward or reversed).

Reload: R, gamepad R1, the on-screen LOAD button, or a tap or click on the
HUD's ammo counter, with the pistol out and rounds missing; an empty
magazine reloads by itself (see "Ammo" under Shots and hits).
`ReloadPistol` (1.15 seconds, upper body, so it plays over standing, walking,
running and sliding): the pistol snaps up and open in front of the chest,
the left hand presses rounds home twice, the wrist flicks it shut, it spins
once and settles. No aiming or firing until it ends (`Gun.isReloading`);
it lasts the gun's `reloadSeconds`, the clip stretched to fit. Holstering
(a swap) or a stun cuts it short with nothing loaded.

Burst Fire: Z, gamepad d-pad left, or the on-screen BURST button, with the
pistol out (one pistol only). The pistol's first weapon ability: three shots
fanned from the hip at the crosshair. `BurstFire` (1.0 seconds, upper body):
the pistol drops level to the waist just above the holster, the shoulders
hunch round over it, and the left hand chops the hammer back three times,
one shot each (0.17, 0.35 and 0.53 seconds in, `Config.BurstFire.shotsAt`;
WeaponController sends each as a normal shot). Like a shot, not while
running, rolling or reloading; no aiming, firing, reloading, holstering or
Brand until it ends (`Gun.isBursting`). Cooldown 5 seconds, a placeholder.
The pose is hunched because an R15 arm reaches about 1.66 studs and the
shoulders are almost 2 apart: the left hand can't get to a gun held out
beside the hip. `burst_fire()` in make_clips.py aims the hand at the
hammer (GunProp's Hammer block; the grip is 0.289 studs below the wrist).

The guns can't come up while running: no aiming and no firing. Now and then
while walking with the guns down, the right pistol spins (every 5 to 11
seconds, timed from the simulation clock so the server and client agree).

Planted feet: `planted_gait` in `tools/animations/make_clips.py` moves each
planted foot straight back at the clip's ground speed and solves the hip and
knee angles to keep it there, so the walk and the sprint cannot skate. That
is why each clip carries a speed in the library and `Config.Speed` reads it.
R15 legs are 1.93 studs long, which caps an easy walk at about 6.

Jumping: the leap clip for the first 0.31 seconds, then the fall clip. The
landing crouch plays only when landing slowly, since it plants both feet;
landing at a run goes straight back to running.

Dash: F (it was Q until the Brand took that key), gamepad Y, or the on-screen
button on phones; every 3 seconds.

Crouch and slide: Left Ctrl, gamepad X, or the on-screen DUCK button
(`Movement/Crouch.luau`). Pressed while moving at 9 studs a second or more
it is a slide the way the character is travelling: a walk never is that
fast, a run is, and so is the half second after letting go of sprint while
momentum still carries the speed. From a full run it covers about 13.5
studs, starting at 24 studs a second and slowing to 10; from less speed it
starts and ends proportionally slower. The pose is a slide on the side of the
body: rolled onto the left hip and the outside of the left thigh, the left
leg straight out in front, the right knee up, the left hand down on the
ground, and the gun arm level and pointing ahead. Every 1.5 seconds, ground
only. The
guns work during a slide, which they don't while sprinting or rolling.
With the pistol out (`Animate`, slideSlot): sliding the way it faces is
always the slide on the side of the body, with the gun arm folded up and the
pistol pointing at the sky while the gun is down (`SlidePistol`), and with
the arm level and pointing ahead (the bare-handed pose) while it is up. Only
that arm differs, so raising the gun mid-slide moves the arm and nothing
else. Its hips are rolled right over, so the aim and shot clips can't sit on
it: the pose does the pointing, and a shot there has no recoil clip. With
the gun up the character keeps facing the crosshair while the slide carries
it on, so the slide may also be going to its left or right (`SlideAimLeft`,
`SlideAimRight`: the leg on that side stretched out along the ground, the
other folded under, the body tipped back from the way it is going) or
backward (`SlideAimBack`, one leg stretched out in front with the heel dug
in). Those three keep the hips level and take the aim and shot on top. The
direction is kept in the `SlideFace` attribute and only changes when another
fits clearly better. (`SlideAimForward`, a kneeling slide, is out of use:
switching to it when a shot was fired mid-slide jumped the whole body from
lying to kneeling.) Bare hands only ever slide the way they face, so there
are no bare-handed side slides.
Held any other time it crouches, for as long as it is held (not a toggle;
3 studs a second, eased down to, with its own idle and planted-feet walk).
Holding the input to the end of a slide leaves the character crouched.
Jumping, rolling or dashing stands it up even while the input is held. The camera comes down with
both. Looks only for now: the physics body keeps its standing height, so
crouching doesn't fit under anything, and hits still use the fixed hitboxes.

Roll: E, gamepad B, or the on-screen button; a forward tumble of about 12
studs (15.5 when run out of), from the ground only, every 1.2 seconds. The
character commits to one direction. No invincibility yet. E is also Roblox's default interact key
(ProximityPrompt), so prompts will need another key once NPCs have them.

Bare hands or pistols, the hotbar way Roblox anime RPGs do it (Blox Fruits,
Type Soul): everyone spawns bare-handed with a pistol in each hip holster on a
gun belt. Key 1, gamepad d-pad up, or the PISTOLS slot at the bottom of the
screen draws, and pressing it again holsters. With one pistol (the current
setting) the right hand comes up and in to the grip at the waist (elbow
back, forearm turned in), pulls the pistol 0.4 studs straight out along its
barrel, rocks it level beside the ribs and pushes it out at the waist, in
half a second; holstering is the same backwards. The left pistol stays in
its holster. The holsters sit high on the sides of the hips, flat against
the body: the grip above the belt, the barrel ending at mid-thigh, nearly
upright (10 degrees forward of straight down, so the whole pistol fits on
the side of the hip), a back plate flat on the leg and a pocket for the
muzzle cut low enough to let go after the short pull. `PISTOL_HOLSTER_X`,
`_RAISE` and `_BACK` in `make_clips.py` place them. Moving a holster means
regenerating the draw, the holster clip and the pistol idle, since all
three are built from the grip spot, and updating `Config.Equip.gripPose`.
(R15 arms hang flat against the sides and the hands end at belt height, so
a hanging forearm covers the grip of a holster on the side of the hip.)
(With two pistols: hands to the grips, the pistols snap up and spin once.)
The guns can't aim or fire until the draw ends, and on phones the FIRE and
AIM buttons only show while the pistols are out. `Movement/Equip.luau` holds
the state (simulation); each holstered pistol is placed where the clips' grip
pose holds it (`Config.Equip.gripPose`, from `make_clips.py --grip1`, or
`--grip` for two), so the swap from holster to hand doesn't jump.

Pistols: left mouse button or gamepad
R2 fires, at most once every 0.45 seconds; right mouse button or gamepad L2
aims while held. (With two pistols it is the double shot, the right pistol
then the left 0.19 seconds later, at most once every 0.7 seconds.) A shot
from the hip raises the guns by itself. The aim and
fire clips move only the arms, shoulders and head, so they play over the
walk. Not during a roll or while running. A placeholder revolver (`GunProp`)
sits in each hand.

### Long guns (key 2)

The hotbar follows the Inventory's loadout: 1 the sidearm (the pistols, as
above, unchanged), 2 the long gun, 3 and 4 kept for the blade and the
throwable, then the Brand (Q) and DASH. Key 2 (gamepad: click the right
stick, R3; the d-pad's other three are taken) or the slot draws the long gun
the character carries (the rifle, Trailboss Repeater, or the shotgun,
Messenger Gun) off its back and puts it back again; nothing carried, nothing
happens. Only one of the two is ever out: 2 with the pistols out holsters
them and then draws the long gun, and 1 with the long gun out does the
reverse. The second draw is queued with a start time in the future (the
end of the first holster), so it runs from the clock alone like everything
else in the simulation; `ArmedAt` and `LongAt` may therefore lie ahead.
`Armed` still means the pistols and nothing else.

With the long gun out: RMB (L2) aims (`aim` on the move, `aimStand` standing,
paired like the pistol's), LMB (R2) fires (`fire` / `fireStand`), R (R1)
reloads (its own magazine and reload time, as the pistol's),
Z (d-pad left) its signature with its own cooldown: the rifle's Lever Rush
(four shots) and the shotgun's Both Barrels (both barrels, 16 pellets, Heavy
knockback). Standing still with the gun down it plays its idle; walking,
crouching or sliding the upper-body carry (`RifleCarry`, `ShotgunCarry`;
built, not yet uploaded, so until their ids are in `Config.Library` the
moving aim is laid on lightly instead).

Everything about a gun is data: its row in `Shared/Tables/Guns.luau` names
its clips by role (idle, draw, holster, aim, aimStand, fire, fireStand,
reload, signature, carry), its prop, icon, pellets, spreads, aim zoom and
muzzle, and its stats (from the design doc's Tools and weapons page). The
timings (draw and holster length and the moment the gun changes hands,
reload, shot and signature moments) come from the clips' own rows in
`Tables/TestKit.luau`. A new long gun is a new row there plus its clips.

| What | Where |
| --- | --- |
| State, timings, aim/fire/reload/signature (simulation) | `Movement/LongGun.luau`; the swap in `Movement/Equip.luau` |
| Which clips play | `Movement/Animate.luau` (slots `"<gun>/<role>"`, `Config.LongGunSlots`) |
| The gun on the back or in the hands, for every character | `Movement/LongGunProp.luau` (from `LoadoutController`) |
| Which gun a character carries (`Sidearm`, `LongGun` on the character) | `WeaponService/Loadout`, from the Inventory's worn Sidearm and LongGun (`Inventory.worn`), or the test rack's loaner (`RackLongGun`, testers only; marked `LongLoaner`) |
| Shots: pellets in the gun's spread, realistic flame and gunsmoke | `WeaponController`, `EffectsHud/LongGunArt` |
| Aim zoom and crosshair spread per gun | `AimController` |

## Shots and hits

Every pistol shot is a real projectile, not an instant hit: it takes time to
arrive (200 studs a second for the starter pistol) and falls a little on the
way, so a moving target has to be led. `Shared/Combat/Ballistics.luau` holds
the arithmetic, shared by the server and the clients so both fly the same
path. A shot is aimed at whatever is under the crosshair and tilted up by
the drop over that distance, so a still target under the crosshair is hit.

| Step | Where |
| --- | --- |
| The pistol goes off in the clip; the client takes the crosshair's ray (bent by `Config.Aim.hipSpread` or `aimSpread`), flies its own tracer at once, and sends the ray | `WeaponController` -> `FireRequest` |
| Checks the request against the gun the player wears (pistols out, ray starts near the shooter, the gun's `minGap`; Burst Fire's shots come flagged and are checked as the pistol's signature), finds what the ray lands on, starts a bullet from the shooter's muzzle with that gun's numbers | `WeaponService` (`Loadout.take`, `Cadence`) |
| A long gun's shot sends every pellet's direction too; the server checks the long gun is out, the gun's own rate (`minGap`, the signature's cooldown and shot count), the pellet count and that each pellet is inside the gun's spread, then flies each pellet the same way | `WeaponController`, `WeaponService` |
| Moves each bullet every Heartbeat with one short raycast; the first hitbox or wall ends it | `Projectiles` |
| Rolls the damage, takes it off the target, shoves the target back | `DamageChain`, `Entities` |
| Tells every client: `hit`, `impact`, or another player's `shot` | `Results` |
| Draws it | `EffectsHud` (bullets, impacts), `Feel` (the hit itself) |

The server never takes a hit from a client, only where it was aiming.
Damage is the gun's (`Tables/Guns.luau`) at point blank, falling in a
straight line to half at the gun's range; a hit on the head hitbox doubles
it; each hit rolls 8% either side. Hitboxes are fixed boxes, not body parts:
`Entities.add(model, ...)` gives a model a "Body" and a "Head" box in
`Workspace.Hitboxes`, and its health as attributes on the model. No lag
rewind and no player-versus-player yet (bullets pass through other players;
only a Brand, below, hurts them).

**Ammo.** Each gun's magazine (`holds`) and reload time (`reloadSeconds`)
are its row in `Tables/Guns.luau`; reserve ammo never runs out. The
simulation predicts the magazine on both sides (`Movement/Gun.luau`
`Loaded`, `Movement/LongGun.luau` `LongLoaded`): a shot spends a round, a
signature's shot its `signature.rounds` (Burst Fire and Lever Rush fire only
as many shots as are loaded, Both Barrels needs both shells), an empty gun
reloads by itself, R reloads early, a finished reload fills it, and a swap
or a stun cuts a reload short. The HUD's ammo counter reads it on the device
and is the Reload input's `AmmoCounter` button. WeaponService checks every
shot against its own count (`WeaponService/Ledger.luau`), refilled only when
the server's simulation ran a reload: no shots from an empty magazine,
during a reload, or while `Stunned`. Each gun keeps its own count for the
character's life, so swapping guns never skips a reload. Tests:
`Magazine_Test`, `WeaponLedger_Test`, `WeaponLoadout_Test`.

**Which guns fire (T15).** The pistol and long gun a player fires are the
ones they wear: WeaponService reads `Inventory.worn` on every inventory
change and spawn (`WeaponService/Loadout.luau`) and puts the gun keys on the
character (`Sidearm`, `LongGun`) for the simulation (`Movement.Gun.of`,
`Movement.LongGun.of`). An empty Sidearm slot carries the starter
(`Movement.Gun.STARTER`, the Peacekeeper); an empty LongGun slot, none. A
gun that changes while it is out goes away at once and its reload is cut
short. Each gun's numbers are its `Tables/Guns` row (a row without `clips`
is a pistol). Guns without a finished model use today's props.

## Armor and status effects

Everything that hurts a player goes through `DamageChain.hurtPlayer`
(creatures, NPC bullets, Brands, venom puddles, status ticks). The character's `Armor` attribute (gear)
turns part of each blow by `Shared/Combat/Armor.luau`: at 20 points a blow
does half, and more armor always helps a little less, never to immunity.

Poison, burning, stun and slow are one system for players and creatures:
numbers in `Shared/Tables/StatusEffects.luau`, rules (stacking, renewing,
ticks, holds, stun immunity) in `Shared/Combat/Status.luau`, and the server
service `Combat/StatusEffects` running them. It sets `SpeedScale` and
`Stunned` on the character or creature model, sends a player's effects to
the HUD's Effects plates, and clears everything on death, respawn and
leaving. Armor turns only blows: poison and burning ticks and venom
puddles (damage kinds "venom" and "fire") go through it.

| Source today | Effect |
| --- | --- |
| A rattlesnake's bite or lunge (`Npc/Snakes`) | 1 stack of Poison |
| Wolves hanging on (`Npc/Canines`), a tarantula clinging (`Npc/Tarantulas`) | a held Slow while attached; the strongest counts |

**Who obeys them.** A stunned player (`Shared/Movement/Stun.luau`, read
inside the simulation so the predicting client blocks the same frames)
can't dash, roll, slide, crouch, jump, draw or holster (a dash or roll
already under way finishes at full speed), the legs stop at once
(`Momentum`), and the guns can't aim or reload (`Gun`, `LongGun`).
Attacks are buffered, not lost: a shot, Burst Fire, the long gun's
signature or the Brand pressed during the stun goes off the moment it ends
(`Stun.press`). A slow scales walking and running only; a dash and a
roll keep their distance. Creatures go through `Shared/Util/NpcStatus.luau`
in each AI's Heartbeat loop: stunned, they skip thinking and their frame,
hold still and drop the move under way (no hit lands, holds on players let
go); slowed, the walk the AI asks for is scaled and attack cooldowns
stretch, while pounces, leaps and charges keep their speed so devices'
timelines stay in step.

Stun and burning have no source yet, nor any slow on a creature. **Testing
in Studio:** in Play, set Workspace's `DevStatus` attribute to an effect
name (`Stun`, `Slow`, `Poison`, `Burning`) to put it on every creature
within 40 studs of a player, or `DevStatusSelf` to put it on every player
(each clears itself). Not built: icons and coloured tick numbers. Tests:
`dev/Tests/Cases/Armor_Test`, `Status_Test`, `Stun_Test`, `NpcStatus_Test`.

## Brands (the ultimate)

A Brand is the player's ultimate, on Q (gamepad L1, or its hotbar slot on
phones). Each one is a row of `Shared/Tables/Brands.luau`; there are two,
Dust Devil and Deadeye (below). Until Brand rolls exist, `BrandService` gives
every character Dust Devil, and the cooldown is a 2-second dev value.

Dust Devil (Legendary): the character rises 4.5 studs off the ground, both
pistols out whether or not they were drawn, and spins for 2.2 seconds while
the pistols take turns firing, 22 shots in all. Every shot hits everyone
within 22 studs who has nothing solid between them and the shooter. The 22
studs are measured across the ground (and reach 14 up and down), and a
dashed border is drawn on the ground at that distance so everyone can see
where the shots stop: it sweeps out as the character lifts off, its dashes
march round for the whole spin, and it is gone the instant the Brand ends.
It can be steered slowly while it lasts, and nothing else works until it
ends: no dash, roll, slide, aiming, firing, drawing or reloading. A
knock-out ends it.

Camera: for the length of a Brand the view is the regular one (centred
behind the character, no crosshair), easing out as it starts and back over
the shoulder as it ends (`AimController`). The mouse stays locked if the
pistols were out, so it keeps turning the camera.

| Step | Where |
| --- | --- |
| The press, the rise, the hover, the spin and the cooldown, inside the simulation on the server and the predicting client. State is in attributes on the character (`BrandStart`, `BrandFloor`, `BrandYaw`, `BrandLock`) | `Movement/Brand.luau` |
| The shared push gets vertical force while a Brand is under way, so it can hold the body in the air; the Brand blocks the other moves | `Movement/init.luau` |
| The lift-off pose and the spin pose, on the top animation layer (Action4) | `Movement/Animate`, clips `DustDevilRise` and `DustDevilSpin` |
| Each shot as it comes due: NPCs through `DamageChain`, other players through `DamageChain.hurtPlayer` (armor); then `Results` "brandShot" with the targets reached | `BrandService` |
| The spray of tracers, tracers to the targets, the hotbar slot with its cooldown | `BrandController` |
| Wind ribbons, dust, the lift-off ring, the border at the radius and the light | `BrandController/DustDevilArt` |

NPCs use it too. Each gunslinger (`Server/Services/Npc/Gunslingers.luau`)
carries Dust Devil and uses it every 25 to 50 seconds, once its target is
within 70% of the radius and in sight. It runs the same `Movement/Brand`
step a player does (`Brand.start`, then `Brand.step` each frame), registers
with `BrandService.addNpc` so its shots are dealt, and carries the
`Brands.USER_TAG` tag so clients draw its tracers, wind, dust and border
like a player's. Its shots hit players and other NPCs but never itself, at
the gunslinger's half damage: 3 a shot, 66 for a whole spin. Knocked out
mid-air, it ends at once.

Power: a Brand's damage and radius grow with the number attribute `Power` on
the Player (on the model, for an NPC), read on the server (`Brands.scaled`): for Dust Devil each point
above 1 adds 10% damage and 2% radius. Nothing raises it yet. To try it in
Studio: `game.Players.<name>:SetAttribute("Power", 10)` on the server.

Other players are hit too (`hitsPlayers` in the Brand's row). There are no
PvP zone rules yet, so this is the only thing in the game that lets one
player hurt another, and it does so anywhere.

### Deadeye

The second Brand (Legendary; user, 2026-12-01: "a sniper special move where
the player crouches down, pulls out their sniper, and fires a big anime style
energy beam"). The character drops to one knee where it stands, facing where
the camera looked as it began, takes the long rifle off its back and charges
(1.35 seconds in all); then a beam runs straight ahead, level, up to 180
studs or the first solid thing, for 0.7 seconds, and the character stands
back up 0.5 seconds later. Everyone whose body comes within 3 studs of the
beam's line is hit once for 100 (a Gunslinger is left on 20), with the
finisher weight. Planted the whole time: no drift, no turn, the pistols
holstered. Your camera eases out to at least 16 studs (Dust Devil's is 32),
looking down the beam. Power adds 10% damage and 1% reach a point.

| Step | Where |
| --- | --- |
| The draw, charge, fire and recover phases and the aim (from `BrandYaw`), inside the simulation | `Movement/Brand.luau` |
| The whole pose, one clip started with the power so its beats land on the phases | `Movement/Animate`, clip `DeadeyeShot` (`tools/animations/make_clips.py`) |
| The beam's hits through the fire phase, along the same line clients draw (`BrandService.beamLine`); nothing is sent | `BrandService` |
| The rifle in the hand, the wind-up at the muzzle, the 3D beam, its glass shields and the sparks | `BrandController/DeadeyeArt` (meshes `deadeye`, `deadeyeMeshes`, `deadeyeShield`; the rifle placed by `Shared/Tables/DeadeyeArtTable.luau`) |

The weapon stand by the spawn (`Combat/WeaponStand`) picks between the two:
take the pistols for Dust Devil or the sniper rifle for Deadeye; the pick is
kept through respawns.

Testing: in Studio (or as the game's owner) the LEGENDARY TEST panel
(`Controllers/LegendaryTester`) cycles `Brands.ORDER` with PREV / NEXT or
the `[` `]` keys (`\` hides it); it sends remote `BrandPick`, which the server
only honours in Studio or for the owner. Then Q uses it.

Art direction for Brand effects (user, 2026-11-30): flat anime colours, light
that cuts off instead of fading, and everything kept moving. In practice:
solid unlit colours with no see-through gradients; things end by snapping
off or shrinking to a point, never by fading; a light is on at full or off;
and every piece is always travelling, turning or growing. The shots carry no
blink of light, because ten blinks a second is a strobe.

What a hit looks like is picked by `style` in `Shared/Tables/FeelTuning.luau`:

- `"feel"` (current): the `Feel` controller, built from the design doc "Game
  feel: putting it all together" (user, 2026-11-30). Every number is in
  `FeelTuning`, so it can be tuned without touching code.
- `"backup"`: the first version, kept as it was inside `EffectsHud` (a
  popping number, a white flash, a flinch and a small shove on every hit, a
  bar with a white stretch, an X at the crosshair).

The `Feel` controller is one ModuleScript (`Controllers/Feel`) whose modules
are its children: `Hitstop`, `CameraShake`, `HitFlash`, `ImpactFrame`,
`DamageNumbers`, `HealthBars`, `HitMarkers`, `FeelAudio`, `Settings`. The
design doc names a `src/client/Feel` folder and `FeelService`; this is the
same thing in this repo's layout. What a normal pistol hit does, with the
doc's section in brackets:

| Layer | What happens |
| --- | --- |
| Hit weight [2] | Every hit has a weight (`Guns.weight`, "Gunshot" for the pistol) that looks up one row of numbers. A headshot and a knock-out stack on top; a knock-out is never lighter than a Medium hit |
| Hitstop [3] | The target freezes 2 frames (4 for a headshot, more for a knock-out): its animation pauses and its body shakes, at the joint between the root part and the hips, so the hitbox never moves. The shooter never freezes. Skipped beyond 60 studs |
| Flash [4.1] | The target is white for 2 frames. One Highlight per character, reused |
| Flinch | Starts 2 frames into the `HitFlinch` clip as the freeze ends. A normal gunshot has no knockback; a knock-out shoves 1.5 studs |
| Recoil [5.2] | The camera kicks up 1.2 degrees and comes all the way back in 8 frames. It never moves the aim |
| Hit marker [5.3] | White X for a body hit; gold, larger and with four ticks for a headshot; a bigger one that grows and holds for a knock-out |
| Camera shake [7] | Trauma model: hits add trauma, the shake is trauma squared on smooth noise, and it drains. A pistol hit barely registers by design |
| Impact frame [8] | Only for knock-outs of elites, bosses and players, at most one every 1.5 s: a high-contrast frame, then black silhouettes on white with speed lines, then normal |
| Own hits at once [9] | Your shot leaves on the frame the press is seen. When your tracer meets a target, the freeze, flash, marker and sound play at once as a predicted hit; the number and the health bar wait for the server |
| Health bar [10] | Over the head from the first hit until 4 s after the last. The front drops at once; a white ghost bar stays, holds 30 frames after the last hit, then drains over 20. The bar shakes 3 px (6 px and a white flash for a hit of 15% or more) |
| Damage numbers [11] | Only for the attacker. Pops at 1.4 times its size, drifts up, fades. Hits on one target within 0.3 s roll into one climbing total. A headshot is gold, bigger, with a small star behind |
| Sound [12] | Pitch varies on every play and a rolling combo climbs a semitone per hit. The sounds are placeholders that ship inside Roblox, chosen by name, not by ear; there is no gunshot sound |
| Settings [14] | Screen shake 0 to 100%, flash reduction, reduce motion, damage numbers: `FeelTuning.settings`. No settings screen yet |
| Layer switches [15.4] | `FeelTuning.layers` turns any one layer off for A/B testing |

The camera offset is written after Roblox's camera and `AimController`, and
taken back off just before Roblox's camera runs the next frame. Roblox's
camera starts each frame from the direction left on the camera the frame
before, so without that the shake and recoil would add up and drift the aim.

Not built, because nothing in the game needs them yet: melee (attacker
slowdown, hitstun, step-in), explosions, slow motion, letterbox, the
damage-direction cue and low-health vignette, your own, posse and boss
health bars, the debug panel with time scale and frame step, input
buffering and cancel windows. The rows for those are in `FeelTuning`.
The design's open questions (section 17) are still open.

Test targets (`Services/Npc/TrainingDummies.luau`, a development aid), in
front of the spawn: a Training Dummy with 1,000,000,000 health, which never
goes down; a Straw Bandit with 500, which can be knocked out and comes back
after 3 seconds; and a Bounty Target with 300 and the rank "elite", whose
knock-out shows the impact frame. Set `SPOTS` there to `{}` to take them out.

Aiming is Fortnite style once the pistols are drawn (user, 2026-11-30). With
bare hands the camera is Roblox's normal free camera. With the pistols out the
camera always sits over the right shoulder, the mouse is locked to the centre
and turns the camera, a crosshair is always there, and the character faces where
the camera looks, so the left button fires from the hip at the crosshair.
Sprinting and rolling still face where the character moves, and a slide does
too unless the gun is up. Drawing pulls the camera in to 90% of wherever the
player has scrolled it (`Config.Aim.drawnScale`). Holding the right button is a
light zoom: 75% (`aimScale`), the view narrows, and the crosshair (four short
ticks around a gap) closes its gap from the hip spread to the aimed spread
(`Config.Aim.hipSpread`, `aimSpread`).
The camera scrolls between 4 and 12 studs (set on the server; set only from
the client they didn't hold); there is no first person. Each switch between
our LockCenter and the camera's right-button lock makes Roblox report a false
upward mouse jump; `AimController` (undoLockJump) puts that turn back.
The turning happens in the simulation (`Movement/Facing.luau`) from
`Player:GetCameraState()`, which the server gets with each player's input, so
the server and the predicting client agree. Setting `Humanoid.AutoRotate =
false` inside the simulation is not enough to stop Roblox turning the body
toward the move direction: the value the player's device holds outside the
simulation is applied again every step, on the server too (measured in play:
20 to 34 degrees of turning per step while walking sideways or backward,
which shook the character). `MovementController` (Turning) holds AutoRotate
off from the client, outside the simulation, while `AimLock`, `RollLock` or
`SlideLock` is set, and sets `UserGameSettings.RotationType` to
`CameraRelative` while `AimLock` is set. Walking sideways, diagonally or
backward while facing the camera has its own clips (Side steps, above). The
guns stay level when the camera looks
up or down; that needs aim clips pointing up and down, blended by pitch in
`Animate`. Real shots should raycast from the camera through the screen
centre to find the aim point, then from the muzzle to that point. Numbers are
in `Config.Aim`.

This replaced a V toggle between a hold-to-aim shoulder camera and an anime
action RPG free camera (no aim mode, the character faced where it moved).

Under Server Authority, animation is part of the fixed-step simulation, so
never write joint `Transform`s from a frame event to pose a character (the
first aim did, to bend the waist, and the upper body flickered). Pose through
clips and their weights inside `Movement/Animate`. Also never overwrite
`UserInputService.MouseBehavior` while Roblox's camera has locked the mouse
(it does while the right button is held, and restores the previous value on
release): writing it every frame fought the camera and made aiming stutter.
`AimController` sets `LockCenter` only while the mouse is free.

## UI

The UI kit is `Client/Ui` (not a controller; the Loader skips it):

| Module | What it is |
| --- | --- |
| `Tokens` | every colour, font, size and timing (the design doc's page 9 palette) |
| `Skin` | how each part looks: one row per part, **drawn** in code or an uploaded **image** |
| `Face` | paints one Skin row into a frame; `face:set("lit")` swaps to a state |
| `Icons` | icons by name (drawn shapes, images, or a Brand's initials) |
| `Surfaces` | `slot`, `bar`, `panel`, `button`, `touchButton`, `titleCard`: what screens use |
| `Gallery` | one of everything on one screen, to review the look |

Screens only call `Surfaces`; only `Surfaces` and `Face` read the `Skin`. To
put art in place of a drawn part (a Higgsfield frame, say), upload the PNG
and change that part's row, e.g.

```lua
panel = { image = "rbxassetid://123", slice = Rect.new(24, 24, 104, 104), sliceScale = 0.5 },
```

Nothing else changes. Draw images white where a state should tint them, at
2x the size they show at (`sliceScale = 0.5`). Icons swap the same way in
`Skin.icons` (a Brand's icon is keyed by its name). `art/ui/` holds the
review screenshots, including a test with two rows swapped to images.

Touch devices play in landscape only, either side up (`ScreenOrientation`
in `default.project.json` and `Main.client.luau`). Design and check phone
layouts in landscape.

The fight HUD is the `Hud` controller: the hotbar row along the bottom and
your health bar (top left on phones). Other controllers add their own slot
with `controllers.Hud.slot(id, { name, icon, key, order, action })` from
`start()` and drive it (`setLit`, `setCooldown`, `setName`, `setIcon`,
`setRarity`): PISTOLS (LoadoutController), the Brand (BrandController),
DASH (Hud itself). Phone buttons are `Surfaces.touchButton`
(MovementController).

### Placeholder screens (build the backends first)

Every UI surface the design document names has a plain stand-in screen, so a
backend can be built and tried before the real UI is drawn (user,
2026-12-03: "dont try to make it look good ... add them so i can build the
backends"). The look is throwaway; the wiring is what stays.

- `Shared/Screens` lists all 95 surfaces as data, one file per part:
  - `Hud`: 18 bits around the edges.
  - `Satchel`: 8 tabs. Inventory is the working InventoryController screen.
  - `Town`: 41 screens opened from the world.
  - `Popups`: 14.
  - `Moments`: 6 title cards.
  - `World`: 8 labels over heads.

  Each entry is a Spec. It holds what the surface shows (`blocks`), what its buttons ask for (`actions`, each an
  **intent** such as `Gunsmith.Buy` with typed args), how it opens, the design
  doc page, and `sample` data. The sample is shown until a backend sends real data,
  and it is also the shape that data must have.
- `ScreenController` (client) draws any Spec. It owns the Satchel hub (Tab,
  the gamepad's View button, a SATCHEL button on phones; K, J, M jump to
  Skills, Journal, Map). Rules from p9:
  - One screen at a time; popups sit above screens.
  - HUD bits show once the server sends their data. In Studio every bit starts
    with its sample, titled "(sample)", so they show before their backends exist.
  - Toasts show two at a time, and title cards queue.
- `UiBridge` (server, `Services/Core`) is the one door: every button arrives
  as `UiIntents (requestId, intent, payload)`, is checked against the Spec by
  `Screens.clean` (declared args only, each of its type), and goes to the
  handler a backend registered. The answer comes back on `UiPush`.

A backend needs nothing else:

```lua
-- in a service's init or start
UiBridge.on("Gunsmith.Buy", function(player, payload) -- payload = { item = "..." }
	if not canAfford(player, payload.item) then
		return false, "Not enough money." -- shown under the buttons
	end
	...
	UiBridge.set(player, "Money", { dollars = 1100, eagles = 85 }) -- a HUD bit
	UiBridge.toast(player, "Bought a Peacekeeper", "good")
	return true
end)
UiBridge.open(player, "Gunsmith", data) -- e.g. from the counter's ProximityPrompt
UiBridge.moment(player, "LEVEL UP", "Level 13")
```

- A button with no handler answers "No backend yet for X". In Studio the
  server output prints it too, so it doubles as the to-do list.
- Satchel tabs send `<Tab>.Open` when opened; answer with `UiBridge.set`.
- Popups carry a `token` so a "yes" can't be replayed for something else.
- World labels need no remote: tag a part or model `WorldLabel`, set its
  attribute `Label` (e.g. `"EnemyLabel"`) and one attribute per field.
- A button marked `Make.here` is handled on the client with
  `ScreenController.handle(intent, fn)`. Compass and tracked quest already
  open the Map and Journal tabs.

In Studio (or as the game's owner) **F6** lists every surface: a click
shows it with its sample data, and each placeholder's first line says how
it opens and which doc page asks for it. `dev/Tests/Cases/Screens_Test`
checks the list hangs together: every button's args can be filled, ids
are unique, and lists have rows.

Already built, so not placeholders:
- health, the hotbar and the Brand button
- touch buttons, the crosshair, boss bars, damage numbers and enemy health bars
- the inventory screen
- the trade stations' screens (StationScreens, through `ScreenController.claimScreen`)

To add a surface, add a Spec to the right part with `Make.screen{...}` (or
`hud`, `tab`, `popup`, `moment`, `world`) and run the test. A real
screen can later replace a placeholder and keep the same intents: a
controller calls `ScreenController.claimScreen(id, { root, show, hide })`
and draws it; `ScreenController.dismiss(id)` closes it as the X would.

## Saves

`Saves` (service) and `Cloud/PlayerStore` are the diagram's "Saves" and
"Player saves" boxes. One DataStore key per player (`PlayerSaves_v1`,
`player_<UserId>`) holds `{ data, lock = { job, at }, saved }`, and every
read or write is a single `UpdateAsync`, so the lock check and the write
can't be split:

- **Join:** take the lock unless another server holds a fresh one. If it does
  (the player just came from there), retry every 6 s; that server lets go as
  its last save lands, and a crashed server's lock goes stale after
  `LOCK_SECONDS` (150). A player who can't be loaded is kicked, never handed
  an empty save that would overwrite theirs.
- **Play:** an autosave every 60 s refreshes the lock.
- **Leave:** `onReleasing` listeners run, then a last save releases the lock.
  A rejoin to the same server waits for that save first.
- **Shutdown:** `BindToClose` saves everyone (up to 25 s).
- **Lost lock:** if another server has taken the key, this one stops writing
  and kicks the player, so two copies never merge (no dupes).

A save is `{ version, <section>, ... }`. A service owns a section:
`Saves.section("inventory", makeDefault)` in `init`, then edits
`Saves.get(player).inventory` directly and calls `Saves.dirty(player)`.
`Saves.onLoaded(fn)` runs once the save is in. Bump `VERSION` and add
`MIGRATIONS[n]` when a save's shape changes. Saves from a newer game version
are refused, never downgraded.

In Studio without "Enable Studio Access to API Services", Saves runs
**offline**: everyone starts fresh, nothing is written, one warning in Output.

## Experience and levels

Built 2026-12-06 (design p4). Not played yet.

| Piece | Where | What it does |
| --- | --- | --- |
| Numbers | `Shared/Tables/Experience` | the curve (level 1 takes 40 kills, each level 12 more; a kill is worth 10 + 3 x its level), the level gap, creature tiers, and quests, events, discoveries and mining priced in kills |
| Rules | `Shared/Progression/Levels` | plain functions: XP for a kill or a source, XP through the levels into Renown, repairing a save |
| Renown rewards | `Shared/Tables/Renown` | titles and cosmetics by Renown level; data only, placeholder names |
| Experience | `Server/Services/Progression/Experience` | the save section `progression`, the Player attribute `Level`, the HUD bit `Level`, the LEVEL UP and RENOWN title cards |
| Kill credit | `Server/Services/Core/Entities` | every player who hurt a creature since it last healed gets its kill; `onKilled` tells listeners |

Rules it keeps:

- **Kills.** Each credited player gets the creature's tier (NpcTypes `reward`:
  grind 1 kill, elite 4, miniboss 15, boss 40) at its level, counted as at
  most 5 levels above yours: full up to 4 levels below you, a quarter at 5
  to 7, nothing at 8 or more. Credit survives a new phase of the same fight
  (`Entities.restore(record, true)`); a full heal starts it over. Practice
  targets (`reward = "none"`) and records with no type pay nothing; players
  aren't records yet, and when they are they get no type, so a player kill
  never pays XP.
- **Everything else** is priced at the player's own level.
- **Past 30** the level stays 30 and the bar fills Renown levels (360 kills'
  worth each, about an hour).
- **Creatures** pass `type` (their NpcTypes key) and `maxHealth` to
  `Entities.add`; the row gives name, level and rank unless overridden. One
  with phases passes `finalDeath`: the Judge's first half ends at zero health
  but only the hall's is the kill. A creature that heals while hidden calls
  `Entities.heal` (keeps it out of reach), not `restore`.

For other services:

```lua
services.Experience.award(player, "discovery")  -- a key of Tables/Experience.sources: XP granted, or nil, "not loaded"
local stop = services.Entities.onKilled(function(kill)
	-- kill = { type, name, level, rank, reward, position, killers = { Player } }
end)
```

**Testing.** `dev/Tests/Cases/Experience_Test` (the curve against the design's
pacing, the gap, the prices, Renown, repair) and `EntitiesKills_Test` (who
gets a kill). Cases that need no running game also run outside Studio with
Lune: `lune run tools/tests/run_case.luau Experience_Test` from the repo
root. Both runners share the assertions in `dev/Tests/Expect`. Lune 0.10.5
mirrors `CFrame.lookAt` (and `lookAlong`, two-point `CFrame.new`) off the
axes, so the Lune runner hands modules `tools/tests/RobloxCFrame`, which
builds them as Roblox does; a probe that loads game modules its own way
should use it too (`CFrameLookAt_Test` guards it).

**Not built yet:**

- [ ] XP boosts (the 2x XP pass, the XP Tonic)
- [ ] Handing out Renown rewards, once titles and cosmetics exist
- [ ] The daily job's three-a-day and the dungeon's once-a-day limits (those systems)

## Skill trees

Built 2026-12-06 from the page "Skill Trees V1", which the user agreed. Backend only: the Skills tab and the skill bar are on hold. Not played yet.

| Piece | Where | What it does |
| --- | --- | --- |
| Trees | `Shared/Tables/SkillTrees` | **Combat:** Gunslinger, Desperado and Frontier, from design p4: tiers, the skill above, ultimates cost 3. **Body:** 7 stats and 5 augments. **Mining**, plus the trades **Gunsmithing**, **Leatherworking** and **Apothecary**. Also the levels the loadout slots open at |
| Rules | `Shared/Progression/SkillRules` | Points, gates, buying and undo, slots, respec and save repair, as plain functions (tests: `SkillRules_Test`) |
| Skills | `Server/Services/Progression/Skills` | The save section `skills`, the Skills tab's intents, the Player attribute `Augments`, and hooks for the systems the skills change |
| Professions | `Shared/Tables/Professions`, `Shared/Progression/ProfessionLevels`, `Server/Services/Progression/Professions` | Mining and the three trades, levels 1 to 20 from their own XP, in the save section `professions` (tests: `ProfessionLevels_Test`). Mining pays the XP on each ore's row. Stations are parts or models tagged `ClaimBoard`, `GunsmithBench`, `TailorTable` or `DoctorCounter`; the HUD bit `Working` (badge: name, level, XP) names the profession being worked |
| Stations | `Server/Services/World/Stations`, `Shared/Screens/TradeLayouts`, `Client/Controllers/StationScreens` | Built 2026-12-07 from the approved "Trade Screens Mock" (code only, not played). At start it places a claim board out front of each carved cave mouth and the gunsmith's bench beside the gunsmith (part-built placeholders), each with a prompt (G, or D-pad right). The prompt opens the station's screen: Mining's tree as a mine shaft, the bench's Work and Skills tabs with Gunsmithing's tree as a blueprint. Tap a skill to read it, hold to learn it. Visits work like Vendors' counters. A profession level up shows the "MINING 8" card (Skills). The HUD's level badge swaps to the profession being worked (Hud Vitals) until a gun is drawn or the player is hit (tests: `TradeLayouts_Test`) |

Rules it keeps:

- **Points.**
  - One a player level from level 2, plus 3 story milestones (`SkillTrees.MILESTONES`; any other id is refused), gives 32 at level 30. Combat and Body share this pool.
  - Mining and each trade get points from their own level (one a level from level 2), spent **only at their station** (within 12 studs of a tagged station in Workspace); a respec refunds anywhere. An old single Crafting entry is dropped (no one could level it). Leatherworking and Apothecary points wait for their stations.
- **Gates.**
  - A combat tier needs points in the branch's lower tiers plus a level, and every skill needs the one above it.
  - A Body augment needs its stat ranks plus a level. Profession nodes need the profession's level.
- **Undo.** A rank can be taken back only within 60 seconds of buying it (timed on the server), only until its tree's screen opens again, and only if no other skill needs it. Anything older needs a respec.
- **Respec.**
  - Refunds one whole tree and empties the slots that held its nodes.
  - The first respec is free. Later ones each spend a respec token, which the Robux product will grant; it isn't on sale yet.
- **Loadout.**
  - Slots open at levels 1, 1, 5 and 10; the Robux pass adds a fifth.
  - A slot holds an owned active skill, augment or ultimate, with one ultimate at a time.
  - Only open slots count, so a skill left in slot 5 after the pass lapses does nothing.
- **Repair.** On load, a tree that no longer fits its gates is refunded for free, and so is every tree of a pool spent past its points (after a retune). A warning names each fix.

For other services:

```lua
services.Skills.statBonus(player, "maxHealth")   -- summed effects of owned stats and passives
services.Skills.slotted(player, "augment")       -- or read the Player attribute Augments ("DoubleJump,FlashStep")
services.Skills.onChanged(function(player) end)  -- the build or the open slots changed
services.Skills.grantMilestone(player, "act1_end")
services.Skills.grantRespecToken(player)          -- from the respec product's receipt
services.Professions.award(player, "mining", 20)  -- levels gained, or nil, "not loaded"
services.Professions.level(player, "mining")
services.Professions.atStation(player, "gunsmithing") -- within reach of a tagged bench
services.Professions.markWorking(player, "mining")    -- the HUD badge swaps (HUD bit Working)
services.Skills.stationView(player, "gunsmithing")    -- free points and { skill, rank, problem } rows
services.Skills.treeOpened(player, "gunsmithing")     -- a screen showing the tree opened; ends its undo window
services.Professions.badge(player, "mining")          -- { trade, name, level, xp, xpMax } for the HUD badge
services.Stations.open(player, station)               -- a tagged station's screen, if the player is at it
```

**Not built yet:**
- [ ] Body stats in movement, health and aim, plus +2 max health a level
- [ ] The augments: Double Jump, Double Roll and Steady Aim; Flash Step and Ground Slam after their art
- [ ] Mining tree effects in Mining; the trades' XP and effects once crafting exists
- [ ] The stations' art; the tailor's table and doctor's counter; the bench's Work tab (crafting)
- [ ] Combat skill effects and the skill bar's activation (the design names them; their numbers are still to design)
- [x] The respec product and the fifth-slot pass, through Services/Economy/Purchases (ids still 0 until the game's owner creates them)
- [ ] The Skills tab and the skill bar (UI on hold)

## Inventory and gear

Built 2026-12-01 (user: our own inventory, not Roblox's backpack; gear slots
for hat, shirt, pants, boots etc.; a set bag size). Not played yet.

| Piece | Where | What it does |
| --- | --- | --- |
| Items | `Shared/Tables/Items` | one row per kind of item: kind (Gun, Gear, Cosmetic, Material, Tool), slot, rarity, stack, level, stats, space (bags), starter. Rows are placeholders |
| Slots | `Shared/Inventory/Slots` | Hat, Top, Pants, Boots, Bag, Charm (gear), Sidearm, LongGun (level 15), Blade, Throwable (weapons). Which slots take looks |
| Storage | `Shared/Tables/Storage` | bag and Vault sizes, the Vault pass and product ids |
| Model | `Shared/Inventory/Model` | every rule, as plain functions over the saved data (tests: `dev/Tests/Cases`) |
| Snapshot | `Shared/Inventory/Snapshot` | the client's copy as changes: `diff` on the server, `apply` on the client |
| Inventory | `Server/Services/Trading/Inventory` | owns the data, answers requests, sends a snapshot then patches, wears the gear, logs owners |
| TradeLog | `Server/Services/Trading/TradeLog` | every item in or out, by serial (in memory for now) |
| InventoryController | `Client/Controllers/InventoryController` | the latest snapshot, `request(op, args, done)`, error words; turns off Roblox's backpack |
| Satchel | `InventoryController/Satchel` | a plain working screen on **Tab** (look comes later) |

Rules the Model keeps:

- **Serials.** Every record has its own serial (a GUID); stackable materials
  share one record per stack. Serials survive overflow and trades.
- **Room** (user, 2026-12-06: play grows what you carry, Robux grows what
  you keep). **The bag** holds 30 (`Storage.BAG_BASE`) plus the `space` of
  the bag worn in the Bag slot (Possibles Bag +6, Haversack +12, Tooled
  Leather Satchel +20: crafted or bought with dollars); clothes add none.
  Worn items don't count. A grant that doesn't fit waits in **overflow** and
  moves in when room opens. Nothing is ever lost to a full bag.
- **The Vault** is Robux only: the Vault Unlock pass opens 20 slots, each
  Vault Expansion adds 10, five at most. Items always come back out, even
  without the pass. Vaulted items can't be worn, sold, dropped, traded or
  used up.
- **The lock** is free: a locked item can't be sold, dropped, traded or used
  up (quests, crafting), and new loot never tops up a locked stack. The lock
  stays through wearing, the Vault and overflow. Locked items don't show in a
  counter's sell list (`Inventory.bag` lists only what may leave).
- **Wearing** swaps with whatever was in the slot, so it works with a full
  bag. Item level and slot level are both checked (Player attribute `Level`,
  set by Experience). Taking off needs a free slot. A smaller bag (or none)
  sends what no longer fits to overflow, last items first, serials kept; a
  worn bag comes off even when the bag is full. Owning the Vault pass is
  kept per session (Roblox knows), never saved.
- **Looks.** A Cosmetic goes on as the slot's look, over the gear. Looks
  never give stats.
- **All or nothing.** Every change checks before it writes; a refused change
  leaves the data untouched and returns an error code the client puts into
  words.
- **Repair on load** fixes broken saves without deleting anything owned:
  bad places go back to the bag, oversized stacks spill to overflow, items
  whose key left `Items` stay in the bag until a migration handles them.

For other services (all return `nil`/`false, "not loaded"` until the save is in):

```lua
services.Inventory.grant(player, "SilverOre", 5, "mining")  -- { placed, overflowed, ids }
services.Inventory.take(player, "SilverOre", 3, "craft")    -- bag only, never locked; all or nothing
services.Inventory.countOf(player, key)                     -- anywhere: bag, worn, Vault
services.Inventory.bagCount(player, key)                    -- what take can take
services.Inventory.roomFor(player, key)                     -- how many fit, none to overflow
services.Inventory.bag(player)                              -- { { serial, key, count } } copies
services.Inventory.bagRecord(player, serial)                -- { key, count }? one bag record
services.Inventory.removeFromBag(player, serial, "sold")    -- whole bag record, gone for good
services.Inventory.worn(player, "Sidearm")                  -- item key or nil
services.Inventory.stats(player)                            -- { maxHealth, armor }
services.Inventory.detach(player, serial, "trade") / attach(player, record, "trade")
services.Inventory.onChanged(fn)
-- The Vault's Robux items, called by Services/Economy/Purchases:
services.Inventory.setVaultUnlocked(player, owned)          -- on join and on purchase
services.Inventory.canExpandVault(player)                   -- gate the product prompt
services.Inventory.expandVault(player)                      -- one receipt; "maxed" at five
```

**To the client:** one whole snapshot, then only patches of what changed
(a loot drop topping up a stack sends that one record). A client that
misses one asks with the `resync` request and gets a whole snapshot.

On the character: `Humanoid.MaxHealth` = 100 + gear `maxHealth` (health
keeps its share when gear changes, so swapping can't heal), the `Armor`
attribute = gear armor, and Player attributes `Sidearm`, `LongGun`, `Blade`
and `Throwable` = the worn item's gun or item key.

New players get every `starter` item once, worn if its slot is free (today:
Peacekeeper, Drifter's Hat, Work Shirt, Denim Trousers, Riding Boots).

**Testing.** In Studio's Play, press Tab. In Studio only, **TEST ITEMS**
grants a few placeholder items. The Trail Duster and Lucky Horseshoe need
levels 5 and 10, so set the Player's `Level` attribute to try them. Model
and lock tests: once Rojo is restarted, `ServerStorage.UnitTest` holds them.
In Play (Server): `require(game.ServerStorage.UnitTest.RunUnitTest)()`.
38 cases pass (run 2026-12-01 in Edit through a loader).

**Not built yet:**

- [x] DamageChain armor step reading the `Armor` attribute (see "Armor and
      status effects")
- [x] WeaponService firing the worn Sidearm and LongGun (T15, see "Shots and hits")
- [x] Gear and looks shown on the avatar: hats and boots (see "Worn gear")
- [ ] Looks for tops and pants (Work Shirt, Denim Trousers, Trail Duster)
- [ ] Trades and auctions through `detach`/`attach`
- [ ] TradeLog written somewhere that outlives the server
- [x] Bags on sale at the General Store
- [ ] Bags as Leatherworking recipes (needs a crafting runtime)
- [x] The passes and receipts service calls `setVaultUnlocked` and `expandVault`
      (see "Robux passes and products"; ids in `Tables/Purchases` once created)
- [ ] Vault, lock and Bag-slot buttons on the Satchel screen (UI hold)
- [ ] The real Satchel screen (tabs, item cards, avatar view), drawn with the
      UI kit

## Money and vendors

Built 2026-12-06 (feature F08, the backend; prompts and real screens come
later). Not played yet.

| Piece | Where | What it does |
| --- | --- | --- |
| Money | `Shared/Tables/Money` | starting purse ($50), the purse's bound, dollars per kill by level and rank |
| Vendors | `Shared/Tables/Vendors` | each counter's screen, stock, prices, level gates and buy-back prices |
| Economy | `Shared/Economy` (`Purse`, `Income`, `Vendor`) | the rules as plain functions (tests: `dev/Tests/Cases/Economy_Test`) |
| Wallet | `Server/Services/Economy/Wallet` | the saved Dollars (section `wallet`), the HUD's Money bit, pay and charge |
| Vendors | `Server/Services/Economy/Vendors` | the UiBridge handlers for the five counters |
| Stables | `Server/Services/Mounts/Stables` | horses a player owns (section `stable`, six stalls) |

- **Counters:** General Store (tools and bags; buys back tools, bags and gear at about a
  quarter), Gunsmith (guns; long guns at level 15), Tailor and Hatter (plain
  gear), Stables (horses by coat), Assay Office (ore). Eagle goods come with
  the Eagles feature. A test checks no counter pays more for anything than
  another sells it for. The level to buy is the highest of the row's, the
  item's and its slot's (long guns wait for the level-15 slot).
- **At the counter only:** `Vendors.open(player, vendorId)` (from the
  counter's prompt) shows its screen with live data and lets that player
  trade there while within 24 studs. Each button goes to the counter the
  player has open on its screen, so a second Gunsmith or Stables is only a
  row in `Tables.Vendors`. Trades are at most four a second, and
  each checks, charges and delivers without yielding, so a double-sent Buy
  can't spend twice. A purchase that wouldn't fit the bag is refused rather
  than sent to overflow.
- **Kills pay** `(2 + level / 2) x worth` dollars to every player credited
  with the kill (`Entities.onKilled`), where worth is the creature's reward
  tier in `Tables.Experience` (grind 1, elite 4, miniboss 15, boss 40), the
  same worth its XP uses. Practice targets and players pay nothing.

```lua
services.Wallet.balance(player)                  -- number? (nil until the save is in)
services.Wallet.pay(player, 40, "bounty")        -- ok, error?  ("purse full")
services.Wallet.charge(player, 120, "respec")    -- ok, error?  ("not enough"), all or nothing
services.Wallet.onChanged(fn(player, dollars, delta, why))
services.Vendors.open(player, "GeneralStore")
```

Prices are first guesses (preview with a level slider:
https://claude.ai/artifact/FnEyPjJNfajbSyPckEZnEn).

## Robux passes and products

One service, `Server/Services/Economy/Purchases`, for every game pass and
developer product in `Shared/Tables/Purchases` (details in its header):

| Key | Kind | What it does |
| --- | --- | --- |
| VaultUnlock | pass | opens the Vault with 20 slots (Inventory) |
| FifthSlot | pass | a fifth loadout slot (Skills) |
| VaultExpansion | product | +10 Vault slots, five at most (Inventory) |
| Respec | product | one respec token (Skills) |

- **Ids** are the game owner's: each pass and product is created on Roblox
  with its price, and its id goes in the table. An id of 0 is never offered
  or granted. Prices are Roblox's, never in code.
- **Passes:** once the save is in, the last answer that worked (save section
  `purchases`) applies, then Roblox's answer wins; a failed check is retried
  every 30 s, up to 10 times. A pass bought in game applies at once.
- **Products** go through one `ProcessReceipt`. A receipt is granted and
  recorded in the player's save in one step that can't yield
  (`Shared/Economy/Receipts`), then `Saves.saveNow` writes it; only then is
  Roblox told PurchaseGranted. Rejoins, shutdowns and two servers can't
  grant twice; a crash before the write loses the grant and its record
  together, so Roblox asks again. A refusal for good (the Vault is already
  as big as it gets) is recorded and warned as "PAID BUT NOT GRANTED"; a
  product isn't offered again while its prompt is open or its receipt is on
  the way, so that should never happen.
- **Prompts:** `Purchases.prompt(player, "pass" | "product", key)` checks
  it may be offered, then shows Roblox's prompt. The Store tab's
  `Store.BuyPass` intent uses it; product buttons on later screens call it
  from their own intents.

```lua
services.Purchases.owns(player, "VaultUnlock")              -- this session's answer
services.Purchases.prompt(player, "product", "VaultExpansion") -- ok, error?
```

## Loot drops

Creatures drop items by the user's design (2026-12-06). Each creature's
table is its row in `Shared/Tables/Drops.luau`; the rules are
`Shared/Loot.luau`; the server's `Economy/Loot` service pays them out from
`Entities.onKilled`.

- **Who gets loot:** Realm of the Mad God's damage share. A player must
  have dealt at least their creature's reward-tier share of the fight's
  health (every phase's, and a boss's growth with the group; `Drops.SHARE`:
  10% for grind mobs, 3% for elites, minibosses and bosses). XP and Dollars
  still pay any hit.
- **Personal rolls:** every eligible player rolls the whole table for
  themselves; each entry rolls on its own, so a kill can drop several
  things or nothing. Grind mobs drop the design's materials and rarely a
  Rare or Epic; minibosses and bosses drop materials for sure plus a few
  pieces of gear, none certain.
- **Bad-luck protection** on miniboss and boss gear (`pity`): each miss
  raises that item's chance by `Drops.PITY` (a tenth) of its own chance
  until it drops, then it resets. Saved per player (section `loot`).
- **Into the bag:** `Inventory.grant`; a full bag keeps drops in overflow,
  topping up a waiting stack from the same source first. Overflow is capped
  (`Model.OVERFLOW_MOST` entries, a bound on the save's size); a drop
  refused past it counts as a miss for bad-luck protection.
- Nothing shows in the world yet (a drop visual waits for the UI style).
  Tests: `Loot_Test`.

## Quests

Built 2026-12-06 to the user's checklist design. Not played yet.

A quest is a **checklist checked live** against what is true for the player
right now, never a saved progress bar. The save (section `quests`) keeps only
what is taken (with the kill tally at that moment), what is done (how many
times, when last) and what is tracked (at most 3, newest on the HUD).

| Piece | Where | What it does |
| --- | --- | --- |
| Conditions | `Shared/Quests/Conditions` | the one vocabulary: `item`, `level`, `quest`, `kills`, `fact`, `horses`, `any`, `never` |
| Quests | `Shared/Tables/Quests` | every quest as data: requires, checklist, repeats, rewards |
| Facts | `Shared/Tables/Facts` | every story fact, declared once |
| Model | `Shared/Quests/Model` | the rules (tests: `dev/Tests/Cases/Quests_Test`) |
| Quests | `Server/Services/Quests/Quests` | taking, hand-in, rewards, the tracker and Journal |
| KillTallies | `Server/Services/Quests/KillTallies` | kills by creature per player (section `tallies`), loot's damage share |
| StoryFacts | `Server/Services/Quests/StoryFacts` | story facts per player (section `facts`) |

```lua
WolfHunt = {
	name = "Wolves in the Timber", kind = "Side",
	giver = "trapper", turnIn = "trapper", turnInText = "Tell the trapper",
	requires = { C.level(8), C.quest("CoyoteHides") }, tease = true, -- locked until both hold
	checklist = { C.kills({ "Wolf" }, 6), C.item("WolfPelt", 3, true) }, -- true: handed over
	repeats = "weekly", -- nil (once), "always", "daily", "weekly", { cooldown = s }; times = cap
	rewards = { xp = "sideQuest", dollars = 60 },
},
```

- **Kills** count from the tally when the quest was taken, for players who
  dealt loot's damage share, so tags in a crowd don't count.
- **Items** count the bag only (worn gear can't be handed over).
- **Hand-in** (`Quests.turnIn(player, npc)`; `Quests.offers(player, npc)`
  lists what a townsperson offers, both for the coming dialogue) re-checks,
  makes sure reward items fit, takes the items, records it done and pays XP,
  dollars, items and story facts in one step that can't yield: paid once. A
  quest with no `turnIn` completes the moment its checklist holds; `autoStart`
  ones take themselves (the story's opening).
- **One re-check per player per frame** after anything the checklist reads
  changes; the HUD's tracked quest and the Journal are sent only when they
  change.
- **Repeats** turn over at 08:00 UTC (decision D08), weeks on Monday.
- **Quests_Test** fails on an unknown item, creature, quest, townsperson, XP
  source or fact, quests that require each other, a fact nobody sets, and a
  repeatable quest paying more than buying its inputs costs.
- **Missions** (instanced story chapters) aren't here: the Missions place will
  set a story fact when one is finished.

## Worn gear

Players keep their own Roblox avatar and the game puts its gear on top
(user, 2026-12-01). Gear is rigid MeshParts welded to body parts, like the
Blox Fruits kind of RPG, not layered clothing.

- **Meshes:** `tools/gear/gear.py` (Blender, headless) builds the cowboy hat
  and band, the boots (vamp, sole and heel, shaft, trim with pull tabs,
  spur), the gun belt with its buckle, and the two thigh
  holsters. `export` writes `art/gear/Gear.glb` and the generated
  `Shared/Tables/GearMesh.luau`. The glb is Model asset 114392101257288
  (`Tables/GearArt`; v1 72903704277760, v2 88459146696601), which
  ArtService loads into `ReplicatedStorage.Art.gear`.
- **Matte:** every piece is fully rough. The glb material has a clear base
  colour image (alpha 0) and a roughness 1 / metal 0 map, so Roblox gives
  each MeshPart a SurfaceAppearance in Overlay mode and the part's own
  `Color` still colours it (user, 2026-12-01: "make the boots, cowboy hat,
  and holsters matte"). Dress keeps that SurfaceAppearance. The material's
  Alpha must stay unlinked: a linked Alpha exports as BLEND, which Roblox
  imports as AlphaMode Transparency, and every piece turns invisible (v2).
- **Holsters (v2):** a slim flat sleeve on the front of each thigh near its
  outer edge, welded to the UpperLeg so it hugs the leg, canted 22 degrees,
  with a back panel folding over the belt (user: "more subtle", "should HUG
  the body", from a photo of a western holster). Only the revolver's handle
  stands out of the top (`GunProp.buildHandle`: grip, hammer, top of the
  frame); there is no barrel inside to clip through (user's idea). When the
  real pistol and revolver models are made, split each into barrel and
  handle and use the handle piece there. The draw and holster clips still
  reach for the old spot at the waist, so the pistol jumps between holster
  and hand; the user said that can be fixed later.
- **Fitting any avatar:** each piece is built on one body part of a
  standard R15 body. `Shared/Avatar/Dress` scales it to the avatar's own part:
  the hat by the head's width, boots to each foot and lower leg, the belt to
  the LowerTorso (width and depth, height the mean of the two, so a tall
  bundle torso doesn't make a thick belt). The holsters aren't scaled (the
  pistol isn't); they sit on each UpperLeg's own front-outer edge.
- **What shows:** an item with `look` (Tables.Items) points at a row in
  `Tables/Looks`: the pieces and their colours, and which of the avatar's
  own accessories to hide while it is worn (a hat hides hats and hair, boots
  hide shoes). One mesh, many items: Drifter's Hat and Black Stetson share
  it in different colours.
- **Who dresses:** the `Wardrobe` service (server) calls `Dress.wear` with
  `Inventory.appearance(player)` (a cosmetic over the gear in its slot) after
  the avatar's appearance loads, after every inventory change, and again if
  a body part is swapped. Gunslinger NPCs wear a hat and boots too. The gun
  belt and holsters still come with the sidearm (GunProp), now as meshes,
  with the old blocks only until the art has loaded.
- **New gear:** add the pieces to `gear.py` (in the frame of the body part
  they ride on), export, upload the glb as a new version or asset, change
  the id in `GearArt`, add a `Looks` row, and set `look` on the item.

Checked in Studio Edit (2026-12-01) on three bodies: the standard rig, the
owner's avatar (a 0.8-stud-tall bundle foot, a taller waist) and a slim
scaled rig. Every piece lands on its part, the belt and boots follow each
size, and a test hat on HatAttachment was hidden. Not yet seen in Play.

## Device quality tier

Each device runs at a quality tier, `low`, `medium` or `high`
(`Shared/Util/Quality.luau`, the one place systems read it). The client's
`DeviceMemory` picks the starting tier, which is also its ceiling: computers
high; phones, tablets and consoles medium; a graphics level the player set by
hand in Roblox's menu caps it, and it follows the slider. After a minute's
grace it checks memory every 5 seconds: over the tier's limit for 30 seconds,
one tier down; with plenty of room for 30 seconds, one back up, never past
the ceiling (`Quality.LIMITS` by kind of device, first guesses). Each step is
logged. Systems keep their own numbers per tier and read them with
`Quality.at({ low, medium, high })`: creature posing distances
(`RenderLod.DISTANCES`) and the townsfolk piece distance (`NpcLod.FAR`).
These cut drawing and posing work; memory itself is freed by Roblox's
streaming, which streams far parts out when a device runs low. Particles
already thin out with Roblox's graphics level. A player-facing setting waits
for the Settings screen. Test: `Quality_Test`.

## Townsfolk

Town NPCs are R6 bodies built on the server by `Shared/Avatar/NpcBody`
(drawn Shirt and Pants, a face, a few welded 3D pieces: hats, hair, gear) and
placed by `Server/Services/Npc/Townsfolk`; each model carries the tag
`TownNpc.TAG` and streams in whole. Each device hides a townsperson's 3D
pieces (marked `TownNpc.PIECE` by NpcBody) and their shadows past
`NpcLod.far()` studs from its camera (by quality tier) and brings them back
within `far - BAND`, checked every `NpcLod.TICK` seconds (client
`TownsfolkLod`).
Test: `NpcLod_Test`.

## Horses and caravans

Added 2026-12-01 (user: "a wild west caravan cart ... a horse that will look
kinda realistic, and will be able to be mounted by NPC's players, and ...
another asset to strap them to the caravan so they can pull it. the caravan
will be pulled by 2 horses"). Not played yet.

**Art** (tools/caravan, Blender 5.2 headless; ids in Shared/Tables/MountArt):

- `horse.py` builds three Model assets that share the horse's standing pose:
  `Horse` (skinned `Body` and `Hair` on one 25-bone armature, hooves, eyes),
  `Saddle` (blanket, western saddle, fenders and stirrups, bridle) and
  `Harness` (collar, hames, back pad and belly band, breeching, blinker
  bridle). It also writes Tables/HorseMesh (joints, bones, which bone each
  piece rides, the seat, the hame rings and bit rings).
- `wagon.py` builds `Caravan`: a Conestoga-style covered wagon (blue bed,
  red running gear, canvas on bows, bench, barrel, toolbox) and the wagon
  end of the hitch: the front gear with its tongue, the doubletree, one
  singletree (cloned per horse) and the neck yoke; plus spoked wheels and
  tires. It writes Tables/CaravanMesh (frames, axle and hitch points, where
  the team stands).
- Run either with `blender.exe --background --factory-startup --python
  tools/caravan/<script>.py -- <out> [render] [export]`; `wagon.py ... render
  team` also hitches two exported horses for a check render. Upload the glb
  as a Model asset and change the id in MountArt. A piece must never share a
  bone's name (the importer then moves the bone onto the piece).

**A horse** (Shared/Mounts/Horse) is a server hull (`HumanoidRootPart`, a box
round the barrel, legless Humanoid with WalkSpeed 0), a hidden `Saddle` Seat
and a `StridePush` LinearVelocity. Everything that moves a horse goes through
`Horse.steer` (forward only, turn rate falls with speed, checks to a walk to
come round), then writes the hull's turn and the push's velocity:

- a player: `Ride` prompt (G, d-pad down), jump to get off. While seated
  on a saddle the movement simulation runs `Movement/Ride` instead of the
  on-foot moves (no Facing, dash, roll, slide or Brand: they would turn or
  push the horse), so the horse is predicted on the rider's device. Walk /
  trot by stick, gallop on Sprint (Left Shift) while stamina lasts
  (RideStamina / RideWinded on the rider). Pistols still draw, aim and fire.
- an NPC: `Horses.mount(record, humanoid)`, then `Horses.drive(record,
  goal, gait)` from its brain.
- nobody: wanders round its home at a walk and grazes in between.

A rider's character carries `Riding` (the horse's name); Animate plays the
`ride` slot (RideSit) for it and the chair `sit` for any other seat.

**The caravan** (Server Mounts/Caravans, Shared/Mounts/Caravan) moves
kinematically: the team walks the route, the kingpin is dragged behind it at
the tongue's length and the rear axle behind that at the wheelbase, so the
wagon tracks inside its team on a bend. The wagon hull, the gear and both
hitched horses are anchored and placed each Heartbeat; the devices ease
toward them. `Horses.hitch` turns a horse into a draft horse (anchored,
Tack = harness, no prompt); `Caravans.hitch/unhitch` pair a team with a
wagon. CaravanRenderer draws the traces (hames to singletree hooks) and the
reins (bits to the driver's hands), and poses the hitched team with the
wagon (HorseRenderer.update).

**Test setup**: three saddled horses at a hitching rail 24 studs right of
the spawn; a freight wagon with a teamster driving a long oval behind the
spawn, halting at the top of each bend,
and an outrider on a grey escorting it.

**Not built yet**: a player driving the wagon (the bench is the teamster's),
passengers, robbing (Caravans and holdups in the design), horse health,
calling a horse, shooting a horse out from under a rider.

## Animations

The Western clips are written as code in `tools/animations/make_clips.py`
(R15 poses per keyframe). Run it from the repo root:

```
python -I tools/animations/make_clips.py
```

Checking how clips hand over: `dev/Animations/TransitionAudit.luau` (synced
to `ServerStorage.DevAnimations.TransitionAudit`; a dev tool, never run by
the game) drives the real `Animate` against a real rig in Edit mode through
scripted scenarios (walk, sprint, strafe, aim, fire, slide, reload, jump,
roll, crouch) and reports any joint that turns more than 22 degrees in one
step, any looped clip that keeps being restarted, and how far the muzzle
strays from straight ahead while aiming. Its header says how to run it. It
does not model the camera, physics or the network, so it finds clips that
pop or fight, not shaking that comes from turning or prediction. What it
found on 2026-11-30 and what was done: the first shot from the hip whipped
the arm 94 degrees in one step (the shot now comes in over 0.05 s); firing
in a forward slide jumped the body between two poses and the elbow 118
degrees (one pose family now); holstering from the idle's gun-up pose
snapped (longer fade); the aim swung 6 degrees with the walk's hips (a
level-hipped forward walk while armed).

It writes `dev/Animations/<Clip>.rbxmx`, which Rojo maps to
`ServerStorage.DevAnimations` for previewing, and which are uploaded to
Roblox as Animation assets. Put each returned id in `Config.Clips`, along with
the clip's ground speed (walk 4.3, run 12.1 studs a second, measured in Studio).

Weapon and tool clips (rifle, shotgun, knife, saber, fists, thrown, lasso,
mining, camp and the rest) live in `tools/animations/weapons/`: `common.py`
(FK on the measured rig in `rig_r15.json`, an arm solver that puts a prop's
grip on a target, the prop shapes), one module per group (`longguns.py`,
`melee.py`, `tools_clips.py`), and `build.py`, which writes the
`dev/Animations/<Clip>.rbxmx` files and prints each clip's worst wrist bend
(over 60 degrees is flagged; the lever spin-cocks are meant to be). Each clip
also records its props per moment and its events (shot, swing, hit, throw), in
root space with -Z forward, for the game to time effects and hitboxes.
`python -I preview.py sheets Clip` draws a sheet to `previews/`, and
`python -I preview.py json review/clips.json` feeds `review/index.html`, a
three.js page that plays every clip with its props and flat effects. Upper-body
clips come in pairs: a whole-body "Stand" version on bladed hips, and an
upper-body one that plays over the walk.

Every uploaded weapon and tool can be tried in game from three test racks
(Weapons, Tools, Gear) on an arc either side of the WeaponStand: G takes an
item, its idle loops, a panel has a button per clip, a click is its main move
(the knife's is the slash, slash, jump-spin-stab combo, and the air stab in the
air) and X puts it back. Server `Combat/TestRack` builds the racks; client
`TestKitController` plays the clips and moves the props, on that client only
(no remotes). Both read `Shared/Tables/TestKit.luau`, which
`python -I tools/animations/weapons/export_testkit.py` generates from
`review/clips.json` and `Config.Library`: rerun it after uploading clips.
Props are the reel's boxes (`Shared/Util/BoxProp`). The rifle and the
shotgun are the exception: they are real long guns, so their prompt reads
"Carry" and makes that gun your key 2 (the server sets the Player's
`RackLongGun`, which outlives a respawn; the same prompt again puts it
back). They are loaners: lent only in Studio or to the game's owner
(`Shared/Util/Tester`, whose tag hides their prompts from everyone else),
and marked `LongLoaner` on the character. Their rack panel and its extra
clips (SteadyAim, PointBlank and the rest) are no longer reachable from the
rack.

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
