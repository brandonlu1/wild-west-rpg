"""The movement review page: every move as the game plays it now beside the Kimodo mocap
clip from ../build.py in each of its styles (plain mocap, anime timing, anime bigger), plus
the roll's soft air wisps.

Writes tools/animations/mocap/review/clips.json, index.html and wisp.png (copied from
art/vfx/air_wisp.png). The page is the weapon reel's 3D stage
(tools/animations/weapons/review/index.html) with these additions:
  - both rigs play together: the clip in the game now grey on the left, the picked style in
    colour on the right (each style names the clip it is compared with, `pair`);
  - ground lines scroll at the speed the move really travels (the roll's and dash's pushes);
  - "Jump in full" plays jump, fall and land the way Animate does from flat ground, on the
    Humanoid's jump arc, with Animate's crossfades;
  - the new roll throws the wisps the way RollWind will, from Tables.SwingWind.ROLL.air.
Run from the repo root:  python -I tools/animations/mocap/review/make_review.py
"""
import json
import os
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
MOCAP = os.path.dirname(HERE)
ANIM = os.path.dirname(MOCAP)
REPO = os.path.dirname(os.path.dirname(ANIM))
sys.path.insert(0, MOCAP)
sys.path.append(os.path.join(ANIM, "weapons"))  # last: it has a build.py of its own

import build  # noqa: E402
import make_clips as mc  # noqa: E402
import stylize as st  # noqa: E402
from common import RIG  # noqa: E402

SOURCE_PAGE = os.path.join(ANIM, "weapons", "review", "index.html")
WISP = os.path.join(REPO, "art", "vfx", "air_wisp.png")  # drawn by tools/vfx/air_wisp_flipbook.py

# The game's numbers (Shared/Movement/Config.luau), which the page replays.
ROLL_PUSH = {"kind": "quad", "peak": 30.0, "duration": 0.6}  # Config.Roll, Roll.luau: speed * (1 - t^2)
DASH_PUSH = {"kind": "pulse", "speed": 80.0, "duration": 0.18}  # Config.Dash
JUMP_ARC = {"v": 50.0, "g": 196.2}  # Roblox's default jump (JumpPower 50) under default gravity
JUMP_HOLD = build.JUMP_HOLD
AIR_FADE, FALL_FADE, LAND_FADE = 0.1, 0.2, 0.05  # Config.Fades air, fall, dash (Animate's land fade)
AIRTIME = 2 * JUMP_ARC["v"] / JUMP_ARC["g"]

# The roll's air, mirrored from Tables.SwingWind.ROLL.air (keep the two in step).
ROLL_AIR = {
    "at": 0.06, "count": 9, "every": 0.0425,  # the first wisp's clip time, then one every `every` seconds
    "carry": 0.5,  # each leaves at this share of the body's speed, so the body pulls away from it
    "drag": 4.0,  # Roblox's ParticleEmitter.Drag: the speed halves every 1/drag seconds
    "out": 1.5, "spread": 1.2, "rise": 0.6,  # how fast it widens, and where round the body it starts
    "life": [0.55, 0.65], "size": [2.8, 3.6], "transparency": 0.55,
    "colour": [150, 156, 166],
    "dustAt": 0.06 + 0.11,  # ROLL.at + ROLL.dust.at: the shoulder meets the ground
}
CONTACT_SLACK = 0.01  # seconds the roll's contact may sit off the game's dust time


def keys_json(keys):
    return [[round(t, 4), style, direction,
             {j: [round(v, 4) for v in poses[j]] for j in poses if any(abs(v) > 1e-6 for v in poses[j])}]
            for t, poses, style, direction in keys]


def clip(name, group, label, desc, keys, loop, priority, **extra):
    out = {"name": name, "group": group, "label": label, "desc": desc, "loop": loop, "priority": priority,
           "only": None, "keys": keys_json(keys), "props": [], "events": [], "base": None}
    out.update(extra)
    return out


def sequence(name, group, label, desc, jump, fall, land):
    """Jump, fall and land the way Animate plays them from flat ground."""
    seq = [{"clip": jump, "at": 0.0, "fade": AIR_FADE}, {"clip": fall, "at": JUMP_HOLD, "fade": FALL_FADE},
           {"clip": land, "at": AIRTIME, "fade": LAND_FADE}]
    return {"name": name, "group": group, "label": label, "desc": desc, "loop": False, "priority": mc.MOVEMENT,
            "only": None, "keys": [], "props": [], "events": [], "base": None, "seq": seq,
            "len": round(AIRTIME + build.LAND_SECONDS, 4), "lift": JUMP_ARC}


OLD = {name: (keys, loop, priority) for name, keys, loop, priority, _ in mc.CLIPS}
NEW = {c.name: c for c in build.CLIPS}

PAIRS = [
    # group, label, clip in the game now, mocap clip, extra fields, text now, mocap text
    ("Roll", "Roll", "Roll", "MocapRoll", {"ground": ROLL_PUSH},
     "The lunge roll: a superman dive held low, hands first, a fast diagonal shoulder roll into a held kneel. "
     "Air: five 3D wind bands round the tumble, wake lines and a dust ring (not drawn here).",
     "Kimodo mocap (roll_quick_02): dives forward with the head tucked, over the right shoulder and the back, onto "
     "the feet and up, at about 1.4x real speed. The feet are under the body at 0.45 s, where a roll into a run lets "
     "go. Air: soft see-through wisps left behind along the roll, and low dust where the shoulder lands."),
    ("Jump", "Fall loop", "AnimeFall", "MocapFall", {},
     "The anime fall: a held pose with the arms fluttering.",
     "The same jump from just past the top to the legs reaching down, played slowly forward and back, so a long fall "
     "drifts."),
    ("Jump", "Land", "AnimeLand", "MocapLand", {},
     "The anime landing crouch.",
     "The jump's own landing: contact on the first frame, a give at the knees, standing by 0.44 s."),
    ("Dash", "Dash forward", "DashForward", "MocapDashForward", {"ground": DASH_PUSH},
     "The anime forward dash.",
     "Kimodo mocap (dash_forward_02) from the push-off: a low lunge forward, recovering as the clip ends. About 2x "
     "real speed, to fit the game's 0.18 s push."),
    ("Dash", "Dash back", "DashBack", "MocapDashBack", {"ground": dict(DASH_PUSH, speed=-DASH_PUSH["speed"])},
     "The anime back dash.",
     "Kimodo mocap (dash_back_00): a quick hop back off both feet, settling low."),
    ("Dash", "Dash right", "DashRight", "MocapDashRight", {},
     "The anime side dash.",
     "Kimodo mocap (dash_side_01): a push off the left foot, sidestepping right, settling low."),
    ("Dash", "Dash left", "DashLeft", "MocapDashLeft", {},
     "The anime side dash, mirrored.",
     "The right dash mirrored."),
]
JUMP_NOW = ("AnimeJump until 0.31 s, then AnimeFall, then AnimeLand at touchdown, on the Humanoid's jump arc "
            "(JumpPower 50: 0.51 s in the air).")
JUMP_MOCAP = ("Kimodo mocap (jump_chest_01) from the last of the push: the arms swing forward to chest height and the "
              "knees lift a little at the top; then the fall and the landing, crossfaded as Animate does.")


def style_text(key, style, mocap_text, source):
    """What a style does to this clip, ahead of what the mocap is."""
    if key == "mocap":
        return mocap_text
    still = [round(source._mocap_keys()[i][0], 2) for i in st.key_poses(source._mocap_keys())]
    held = ", ".join(f"{t:.2f}" for t in still[1:-1]) or "none between the ends"
    return (f"{style.label}: snaps into each key pose and holds it as it settles (key poses at {held} s), "
            f"every pose pushed {round((style.push - 1) * 100)}% further from rest, no joint over 45 degrees a frame. "
            f"From: {mocap_text}")


def styled_clips(group, label, name, extra, mocap_text):
    source = NEW[name]
    out = []
    for key, style in build.STYLES.items():
        keys, when = source.styled(style)
        fields = dict(extra, source=name, pair=f"{label} before")
        if name == "MocapRoll":
            contact = when(source.time_of(build.ROLL_CONTACT_FRAME))
            if abs(contact - ROLL_AIR["dustAt"]) > CONTACT_SLACK:
                raise SystemExit(f"{key}: the roll's shoulder contact is at {contact:.3f} s; "
                                 f"retime Tables.SwingWind.ROLL.dust (now {ROLL_AIR['dustAt']:.2f} s)")
            fields["air"] = ROLL_AIR
        out.append(clip(f"{label} {key}", group, style.label, style_text(key, style, mocap_text, source),
                        keys, source.loop, source.priority, **fields))
    return out


def export():
    clips = []
    for group, label, old, new, extra, old_text, new_text in PAIRS:
        keys, loop, priority = OLD[old]
        clips.append(clip(f"{label} before", group, "In the game now", old_text, keys, loop, priority, source=old,
                          pairWith=f"{label} {build.GAME_STYLE}", **extra))
        clips += styled_clips(group, label, new, extra, new_text)
    jump = [sequence("Jump in full before", "Jump", "In the game now", JUMP_NOW,
                     "AnimeJump", "Fall loop before", "Land before")]
    jump[0]["pairWith"] = f"Jump in full {build.GAME_STYLE}"
    for key, style in build.STYLES.items():
        seq = sequence(f"Jump in full {key}", "Jump", style.label, style_text(key, style, JUMP_MOCAP, NEW["MocapJump"]),
                       f"Jump {key}", f"Fall loop {key}", f"Land {key}")
        seq["pair"] = "Jump in full before"
        jump.append(seq)
    roll_count = 1 + len(build.STYLES)
    clips[roll_count:roll_count] = jump
    # The jump clips on their own, for the sequences (not listed: their group has no tab).
    keys, loop, priority = OLD["AnimeJump"]
    clips.append(clip("AnimeJump", "Parts", "In the game now", "", keys, loop, priority))
    for key, style in build.STYLES.items():
        keys, _ = NEW["MocapJump"].styled(style)
        clips.append(clip(f"Jump {key}", "Parts", style.label, "", keys, True, mc.MOVEMENT))
    with open(os.path.join(HERE, "clips.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump({"rig": RIG, "props": {}, "clips": clips}, f, separators=(",", ":"))
    shutil.copyfile(WISP, os.path.join(HERE, "wisp.png"))
    return len(clips)


STAGE_CODE = r"""ground.rotation.x = -Math.PI / 2; scene.add(ground);
// Ground lines that scroll by the distance the character really travels.
const LINE_GAP = 1.5, LINE_SPAN = 30;
const lines = [];
for (let i = 0; i < LINE_SPAN / LINE_GAP; i++) {
  const m = new THREE.Mesh(new THREE.BoxGeometry(3.2, 0.03, 0.14), toon(0x8f6a45));
  m.position.y = 0.02; scene.add(m); lines.push(m);
}
function groundV(c, time) { // studs a second the character travels at this moment
  const g = c.ground; if (!g) return 0;
  if (g.kind === "pulse") return time < g.duration ? g.speed : 0;
  const u = time / g.duration; if (u >= 1) return 0;
  return g.peak * (1 - u * u);
}
function groundX(c, time) { // studs travelled since the clip began
  const g = c.ground; if (!g) return 0;
  if (g.kind === "pulse") return g.speed * Math.min(time, g.duration);
  const u = Math.min(1, time / g.duration);
  return g.peak * g.duration * (u - u * u * u / 3);
}
function liftAt(c, time) { // the Humanoid's jump arc, studs above the floor
  const a = c.lift; if (!a) return 0;
  return Math.max(0, a.v * time - 0.5 * a.g * time * time);
}
function placeLines() {
  const show = !!(clip && clip.ground);
  lines.forEach((m, i) => {
    m.visible = show;
    m.position.z = ((((i * LINE_GAP + travel) % LINE_SPAN) + LINE_SPAN) % LINE_SPAN) - LINE_SPAN / 2;
  });
}
// Jump, fall and land as Animate plays them: each clip from its own start, fading in over the last.
const seqA = {}, seqB = {};
function seqPose(c, time) {
  let i = 0; while (i < c.seq.length - 1 && c.seq[i + 1].at <= time) i++;
  const s = c.seq[i];
  sampleInto(byName[s.clip], time - s.at, seqA);
  if (i > 0 && time - s.at < s.fade) {
    const r = c.seq[i - 1], w = (time - s.at) / s.fade;
    sampleInto(byName[r.clip], time - r.at, seqB);
    for (const j of ORDER) { seqB[j].q.slerp(seqA[j].q, w); seqB[j].p.lerp(seqA[j].p, w); }
    return seqB;
  }
  return seqA;
}
const lenOf = c => c.seq ? c.len : c.keys[c.keys.length - 1][0];
// Side by side: a new style in colour on the right, the clip in the game now muted on the left, in step.
const isAfter = c => !!c.pair;
const pairOf = c => byName[c.pair || c.pairWith] || null;
const muted = c => { const m = v => Math.round(v * 0.5 + 160 * 0.5); return (m((c >> 16) & 255) << 16) | (m((c >> 8) & 255) << 8) | m(c & 255); };
function buildCompareRig() {
  for (const name of ORDER) {
    const m = boxMesh(data.rig.parts[name].size, muted(COLOURS[name]));
    m.matrixAutoUpdate = false; m.visible = false; scene.add(m); parts2[name] = m;
  }
}
const COMPARE_GAP = 2.8; // studs either side of centre, along the run
const offsetM = new THREE.Matrix4();
let afterZ = 0;
function placeRigs(world, time) {
  const other = compare ? pairOf(clip) : null;
  if (!other) {
    offsetM.makeTranslation(0, liftAt(clip, time), 0);
    for (const j of ORDER) { parts[j].matrix.multiplyMatrices(offsetM, world[j]); parts2[j].visible = false; }
    afterZ = 0; return;
  }
  const after = isAfter(clip) ? clip : other, before = isAfter(clip) ? other : clip;
  const wa = solve(pose(after, time));
  offsetM.makeTranslation(0, liftAt(after, time), -COMPARE_GAP);
  for (const j of ORDER) parts[j].matrix.multiplyMatrices(offsetM, wa[j]);
  afterZ = -COMPARE_GAP;
  const wb = solve(pose(before, time));
  offsetM.makeTranslation(0, liftAt(before, time), COMPARE_GAP);
  for (const j of ORDER) { parts2[j].matrix.multiplyMatrices(offsetM, wb[j]); parts2[j].visible = true; }
}
function compareTag() {
  if (!(compare && clip && pairOf(clip))) return clip ? clip.name : "";
  return `In the game now (grey, left) · ${(isAfter(clip) ? clip : pairOf(clip)).label} (right)`;
}
document.getElementById("compare").addEventListener("click", e => {
  compare = !compare;
  e.currentTarget.textContent = compare ? "Side by side: on" : "Side by side: off";
  if (clip) $("tag").textContent = compareTag();
});
document.getElementById("airbtn").addEventListener("click", e => {
  airOn = !airOn;
  e.currentTarget.textContent = airOn ? "Air: on" : "Air: off";
});
// The roll's air: the wisp flipbook on camera-facing cards whose top follows the wisp's
// velocity (ParticleEmitter Orientation VelocityParallel), left in the world as the body moves on.
const wispImage = new THREE.TextureLoader().load("wisp.png");
const wisps = [];
function wispSprite() {
  const tex = wispImage.clone(); tex.needsUpdate = true; tex.repeat.set(0.25, 0.25);
  const s = new THREE.Sprite(new THREE.SpriteMaterial({map: tex, transparent: true, depthWrite: false}));
  scene.add(s); wisps.push(s); return s;
}
const projA = new THREE.Vector3(), projB = new THREE.Vector3();
function drawAir(c, time) {
  let used = 0;
  const other = compare ? pairOf(c) : null;
  const src = c.air ? c : other && other.air ? other : null; // the rig playing the new roll, if one is on stage
  const air = airOn && src && wispImage.image ? src.air : null;
  if (air) {
    const steps = air.count;
    for (let i = 0; i < steps; i++) {
      const born = air.at + air.every * i;
      const life = air.life[0] + (air.life[1] - air.life[0]) * rand(i * 7 + 1);
      const age = time - born; if (age < 0 || age >= life) continue;
      const bornWorld = solve(pose(src, born));
      const at = new THREE.Vector3().setFromMatrixPosition(bornWorld.UpperTorso);
      const side = rand(i * 7 + 2) * 2 - 1, up = rand(i * 7 + 3) * 2 - 1;
      at.x += side * air.spread; at.y += liftAt(src, born) + up * air.spread * air.rise; at.z += afterZ + (rand(i * 7 + 4) - 0.5) * air.spread;
      const u0 = air.carry * groundV(src, born), slow = (1 - Math.pow(2, -air.drag * age)) / (air.drag * Math.LN2);
      const pos = at.clone();
      pos.z += groundX(src, time) - groundX(src, born) - u0 * slow; // the world slides back; the wisp drifts on forward
      pos.x += Math.sign(side) * air.out * slow;
      const s = wisps[used] || wispSprite(); used++;
      s.visible = true; s.position.copy(pos);
      const frame = Math.min(15, Math.floor(age * 16 / air.life[0])); // OneShot over the shortest life, then held
      s.material.map.offset.set((frame % 4) * 0.25, 0.75 - Math.floor(frame / 4) * 0.25);
      const size = air.size[0] + (air.size[1] - air.size[0]) * rand(i * 7 + 5);
      s.scale.set(size, size, 1);
      s.material.color.setRGB(air.colour[0] / 255, air.colour[1] / 255, air.colour[2] / 255);
      s.material.opacity = 1 - air.transparency;
      // Its top turns toward where it is going (forward, a little out), as seen from the camera.
      projA.copy(pos).project(camera);
      projB.copy(pos).add(new THREE.Vector3(Math.sign(side) * air.out * 0.3, 0, -1)).project(camera);
      s.material.rotation = Math.atan2(projB.y - projA.y, (projB.x - projA.x) * camera.aspect) - Math.PI / 2;
    }
    const dustAge = time - air.dustAt;
    if (dustAge >= 0 && dustAge < 1.2) { // low dust where the shoulder lands, going out and back
      const at = new THREE.Vector3(0, 0.15, afterZ + groundX(src, time) - groundX(src, air.dustAt));
      smoke("dust", at, new THREE.Vector3(0.8, 0.1, 0.6).normalize(), dustAge, 3, 0.7, 0xc9a872, 11);
      smoke("dust", at, new THREE.Vector3(-0.8, 0.1, 0.6).normalize(), dustAge, 3, 0.7, 0xc9a872, 23);
    }
  }
  for (let i = used; i < wisps.length; i++) wisps[i].visible = false;
}"""

LEGEND = ('<p class="legend">Each move comes three ways from the same mocap: plain Mocap, Anime timing (snaps '
          'into its key poses and holds them, poses pushed 20% further) and Anime, bigger (40%). Side by side plays '
          'the one you pick (right) with the clip in the game now (grey, left); try ¼× speed. Ground lines scroll '
          'at the speed the move really travels. Jump in full replays jump, fall and land the way the game does '
          'from flat ground. Air on/off shows the roll\'s new wisps. Nothing here is uploaded yet.</p>')

REPLACEMENTS = [
    ("<title>Weapon Animation Reel</title>", "<title>Movement Review</title>\n"
     '<meta name="claude:search" content="A 3D review page for a western action game\'s movement clips. '
     'It plays each new mocap-based roll, jump, fall, landing and dash, plain or with anime timing and bigger '
     'poses, beside the clip the game uses now, '
     'on blocky characters, with ground lines scrolling at the move\'s real speed and soft wind wisps on the roll. '
     'Pick a clip, scrub or play it, switch camera views and toggle side by side or the air effect.">'),
    ("<h1>Weapon animation reel</h1>", "<h1>Roll, jump and dash: mocap with anime timing</h1>"),
    ('<p class="legend">Red marks on the timeline are shots, hits and releases. Upper-body clips play over the walk '
     'or the matching aim.</p>', LEGEND),
    ('const GROUPS = ["Rifle","Shotgun","Knife","Saber","Fists","Thrown","Tools"];',
     'const GROUPS = ["Roll","Jump","Dash"];'),
    ('group = "Rifle", hold = 0;', 'group = "Roll", hold = 0, travel = 0, airOn = true;'),
    ("ground.rotation.x = -Math.PI / 2; scene.add(ground);", STAGE_CODE),
    ("const VIEWS = {front: [13, 5, -8], side: [16, 3.8, 0.5], back: [-9, 6.5, 13]};",
     "const VIEWS = {front: [13, 5, -8], side: [16, 3.8, 0.5], back: [-9, 6.5, 13], wide: [30, 6.5, 0.5]};"),
    ('function setView(v) { camera.position.set(...VIEWS[v]); controls.target.set(0, 2.4, 0); controls.update(); }',
     'function setView(v) { camera.position.set(...VIEWS[v]); controls.target.set(0, v === "wide" ? 4.6 : 2.4, 0); controls.update(); }'),
    ("  c.len = c.keys[c.keys.length - 1][0];\n", "  c.len = lenOf(c);\n  if (c.seq) { c.k = []; c.prepared = true; return; }\n"),
    ("  } else sampleInto(c, time, poseBuf);\n", "  } else if (c.seq) return seqPose(c, time);\n  else sampleInto(c, time, poseBuf);\n"),
    ("  drawEffects(clip, localTime(clip, time));\n}",
     "  drawEffects(clip, localTime(clip, time));\n  drawAir(clip, localTime(clip, time));\n  placeLines();\n}"),
    ("  for (const j of ORDER) parts[j].matrix.copy(world[j]);\n", "  placeRigs(world, time);\n"),
    ("let parts = {}, joints = {};", "let parts = {}, joints = {}, parts2 = {}, compare = true;"),
    ('<button data-view="back">Behind</button>',
     '<button data-view="back">Behind</button><button data-view="wide">Wide</button>'
     '<button id="compare" type="button">Side by side: on</button><button id="airbtn" type="button">Air: on</button>'),
    ('  buildRig(); $("status").remove();', '  buildRig(); buildCompareRig(); $("status").remove();'),
    ('  $("tag").textContent = clip.name;', '  $("tag").textContent = compareTag();\n  if (clip.lift) setView("wide"); // the whole jump arc in frame'),
    ("  clip = byName[name]; prepare(clip); t = 0; hold = 0;", "  clip = byName[name]; prepare(clip); t = 0; hold = 0; travel = 0;"),
    ('<span class="len">${c.keys[c.keys.length - 1][0].toFixed(2)} s</span>', '<span class="len">${lenOf(c).toFixed(2)} s</span>'),
    ('t = clip.len * Number(e.target.value) / 1000; hold = 0; });',
     't = clip.len * Number(e.target.value) / 1000; hold = 0; travel = groundX(clip, t); });'),
    ('t = Math.max(0, Math.min(clip.len, t + (e.key === "ArrowRight" ? 1 : -1) / 60)); }',
     't = Math.max(0, Math.min(clip.len, t + (e.key === "ArrowRight" ? 1 : -1) / 60)); travel = groundX(clip, t); }'),
    ("      else { hold += dt; if (hold > 0.7) { t = 0; hold = 0; } }",
     "      else { hold += dt; if (hold > 0.7) { t = 0; hold = 0; travel = 0; } }"),
    ("    if (playing) {\n", "    if (playing) {\n      if (!clip.loop && t < clip.len) travel += groundV(clip, t) * dt * speed;\n"),
    ('localStorage.getItem("reel-clip")', 'localStorage.getItem("realistic-movement-clip")'),
    ('localStorage.setItem("reel-clip", name)', 'localStorage.setItem("realistic-movement-clip", name)'),
    ("  if (!byName[start] || !GROUPS.includes(byName[start].group)) start = shown[0].name;",
     f'  if (start && / after$/.test(start)) start = start.replace(/ after$/, " {build.GAME_STYLE}"); '
     '// saved before the styles came in\n'
     "  if (!byName[start] || !GROUPS.includes(byName[start].group)) start = shown[0].name;"),
    ("  group = byName[start].group; renderTabs(); select(start); resize();",
     '  group = byName[start].group; renderTabs(); select(start); resize(); setView("side");'),
]


def make_page():
    with open(SOURCE_PAGE, encoding="utf-8") as f:
        page = f.read()
    for old, new in REPLACEMENTS:
        if page.count(old) != 1:
            raise SystemExit(f"expected one match for: {old[:70]!r} (found {page.count(old)})")
        page = page.replace(old, new)
    status = 'const status = c => c.pair ? "new, not uploaded" : "live in game";\n'
    page, n = _sub_line(page, "const status = c => ", status)
    page, m = _sub_line(page, '  $("sum").innerHTML = ',
                        '  $("sum").innerHTML = `<b>${shown.length} clips</b> · roll, jump and dashes from NVIDIA '
                        'Kimodo mocap, plain and with anime timing, each beside the clip in the game now · '
                        'nothing uploaded yet`;\n')
    if n != 1 or m != 1:
        raise SystemExit("status or summary line not found")
    with open(os.path.join(HERE, "index.html"), "w", encoding="utf-8", newline="\n") as f:
        f.write(page)
    return len(page)


def _sub_line(page, start, replacement):
    lines = page.splitlines(keepends=True)
    hits = [i for i, line in enumerate(lines) if line.startswith(start)]
    if len(hits) == 1:
        lines[hits[0]] = replacement
    return "".join(lines), len(hits)


if __name__ == "__main__":
    print(f"clips.json: {export()} clips; index.html: {make_page()} bytes")
