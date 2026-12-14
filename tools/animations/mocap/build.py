"""The roll, jump and dash clips, from NVIDIA Kimodo motion capture with anime timing on
top (user, 2026-12-14: the hand-keyed clips looked "pretty cartoony and weird", so make
them "a little more realistic"; the plain mocap then was "TOO realistic and doesn't fit
the anime style anymore").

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

stylize.py then snaps the clip into its key poses and pushes the poses further, as far as
the style says (STYLES; the review page shows each). GAME_STYLE is the one written to
dev/Animations/<clip>.rbxmx with make_clips' writer.
Run from the repo root:  python -I tools/animations/mocap/build.py [clip ...]
"""
import os
import sys
from dataclasses import dataclass

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import convert as cv  # noqa: E402
import make_clips as mc  # noqa: E402  (convert put tools/animations on the path)
import stylize as st  # noqa: E402

# The game's clock (Shared/Movement/Config.luau): these must match it.
ROLL_SECONDS = 0.7  # Config.Roll.animSeconds
ROLL_RUN_OUT = 0.45  # Config.Roll.runOutAt: rolled on into a run, the clip lets go here
DASH_SECONDS = 0.35  # Config.Dash.animSeconds
JUMP_HOLD = 0.31  # Config.Locomotion.jumpHold: the jump clip plays this long, then the fall takes over
LAND_SECONDS = 0.44  # Config.Locomotion.landSeconds
ROLL_CONTACT_FRAME = 20  # roll_quick_02: the right shoulder meets the ground (Tables.SwingWind.ROLL.dust)
ROLL_RUN_OUT_FRAME = 40  # roll_quick_02: the feet under the body, where a roll into a run lets go

# From the plain mocap toward anime (stylize.py), each shown on the review page.
STYLES = {
    "mocap": st.Style("Mocap", snap=1.0, push=1.0),
    "anime": st.Style("Anime timing", snap=3.0, push=1.2),
    "bold": st.Style("Anime, bigger", snap=4.0, push=1.4),
}
GAME_STYLE = "anime"  # written to dev/Animations; the user picks on the review page before any upload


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
    push_hips: bool = True  # stylize leans the hips further too (not a roll's: they turn a full circle)
    pins: tuple = ()  # take frames the game times something on: every style keeps their time

    def length(self):
        return self.marks[-1][1] * (2 if self.pingpong else 1)

    def styled(self, style):
        """The clip's keys in `style`, and the retimer from mocap clip time to its time."""
        if self.pingpong and self.pins:
            raise ValueError(f"{self.name}: a ping-pong clip plays each frame twice, so it can't pin one")
        first = self.marks[0][0]
        keys, when = st.stylized(self._mocap_keys(), style, root_too=self.push_hips,
                                 grounded=self.root == "grounded", pinned=[f - first for f in self.pins])
        return (mc.mirrored(keys) if self.mirrored else keys), when

    def keys(self):
        return self.styled(STYLES[GAME_STYLE])[0]

    def time_of(self, frame):
        """When the take's frame plays on the mocap clip (the marks retime it piecewise
        linearly, as convert.keys does)."""
        for (f0, t0), (f1, t1) in zip(self.marks, self.marks[1:]):
            if f0 <= frame <= f1:
                return t0 + (t1 - t0) * (frame - f0) / (f1 - f0)
        raise ValueError(f"{self.name}: frame {frame} is outside its marks")

    def _mocap_keys(self):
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
        return keys


CLIPS = [
    # The jump from a standing two-foot jump, at real time (its rise matches the
    # Humanoid's: about 0.24 s to the top): the last of the push on the first frame, the
    # arms swinging forward to chest height, the knees lifting a little at the top. It
    # runs past JUMP_HOLD so the looped track never wraps before the fall takes over.
    Clip("MocapJump", "jump_chest_01", ((22, 0.0), (32, JUMP_HOLD + 0.03)), root="airborne",
         loop=True, priority=mc.MOVEMENT),
    # The fall: the same jump from just past the top to the legs reaching for the ground,
    # slowed and played forward and back, so a long fall drifts instead of pedalling.
    # The anchors ease each end, where it turns round.
    Clip("MocapFall", "jump_chest_01", ((31, 0.0), (32, 0.12), (35, 0.33), (36, 0.45)), root="airborne",
         loop=True, priority=mc.MOVEMENT, pingpong=True),
    # The landing from the same jump: contact on the first frame, a light give at the
    # knees (the hips dip about a sixth of their height), standing by the end.
    Clip("MocapLand", "jump_chest_01", ((40, 0.0), (56, LAND_SECONDS))),
    # A shoulder roll that travels: dive with the head tucked, over the right shoulder
    # and the back, onto the feet, up. The first frame is already diving (react on the
    # first frame); at the run-out the hips are a third of the way up from the squat.
    Clip("MocapRoll", "roll_quick_02", ((8, 0.0), (ROLL_RUN_OUT_FRAME, ROLL_RUN_OUT), (52, ROLL_SECONDS)),
         push_hips=False, pins=(ROLL_CONTACT_FRAME, ROLL_RUN_OUT_FRAME)),
    # Dashes: from the push-off, the fastest part inside the push, ending on the way back
    # up from the lunge so the hand-back to the run is short.
    Clip("MocapDashForward", "dash_forward_02", ((16, 0.0), (26, 0.12), (46, DASH_SECONDS))),
    Clip("MocapDashBack", "dash_back_00", ((16, 0.0), (28, 0.15), (40, DASH_SECONDS))),
    Clip("MocapDashRight", "dash_side_01", ((12, 0.0), (22, 0.14), (34, DASH_SECONDS))),
    Clip("MocapDashLeft", "dash_side_01", ((12, 0.0), (22, 0.14), (34, DASH_SECONDS)), mirrored=True),
]


def main(wanted):
    known = {clip.name for clip in CLIPS}
    unknown = set(wanted) - known
    if unknown:
        raise SystemExit(f"no such clip: {', '.join(sorted(unknown))} (have {', '.join(sorted(known))})")
    for clip in CLIPS:
        if wanted and clip.name not in wanted:
            continue
        keys = clip.keys()
        n = mc.write_clip(clip.name, keys, clip.loop, clip.priority)
        worst, joint, at = st.worst_turn(keys)
        print(f"{clip.name}: {n} keyframes from {clip.take} ({GAME_STYLE}), {clip.length():.2f} s, "
              f"loop={clip.loop}, fastest turn {worst:.0f} deg a frame ({joint} at {at:.2f} s)")


if __name__ == "__main__":
    main([a for a in sys.argv[1:] if not a.startswith("--")])
