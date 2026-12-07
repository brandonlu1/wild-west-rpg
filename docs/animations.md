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

The Roll clip turns the whole body once around the hips, so its hip height at
each keyframe (`ROLL_GROUND_Y`) was measured on a rig in Studio to keep the
body on the ground. Re-measure that list if the roll poses change.
