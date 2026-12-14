"""The realistic movement clips, from NVIDIA Kimodo motion capture (user, 2026-12-14: the
roll, jump and dashes looked "pretty cartoony and weird"; make them "a little more
realistic").

Kimodo (Kimodo-SOMA-RP-v1.2, NVIDIA Open Model License: may ship) turns one sentence
into motion learned from real mocap (prompts.json, kimodo_batch.py). The take kept for
each move is exported here as <take>.json (kimodo_export.py), so this file rebuilds the
clips without Kimodo. convert.py turns a take into R15 keys; this file picks the span of
each take and retimes it to the game's clock.

A clip's `marks` are (take frame, clip seconds) pairs: the first is the clip's first
frame at 0, the last its last frame at the clip's length, and the ones between pin a
moment of the take to the moment the game needs it (the roll's feet under the body
when the run takes over). Kimodo moves at an easy pace, so most clips play its motion
about twice as fast as real time; the game's pushes are that much faster too.

Writes dev/Animations/<clip>.rbxmx with make_clips' writer.
Run from the repo root:  python -I tools/animations/mocap/build.py [clip ...]
"""
import os
import sys
from dataclasses import dataclass

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import convert as cv  # noqa: E402
import make_clips as mc  # noqa: E402  (convert put tools/animations on the path)

# The game's clock (Shared/Movement/Config.luau): these must match it.
ROLL_SECONDS = 0.7  # Config.Roll.animSeconds
ROLL_RUN_OUT = 0.45  # Config.Roll.runOutAt: rolled on into a run, the clip lets go here
DASH_SECONDS = 0.35  # Config.Dash.animSeconds
JUMP_HOLD = 0.31  # Config.Locomotion.jumpHold: the jump clip plays this long, then the fall takes over
LAND_SECONDS = 0.44  # Config.Locomotion.landSeconds


@dataclass(frozen=True)
class Clip:
    name: str
    take: str  # <take>.json here
    marks: tuple  # (take frame, clip seconds) pairs, see the module doc
    root: str = "grounded"  # convert.py's root modes
    unwind: bool = True  # end facing the way the clip started (the game holds the facing)
    loop: bool = False
    priority: int = mc.ACTION
    mirrored: bool = False  # a left-hand clip from a right-hand take
    pingpong: bool = False  # play the span forward, then back: a loop with no seam

    def length(self):
        return self.marks[-1][1] * (2 if self.pingpong else 1)

    def keys(self):
        motion = cv.Motion(self.take)
        (first, start), (last, _) = self.marks[0], self.marks[-1]
        if start != 0.0:
            raise ValueError(f"{self.name}: the first mark must be at 0 s, got {start}")
        anchors = [((frame - first) / motion.fps, seconds) for frame, seconds in self.marks]
        keys = cv.keys(motion, first, last, anchors=anchors, root=self.root, unwind=self.unwind)
        if self.pingpong:
            end = keys[-1][0]
            keys = keys + [(2 * end - time, poses, style, direction)
                           for time, poses, style, direction in reversed(keys[:-1])]
        return mc.mirrored(keys) if self.mirrored else keys


CLIPS = [
    # The jump from a standing two-foot jump, at real time (its rise matches the
    # Humanoid's: about 0.24 s to the top): the last of the push on the first frame, the
    # arms swinging forward to chest height, the knees lifting a little at the top. It
    # runs past JUMP_HOLD so the looped track never wraps before the fall takes over.
    Clip("RealJump", "jump_chest_01", ((22, 0.0), (32, JUMP_HOLD + 0.03)), root="airborne",
         loop=True, priority=mc.MOVEMENT),
    # The fall: the same jump from just past the top to the legs reaching for the ground,
    # slowed and played forward and back, so a long fall drifts instead of pedalling.
    # The anchors ease each end, where it turns round.
    Clip("RealFall", "jump_chest_01", ((31, 0.0), (32, 0.12), (35, 0.33), (36, 0.45)), root="airborne",
         loop=True, priority=mc.MOVEMENT, pingpong=True),
    # The landing from the same jump: contact on the first frame, a light give at the
    # knees (the hips dip about a sixth of their height), standing by the end.
    Clip("RealLand", "jump_chest_01", ((40, 0.0), (56, LAND_SECONDS))),
    # A shoulder roll that travels: dive with the head tucked, over the right shoulder
    # and the back, onto the feet, up. The first frame is already diving (react on the
    # first frame); at the run-out the hips are a third of the way up from the squat.
    Clip("RealRoll", "roll_quick_02", ((8, 0.0), (40, ROLL_RUN_OUT), (52, ROLL_SECONDS))),
    # Dashes: from the push-off, the fastest part inside the push, ending on the way back
    # up from the lunge so the hand-back to the run is short.
    Clip("RealDashForward", "dash_forward_02", ((16, 0.0), (26, 0.12), (46, DASH_SECONDS))),
    Clip("RealDashBack", "dash_back_00", ((16, 0.0), (28, 0.15), (40, DASH_SECONDS))),
    Clip("RealDashRight", "dash_side_01", ((12, 0.0), (22, 0.14), (34, DASH_SECONDS))),
    Clip("RealDashLeft", "dash_side_01", ((12, 0.0), (22, 0.14), (34, DASH_SECONDS)), mirrored=True),
]


def main(wanted):
    known = {clip.name for clip in CLIPS}
    unknown = set(wanted) - known
    if unknown:
        raise SystemExit(f"no such clip: {', '.join(sorted(unknown))} (have {', '.join(sorted(known))})")
    for clip in CLIPS:
        if wanted and clip.name not in wanted:
            continue
        n = mc.write_clip(clip.name, clip.keys(), clip.loop, clip.priority)
        print(f"{clip.name}: {n} keyframes from {clip.take}, {clip.length():.2f} s, loop={clip.loop}")


if __name__ == "__main__":
    main([a for a in sys.argv[1:] if not a.startswith("--")])
