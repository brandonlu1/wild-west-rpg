# Draws the anime hit and muzzle flipbooks: flat colour, three tones plus the
# ink outline, no gradients, no see-through (user's VFX rules, 2026-11-30 and
# 12-01). Each effect is a few distinct drawings shown one after another and
# then cut off, the way anime hit sparks are drawn.
#
#   impact_sheet.png       1024x1024, 2x2 frames: the hit burst on a body
#   muzzle_star_sheet.png  1024x1024, 2x2 frames: the star on the barrel
#   muzzle_flame.png       256x640, standing up: the flame along the barrel
#                          (a Beam lays its texture transposed: the image's
#                          top goes at the muzzle, see VfxArt)
#
# Frames in a sheet read left to right, top to bottom. Same seed, same art.
# Run: powershell -File tools/vfx/draw_hit_art.ps1 [out folder]

param([string]$Out = "$PSScriptRoot\out\hit_art", [switch]$Outline)

# The user didn't like the black borders (2026-12-01), so the ink outline is
# off unless -Outline is passed; the tones alone shape the drawings.

Add-Type -AssemblyName System.Drawing
New-Item -ItemType Directory -Force $Out | Out-Null

$light = [System.Drawing.Color]::FromArgb(255, 255, 250, 232) # cream
$mid = [System.Drawing.Color]::FromArgb(255, 255, 196, 80)    # gold
$dark = [System.Drawing.Color]::FromArgb(255, 255, 100, 16)   # hot orange
$ink = [System.Drawing.Color]::FromArgb(255, 30, 22, 16)
$rng = New-Object System.Random 17

function Rand([double]$a, [double]$b) { $a + ($b - $a) * $rng.NextDouble() }

function Canvas([int]$w, [int]$h) {
    $bmp = New-Object System.Drawing.Bitmap $w, $h, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.Clear([System.Drawing.Color]::Transparent)
    return @($bmp, $g)
}

# A filled shape with the ink line round it (the pen is drawn first, so half
# its width shows outside the fill).
function Shape($g, [System.Drawing.PointF[]]$pts, $fill, [double]$inkWidth) {
    if ($Outline -and $inkWidth -gt 0) {
        $pen = New-Object System.Drawing.Pen $ink, ([single]$inkWidth)
        $pen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
        $g.DrawPolygon($pen, $pts); $g.FillPolygon((New-Object System.Drawing.SolidBrush $ink), $pts)
        $pen.Dispose()
    }
    $g.FillPolygon((New-Object System.Drawing.SolidBrush $fill), $pts)
}

# A spiky star: `n` points, each tip `outer` times 0.65..1 (jitter), valleys at `inner`.
function Star([double]$cx, [double]$cy, [int]$n, [double]$outer, [double]$inner, [double]$rot, [double]$jitter) {
    $pts = New-Object System.Collections.Generic.List[System.Drawing.PointF]
    for ($i = 0; $i -lt 2 * $n; $i++) {
        $a = $rot + $i * [Math]::PI / $n + (Rand (-0.08) 0.08)
        $r = if ($i % 2 -eq 0) { $outer * (1 - $jitter * $rng.NextDouble()) } else { $inner }
        $pts.Add((New-Object System.Drawing.PointF ([single]($cx + $r * [Math]::Cos($a))), ([single]($cy + $r * [Math]::Sin($a)))))
    }
    return $pts.ToArray()
}

# A four-point star with four short points between (the muzzle star).
function Cross([double]$cx, [double]$cy, [double]$long, [double]$short, [double]$inner, [double]$rot) {
    $pts = New-Object System.Collections.Generic.List[System.Drawing.PointF]
    for ($i = 0; $i -lt 16; $i++) {
        $a = $rot + $i * [Math]::PI / 8
        $r = if ($i % 4 -eq 0) { $long } elseif ($i % 2 -eq 0) { $short } else { $inner }
        $pts.Add((New-Object System.Drawing.PointF ([single]($cx + $r * [Math]::Cos($a))), ([single]($cy + $r * [Math]::Sin($a)))))
    }
    return $pts.ToArray()
}

# A thin spike pointing outward from the middle: base at `from`, tip at `to`.
function Spike([double]$cx, [double]$cy, [double]$angle, [double]$from, [double]$to, [double]$width) {
    $c = [Math]::Cos($angle); $s = [Math]::Sin($angle)
    $px = -$s * $width / 2; $py = $c * $width / 2
    return [System.Drawing.PointF[]]@(
        (New-Object System.Drawing.PointF ([single]($cx + $c * $from + $px)), ([single]($cy + $s * $from + $py))),
        (New-Object System.Drawing.PointF ([single]($cx + $c * $to)), ([single]($cy + $s * $to))),
        (New-Object System.Drawing.PointF ([single]($cx + $c * $from - $px)), ([single]($cy + $s * $from - $py)))
    )
}

function Save($pair, [string]$name) {
    $pair[1].Dispose(); $pair[0].Save((Join-Path $Out $name), [System.Drawing.Imaging.ImageFormat]::Png); $pair[0].Dispose()
}

# ---------------------------------------------------------------- hit burst
$sheet = Canvas 1024 1024; $g = $sheet[1]
# 1: the full burst
Shape $g (Star 256 256 11 236 96 0 0.35) $dark 22
Shape $g (Star 256 256 11 170 74 0.3 0.3) $mid 0
Shape $g (Star 256 256 8 104 62 0.1 0.2) $light 0
# 2: it opens: a light core, spikes split away from it
$cx = 768; $cy = 256
Shape $g (Star $cx $cy 9 96 66 0.2 0.2) $light 16
for ($i = 0; $i -lt 12; $i++) {
    $a = $i * 2 * [Math]::PI / 12 + (Rand (-0.12) 0.12)
    Shape $g (Spike $cx $cy $a 112 (Rand 200 246) (Rand 24 34)) $(if ($i % 2) { $mid } else { $dark }) 12
}
# 3: shards flying out, a broken ring
$cx = 256; $cy = 768
$inkPen = New-Object System.Drawing.Pen $ink, 26; $ringPen = New-Object System.Drawing.Pen $mid, $(if ($Outline) { 13 } else { 20 })
for ($k = 0; $k -lt 5; $k++) {
    $start = $k * 72 + (Rand 0 14)
    if ($Outline) { $g.DrawArc($inkPen, $cx - 172, $cy - 172, 344, 344, [single]$start, 46) }
    $g.DrawArc($ringPen, $cx - 172, $cy - 172, 344, 344, [single]$start, 46)
}
for ($i = 0; $i -lt 10; $i++) {
    $a = $i * 2 * [Math]::PI / 10 + (Rand (-0.2) 0.2); $r = Rand 190 214
    Shape $g (Spike $cx $cy $a $r ($r + (Rand 36 60)) (Rand 14 20)) $(if ($i % 2) { $light } else { $dark }) 10
}
# 4: last slivers at the edge
$cx = 768; $cy = 768
for ($i = 0; $i -lt 7; $i++) {
    $a = $i * 2 * [Math]::PI / 7 + (Rand (-0.25) 0.25); $r = Rand 214 228
    Shape $g (Spike $cx $cy $a $r ($r + (Rand 22 34)) 10) $light 8
}
Save $sheet "impact_sheet.png"

# ---------------------------------------------------------------- muzzle star
$sheet = Canvas 1024 1024; $g = $sheet[1]
# 1: the big four-point star
Shape $g (Cross 256 256 236 112 52 0) $dark 22
Shape $g (Cross 256 256 160 76 36 0) $mid 0
Shape $g (Cross 256 256 92 44 24 0) $light 0
# 2: turned half a point, longer and thinner
Shape $g (Cross 768 256 246 92 38 ([Math]::PI / 4)) $mid 20
Shape $g (Cross 768 256 150 56 26 ([Math]::PI / 4)) $light 0
# 3: smaller star, shards round it
Shape $g (Cross 256 768 140 60 30 0.2) $light 16
for ($i = 0; $i -lt 6; $i++) {
    $a = $i * 2 * [Math]::PI / 6 + 0.5; $r = Rand 166 186
    Shape $g (Spike 256 768 $a $r ($r + (Rand 34 52)) 16) $(if ($i % 2) { $mid } else { $dark }) 10
}
# 4: a last tiny cross and four slivers
Shape $g (Cross 768 768 84 30 16 0.6) $light 12
for ($i = 0; $i -lt 4; $i++) {
    $a = $i * [Math]::PI / 2 + 0.2; Shape $g (Spike 768 768 $a 150 190 10) $light 8
}
Save $sheet "muzzle_star_sheet.png"

# ---------------------------------------------------------------- muzzle flame
# Standing up: narrow at the top (the barrel), three tongues at the bottom.
function Flame([double]$sx, [double]$sy) {
    $raw = @(@(110, 0), @(146, 0), @(190, 140), @(225, 300), @(215, 420), @(240, 520), @(172, 470), @(152, 560),
        @(128, 636), @(104, 560), @(84, 470), @(16, 520), @(41, 420), @(31, 300), @(66, 140))
    $pts = foreach ($p in $raw) { New-Object System.Drawing.PointF ([single](128 + ($p[0] - 128) * $sx)), ([single](2 + $p[1] * $sy)) }
    return [System.Drawing.PointF[]]$pts
}
$flame = Canvas 256 640; $g = $flame[1]
Shape $g (Flame 0.93 0.985) $dark 18
Shape $g (Flame 0.62 0.8) $mid 0
Shape $g (Flame 0.3 0.55) $light 0
Save $flame "muzzle_flame.png"

"drew impact_sheet.png, muzzle_star_sheet.png, muzzle_flame.png in $Out"
