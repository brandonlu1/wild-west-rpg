# Animations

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

Swings throw wind (`TestKitController/SwingWind`, user 2026-12-05: "like the
battleground shells one or the frosted crescent", then "make sure each wind VFX
makes sense ... there needs to be rules for them"). The wind rules head
`Shared/Tables/SwingWind.luau`: air goes the way the thing that pushed it went
(the blade's path round the swinger, measured from the root so a jump or lunge
does not tilt it), and nothing turns unless the move turns. Each hit names its
kind of push: a cut is a drawn slash, made the YorusDevs way (user: "rebuild
it his way"): `tools/vfx/slash_flipbook.py` draws three white layers (rim,
body, core) as 16-frame flipbook sheets that grow in, live and break apart;
`TestKitController/SwingSlash` stacks them as tinted Textures on a flat card
in the swing's own plane, its head on the blade and riding it, stepping the
frames by texture offset (Beams and Trails cannot play flipbooks). A card seen
nearly edge-on is tilted about its head toward the camera, at most 40 degrees,
and a few airflow ribbons go round it (long white strokes with gaps that
turn on the way the blade went, fast, then slowing). A spin adds a swirl and
ribbons wrapped round the body, turning with it; a thrust sends a cone of straight streaks and rings out along the push;
a rise sends the slash and a cone upward; a pick's bite throws dust back out of the rock; a plunge (the finisher's stab) and a landing (the air stab coming
down, bigger) stay low and go out, after landing references (CGHOW's stylized
dust impact, ActionVFX dust waves, Unity ground slams): a two-tone dust crown
splashes up and sinks back, dust rolls out along the ground, thin streaks and a
sand shock ring run out flat, rocks fly out low, and a cracked mark stays a
moment after the dust has gone; a chop is a cut and a plunge. Every swing is
heard and felt: a whoosh (rock breaking for the pick, a slam for ground hits),
the swinger's camera kicked the way the swing went, and on the ground a little
sand stirred at the feet. No sparkles. The pieces are Blender meshes from `tools/vfx/swing_wind.py`
(one Model asset, `VfxArt.MODELS.swingWind`, boxes in
`Shared/Tables/SwingWindMesh`). A clip not listed there throws no wind.

Rolls throw air too (`Controllers/WindController/RollWind`): for every
player's roll (seen through the character's `RollStart` and `RollDir`
attributes), soft see-through wisps of air are left behind along the roll
(user 2026-12-14: "use one of the softer and more subtle wind effects and use
that to just show air movement when we roll instead of the 3D shit"; it
replaced the 3D wind bands and the wake lines of 2026-12-06). The wisp is a
drawn 4x4 flipbook (`tools/vfx/air_wisp_flipbook.py`, source
`art/vfx/air_wisp.png`, after the "soft wind wisps" look on the Wind Slash
Styles board): blurred streaks along the flow with brighter cores, which grow
in, hold, then widen and fray from the tail. One ParticleEmitter per roll
throws them from round the torso, each at half the body's speed and slowing
(Drag), so the body pulls away from its own air; they face the camera with
their head along their motion (`VelocityParallel`), so they never go edge-on.
A little dust lands with the shoulder (a routine move: no camera shake).
Numbers are in `Tables.SwingWind.ROLL`; the texture is `VfxArt.AIR.wisp`,
which is not uploaded yet: until it is, rolls throw only dust and RollWind
warns once at start. The review page below plays the wisps on the new roll.

Every puff of smoke and dust in the game goes through one library,
`Controllers/SmokeController/SmokeFx` (user 2026-12-06: the old cel puffs,
outlined sand discs and solid balls were "SUPER cartoony"; they picked the
"wisp" look from a comparison page). It draws one soft flipbook
(`VfxArt.SMOKE.wisp`, raymarched by `tools/vfx/smoke_flipbook.py`, compared in
Blender by `tools/vfx/smoke_preview.py`) from named presets in
`Shared/Tables/Smoke`: pistol, rifle and cannon smoke, hit and kill dust,
ground dust rolling out, small puffs, rising dust. The table's header holds
THE SMOKE RULES (half see-through, burst fast then crawl, dust low and
outward, colours set for this place's light so nothing blows out to a glow).
Gunshots (ShotArt, LongGunArt), hits (EffectsHud), the Judge (`LegendFx.puff`
and `LegendFx.dustRing`), RockArt's impacts (Scorpion, Armadillo, Old
Rattlebarrel), wolves, tarantulas, the Armadillo, player dash dust and the
swing and roll wind's dust all call it; a new effect should too.

The Roll clip turns the whole body once around the hips, so its hip height at
each keyframe (`ROLL_GROUND_Y`) was measured on a rig in Studio to keep the
body on the ground. Re-measure that list if the roll poses change.

## Roll, jump and dash from mocap (Mocap* clips)

The user found the hand-keyed roll, jump and dash "pretty cartoony and weird"
and asked for them "a little more realistic" (2026-12-14); the plain mocap
then was "TOO realistic and doesn't fit the anime style anymore". So the
mocap keeps the body mechanics and anime timing and posing go on top. The
mocap comes the YorusDevs way:
NVIDIA Kimodo text to motion, trained on mocap (the `Kimodo-SOMA` checkpoints
are under NVIDIA's Open Model License, which allows commercial use; never the
SMPL-X one). `tools/animations/mocap/`:

- `prompts.json` the sentences tried, one per motion; `kimodo_batch.py` runs
  them through the local Kimodo install and its split-memory runner (outside
  the repo, see the `roblox-ai-animation` skill; it fills a 16 GB PC for a few
  minutes, so close games first).
- `kimodo_export.py <sample.npz> <name>` keeps one take as `<name>.json`
  (joint positions per frame in Roblox axes, limb-root rotations, the root
  path, foot contacts). Kept takes: `roll_quick_02`, `jump_chest_01`,
  `dash_forward_02`, `dash_back_00`, `dash_side_01`.
- `convert.py` aims each R15 part along its bone in the take (only angles are
  copied; the hinge of an elbow or knee is read from its bent frames) and
  keys it for `make_clips.write_clip`. `grounded` keeps the body's lowest
  point on the floor with the root's travel taken out (the game's push moves
  the HumanoidRootPart); `airborne` keeps the hips at the root, which
  Roblox's jump carries.
- `build.py` picks each clip's frames and retimes them to the game's own
  timings (`Config.Roll` animSeconds and runOutAt, `Config.Dash` animSeconds,
  `Config.Locomotion` jumpHold and landSeconds), styles them (next item), then
  writes `MocapJump`, `MocapFall` (a ping-pong loop of the apex), `MocapLand`,
  `MocapRoll` and `MocapDashForward`/`Back`/`Right`/`Left` (Left is Right
  mirrored) in `GAME_STYLE` to `dev/Animations`:
  `python -I tools/animations/mocap/build.py [Clip ...]`.
- `stylize.py` puts the anime-movement-animation skill's "snap, then hold" on
  the mocap. The key poses are the frames where the body nearly stops (plus
  pinned frames the game times something on: the roll's shoulder contact and
  run-out). Between two of them the clip covers most of the way at once and
  eases into the next pose, which holds while it settles. Every joint above
  the feet also turns further from rest, then the body is set back on its
  ground. `build.STYLES` names the strengths (`mocap` plain, `anime` snap 3
  and poses 20% further, `bold` snap 4 and 40%). Each stretch snaps only as
  hard as the 45 degrees a frame limit allows, so the forward dash, whose
  legs already swing near it, changes mostly by its poses.
- `review/make_review.py` builds `review/index.html`, which plays each clip
  in every style beside the one in the game now, at the speed the game moves
  the body (the roll's and dash's push, Roblox's default jump arc), with the
  roll's wisps and dust. It fails if a style moves the roll's contact off the
  dust time. Rerun it after `build.py`.

The Mocap* clips are not in `Config.Clips` yet: they replace Roll, Jump, Fall,
Land and the Dash clips once the user picks a style and they are uploaded.
The roll's shoulder meets the ground at 0.17 s (it was 0.20 s on the old
roll), and `Tables.SwingWind.ROLL` is timed to the new one.
