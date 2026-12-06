"""Builds the movement review page from the weapon reel page.

Usage (from the repo root):  python -I tools/animations/movement_review/make_page.py
Reads tools/animations/weapons/review/index.html and writes
tools/animations/movement_review/index.html: the same 3D stage, with the
movement groups, before/after labels, and ground lines that scroll by the
distance the character really travels (clip "ground" from export.py).
"""
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(os.path.dirname(HERE), "weapons", "review", "index.html")
DST = os.path.join(HERE, "index.html")

GROUND_CODE = r"""ground.rotation.x = -Math.PI / 2; scene.add(ground);
// Ground lines that scroll by the distance the character really travels, so
// sliding feet and a tumble that outruns its travel both show.
const LINE_GAP = 1.5, LINE_SPAN = 30;
const lines = [];
for (let i = 0; i < LINE_SPAN / LINE_GAP; i++) {
  const m = new THREE.Mesh(new THREE.BoxGeometry(3.2, 0.03, 0.14), toon(0x8f6a45));
  m.position.y = 0.02; scene.add(m); lines.push(m);
}
function groundV(c, time) { // studs a second the character travels at this moment
  const g = c.ground; if (!g) return 0;
  if (g.kind === "constant") return g.speed;
  const u = time / g.duration; if (u >= 1) return 0;
  return g.kind === "quad" ? g.peak * (1 - u * u) : g.peak * (1 - u) ** g.exp;
}
function groundX(c, time) { // studs travelled since the clip began
  const g = c.ground; if (!g) return 0;
  if (g.kind === "constant") return g.speed * time;
  const u = Math.min(1, time / g.duration);
  return g.kind === "quad" ? g.peak * g.duration * (u - u * u * u / 3)
    : g.peak * g.duration * (1 - (1 - u) ** (g.exp + 1)) / (g.exp + 1);
}
// Side by side: After in full colour on the right, Before muted on the left,
// both playing in step. The ground lines follow the clip picked in the list.
const isAfter = c => / after$/.test(c.name);
function pairOf(c) {
  const n = isAfter(c) ? c.name.replace(/ after$/, " before") : c.name.replace(/ before$/, " after");
  return n !== c.name ? byName[n] || null : null;
}
const muted = c => { const m = v => Math.round(v * 0.5 + 160 * 0.5); return (m((c >> 16) & 255) << 16) | (m((c >> 8) & 255) << 8) | m(c & 255); };
function buildCompareRig() {
  for (const name of ORDER) {
    const m = boxMesh(data.rig.parts[name].size, muted(COLOURS[name]));
    m.matrixAutoUpdate = false; m.visible = false; scene.add(m); parts2[name] = m;
  }
}
const COMPARE_GAP = 2.8; // studs either side of centre, along the run
const OFFSET_AFTER = new THREE.Matrix4().makeTranslation(0, 0, -COMPARE_GAP);
const OFFSET_BEFORE = new THREE.Matrix4().makeTranslation(0, 0, COMPARE_GAP);
function placeRigs(world, time) {
  const other = compare ? pairOf(clip) : null;
  if (!other) {
    for (const j of ORDER) { parts[j].matrix.copy(world[j]); parts2[j].visible = false; }
    return;
  }
  const after = isAfter(clip) ? clip : other, before = isAfter(clip) ? other : clip;
  const wa = solve(pose(after, time));
  for (const j of ORDER) parts[j].matrix.multiplyMatrices(OFFSET_AFTER, wa[j]);
  const wb = solve(pose(before, time));
  for (const j of ORDER) { parts2[j].matrix.multiplyMatrices(OFFSET_BEFORE, wb[j]); parts2[j].visible = true; }
}
function compareTag() { return compare && clip && pairOf(clip) ? "Before (grey, left) · After (right)" : clip ? clip.name : ""; }
document.getElementById("compare").addEventListener("click", e => {
  compare = !compare;
  e.currentTarget.textContent = compare ? "Side by side: on" : "Side by side: off";
  if (clip) $("tag").textContent = compareTag();
});
function placeLines() {
  const show = !!(clip && clip.ground);
  lines.forEach((m, i) => {
    m.visible = show;
    m.position.z = ((((i * LINE_GAP + travel) % LINE_SPAN) + LINE_SPAN) % LINE_SPAN) - LINE_SPAN / 2;
  });
}"""

LEGEND = ('<p class="legend">Side by side plays Before (grey, left) and After (right) together; try ¼× speed. The ground '
          'lines scroll at the speed the clip picked in the list really travels (18 studs a second for runs, the '
          'roll\'s push curve for rolls), so sliding feet and a tumble that outruns its travel both show. Nothing '
          'here is uploaded yet.</p>')

REPLACEMENTS = [
    ("<title>Weapon Animation Reel</title>", "<title>Movement Rebuild Review</title>"),
    ("<h1>Weapon animation reel</h1>", "<h1>Movement rebuild: before and after</h1>"),
    ('<p class="legend">Red marks on the timeline are shots, hits and releases. Upper-body clips play over the walk '
     'or the matching aim.</p>', LEGEND),
    ('const GROUPS = ["Rifle","Shotgun","Knife","Saber","Fists","Thrown","Tools"];',
     'const GROUPS = ["Run","Naruto sprint","Jump","Roll"];'),
    ('group = "Rifle", hold = 0;', 'group = "Run", hold = 0, travel = 0;'),
    ("ground.rotation.x = -Math.PI / 2; scene.add(ground);", GROUND_CODE),
    ("  drawEffects(clip, localTime(clip, time));\n}", "  drawEffects(clip, localTime(clip, time));\n  placeLines();\n}"),
    ("  for (const j of ORDER) parts[j].matrix.copy(world[j]);\n", "  placeRigs(world, time);\n"),
    ("let parts = {}, joints = {};", "let parts = {}, joints = {}, parts2 = {}, compare = true;"),
    ('<button data-view="back">Behind</button>',
     '<button data-view="back">Behind</button><button id="compare" type="button">Side by side: on</button>'),
    ('  buildRig(); $("status").remove();', '  buildRig(); buildCompareRig(); $("status").remove();'),
    ('  $("tag").textContent = clip.name;', '  $("tag").textContent = compareTag();'),
    ("  clip = byName[name]; prepare(clip); t = 0; hold = 0;", "  clip = byName[name]; prepare(clip); t = 0; hold = 0; travel = 0;"),
    ('t = clip.len * Number(e.target.value) / 1000; hold = 0; });',
     't = clip.len * Number(e.target.value) / 1000; hold = 0; travel = groundX(clip, t); });'),
    ('t = Math.max(0, Math.min(clip.len, t + (e.key === "ArrowRight" ? 1 : -1) / 60)); }',
     't = Math.max(0, Math.min(clip.len, t + (e.key === "ArrowRight" ? 1 : -1) / 60)); travel = groundX(clip, t); }'),
    ("    if (playing) {\n", "    if (playing) {\n      travel += groundV(clip, localTime(clip, t)) * dt * speed;\n"),
    ('localStorage.getItem("reel-clip")', 'localStorage.getItem("movement-review-clip")'),
    ('localStorage.setItem("reel-clip", name)', 'localStorage.setItem("movement-review-clip", name)'),
    ("  group = byName[start].group; renderTabs(); select(start); resize();",
     '  group = byName[start].group; renderTabs(); select(start); resize(); setView("side");'),
]

with open(SRC, encoding="utf-8") as f:
    page = f.read()
for old, new in REPLACEMENTS:
    if page.count(old) != 1:
        raise SystemExit(f"expected one match for: {old[:70]!r} (found {page.count(old)})")
    page = page.replace(old, new)
page, n = re.subn(r"const status = c => .*?;\n",
                  'const status = c => (c.label || "").startsWith("After") ? "new, not uploaded" : "live in game";\n', page, count=1)
if n != 1:
    raise SystemExit("status line not found")
page, n = re.subn(r'  \$\("sum"\)\.innerHTML = .*\n',
                  '  $("sum").innerHTML = `<b>${shown.length} clips</b> · four moves rebuilt under the anime movement rules, '
                  'each shown before and after · nothing uploaded yet`;\n', page, count=1)
if n != 1:
    raise SystemExit("summary line not found")
with open(DST, "w", encoding="utf-8") as f:
    f.write(page)
print(DST, len(page))
