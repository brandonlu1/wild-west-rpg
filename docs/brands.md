# Brands (the ultimate)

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
| Each shot as it comes due: NPCs through `DamageChain`, other players through `DamageChain.hurtPlayer` (armor); then `Results` "brandShot" with the targets reached, to the players within reach and the shooter (`Net.toNear`) | `BrandService` |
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

## Deadeye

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
