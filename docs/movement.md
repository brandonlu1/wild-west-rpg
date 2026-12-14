# Player movement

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
Per-character scales (`Movement/CharacterScales`, set by the server from the Body
ranks) change the run, the most energy and its refill, the dash and roll
cooldowns and the shot spread (Body stats in [skill-trees](skill-trees.md)).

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
magazine reloads by itself (see "Ammo" in [Shots and hits](shots-and-hits.md)).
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

Double Jump (the Quick column's augment, T36; code only, not played): with it
slotted, pressing jump again in the air jumps once more (`Movement/DoubleJump`).
It is the Humanoid's own jump (`ChangeState(Jumping)`), so it reaches the same
height with the Jump ranks, costs no energy, and plays the same leap clip; a
small kick of the movement dust leaves the feet (`Config.DoubleJumpLook`). Once
per time in the air, however the character got there (a jump or a ledge),
counted from the step after leaving the ground so the takeoff press never
counts. Touching anything (ground, ladder, water, a seat) gives the next time
in the air its own; a mid-air tumble doesn't, and a Jumping state seen well
after the air jump (`Config.DoubleJump.ownRise`) is a new takeoff whose landing
fell between two steps, as when holding jump to bunny-hop. A stun, a knock,
the Brand or the saddle blocks it. Its press is the `Jump` input:
the same keys as Roblox's jump (Space, gamepad A), and on phones Roblox's own
jump button, which `MovementController` points the input's Touch binding at.
`PlayContext` sits above Roblox's control contexts (`Config.Input.priority`)
and never sinks, so Space reaches both.

Dodge: one input, F, gamepad B or the on-screen button on phones, that does the
move the player picked (user, 2026-12-14): the dash (the default) or the roll
below. `Movement/Dodge` reads the pick from the Player attribute `DodgeMove`;
`Services/Progression/DodgeChoice` saves it and takes the `Skills.SetDodge`
intent. The step reads the press once and only the picked move hears it. In the
saddle the same input makes the horse rear. The picker on the Skills tab is not
built yet.

Dash: every 3 seconds.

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

Roll: a forward tumble of about 12
studs (15.5 when run out of), from the ground only, every 1.2 seconds. The
character commits to one direction. Double Roll (the Quick column's augment, T36;
code only, not played): a second roll may start from the end of a roll's clip
(0.7 seconds in, so the clip never restarts mid-play) until `Config.Roll.chainWindow`
(0.5) later, cooldown or not, at the usual energy cost and still from the
ground. Only one: its cooldown runs from its own start (`RollChained`). A roll
the cooldown already allows is an ordinary one and can be chained. No invincibility yet.

Tools (T43): key T, gamepad d-pad down, or the hotbar's tool slot is the
`Tool` input. ToolController reads its presses; the simulation never does.
A tool in the hands (character attributes `Tool`, `ToolAt`, written by the
server) comes out only while neither gun is out, and drawing a gun puts it
away. See [Tools](tools.md).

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

## Character attributes (Roblox syncs 64)

Under server authority Roblox syncs an attribute only if it is among the
first 64 on its instance (and its name, and a string value, are at most 50
characters). The simulation keeps its state in attributes on the character,
so it keeps their number down: a device that stops seeing its own `Stunned`
keeps predicting through the stun and rubber-bands.

- Press edges: whether each input was down at the last step (to tell a fresh
  press from a held one) is one number, `InputsHeld`, a bit per input
  (`Movement/Presses`). The pistols' and the long gun's fire, reload and
  signature share keys but keep bits of their own. nil while nothing is held.
  The saddle's rear keeps its own `RideRearHeld`: the riding attributes exist
  only while mounted (the Horses service clears them on dismount).
- On/off flags (`Sprinting`, `Crouched`, `Sliding`, `SlideLock`, `RollLock`,
  `BrandLock`, `AimLock`, `Strafe`, `Armed`, `LongOut`, `Aiming`,
  `LongAiming`, `Winded`, `Coasting`, `RideWinded`, `RideRearHeld`) are true
  or nil on a player, never false (`Movement/Flags`). Read them with
  `== true`: the Gunslinger NPCs still write some as false on their own models.
- Animate's eased aim weights (`Raise`, `Stance`, `LongRaise`, `LongStance`)
  are nil at rest, and a knock's `KnockAt` and `KnockVel` are cleared once it
  is over (for a rider, once back on foot).
- `Util/AttributeBudget` is the one count. The server's `Core/AttributeWatch`
  watches every player character through it and warns once per character
  when it reaches `WARN_AT` (56), and once more if it ever passes 64. A new attribute on the character follows
  the rules above, and the busiest life in `AttributeBudget_Test` (both guns,
  the Brand, every move, every Body stat, a boss's warp and knock, then a
  stun on foot or in the saddle) must stay under `WARN_AT`.

## Long guns (key 2)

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
| Aim zoom and crosshair spread per gun, with Focus and Steady Aim (`shotSpread`) | `AimController` |
