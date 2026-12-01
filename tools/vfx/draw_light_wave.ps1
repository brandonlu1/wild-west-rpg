# Draws Deadeye's light-wave pictures (user, 2026-12-01: "we start with a
# light wave picture. things need to flash, change, adapt ... make every
# piece of the wave switch to a new shape every few frames, so it flashes,
# not bounces").
#
#   wave_1..8   1024x256  the beam's body: a long horizontal energy band,
#                         jagged and wavy, a different silhouette each; the
#                         left and right edges match so it repeats along the beam
#   head_1..4   512x512   the beam's head, facing right, the band coming in
#                         from the left at the same thickness
#   charge_1..5 512x512   the charge ball at the muzzle
#
# Flat fill, three tones (cream 255,250,232 / gold 255,196,80 / amber
# 232,120,32), NO outlines (user: "i dont really like the black borders"),
# transparent background. Deterministic: the same seeds draw the same pictures.
#
#   powershell -File tools/vfx/draw_light_wave.ps1 <out folder>

param([string]$Out = "tools/vfx/out/deadeye_lightwave/art")
Add-Type -AssemblyName System.Drawing
New-Item -ItemType Directory -Force $Out | Out-Null

$CREAM = [System.Drawing.Color]::FromArgb(255, 255, 250, 232)
$GOLD = [System.Drawing.Color]::FromArgb(255, 255, 196, 80)
$AMBER = [System.Drawing.Color]::FromArgb(255, 232, 120, 32)

function New-Canvas($w, $h) {
    $bmp = New-Object System.Drawing.Bitmap $w, $h, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.Clear([System.Drawing.Color]::Transparent)
    return @($bmp, $g)
}

function Fill($g, $color, $points) {
    $brush = New-Object System.Drawing.SolidBrush $color
    $g.FillPolygon($brush, [System.Drawing.PointF[]]$points)
    $brush.Dispose()
}

function P($x, $y) { New-Object System.Drawing.PointF ([single]$x), ([single]$y) }

# A band's edge: half-height at each x, made of whole waves over the width (so
# it repeats seamlessly) plus jags that repeat too.
function Edge($rng, $w, $steps, $base, $amp1, $amp2, $jag, $spikes) {
    $k1 = $rng.Next(2, 5); $k2 = $rng.Next(5, 11)
    $p1 = $rng.NextDouble() * 6.28; $p2 = $rng.NextDouble() * 6.28
    $jags = @(); for ($i = 0; $i -lt $steps; $i++) { $jags += ($rng.NextDouble() * 2 - 1) * $jag }
    $spikeAt = @{}; for ($s = 0; $s -lt $spikes; $s++) { $spikeAt[$rng.Next(1, $steps - 1)] = $rng.NextDouble() * 0.5 + 0.35 }
    $hs = @()
    for ($i = 0; $i -le $steps; $i++) {
        $x = $i / $steps
        $h = $base + $amp1 * [math]::Sin(6.2832 * $k1 * $x + $p1) + $amp2 * [math]::Sin(6.2832 * $k2 * $x + $p2) + $jags[$i % $steps]
        if ($spikeAt.ContainsKey($i % $steps)) { $h += $base * $spikeAt[$i % $steps] }
        $hs += $h
    }
    return ,$hs
}

function Band($g, $color, $w, $mid, $top, $bottom) {
    $steps = $top.Count - 1
    $pts = @()
    for ($i = 0; $i -le $steps; $i++) { $pts += P ($w * $i / $steps) ($mid - $top[$i]) }
    for ($i = $steps; $i -ge 0; $i--) { $pts += P ($w * $i / $steps) ($mid + $bottom[$i]) }
    Fill $g $color $pts
}

# ---- the wave: 8 pictures
for ($n = 1; $n -le 8; $n++) {
    $rng = New-Object System.Random (100 + $n)
    $c = New-Canvas 1024 256; $bmp = $c[0]; $g = $c[1]
    $steps = 64
    $outerT = Edge $rng 1024 $steps 96 10 7 9 5
    $outerB = Edge $rng 1024 $steps 96 10 7 9 5
    $goldT = Edge $rng 1024 $steps 62 8 6 6 3
    $goldB = Edge $rng 1024 $steps 62 8 6 6 3
    $coreT = Edge $rng 1024 $steps 30 6 4 4 0
    $coreB = Edge $rng 1024 $steps 30 6 4 4 0
    Band $g $AMBER 1024 128 $outerT $outerB
    Band $g $GOLD 1024 128 $goldT $goldB
    Band $g $CREAM 1024 128 $coreT $coreB
    $bmp.Save((Join-Path $Out "wave_$n.png"), [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
}

# A lumpy blob round (cx, cy): radius r with jags; `forward` stretches the
# right side out into flames.
function Blob($rng, $cx, $cy, $r, $jag, $spikes, $forward, $boost = 0.5) {
    $pts = @(); $count = 48
    $spikeAt = @{}; for ($s = 0; $s -lt $spikes; $s++) { $spikeAt[$rng.Next(0, $count)] = $rng.NextDouble() * $boost + $boost * 0.6 }
    for ($i = 0; $i -lt $count; $i++) {
        $a = 6.2832 * $i / $count
        $rr = $r * (1 + ($rng.NextDouble() * 2 - 1) * $jag)
        if ($spikeAt.ContainsKey($i)) { $rr *= 1 + $spikeAt[$i] }
        $rr *= 1 + $forward * [math]::Max(0, [math]::Cos($a))
        $pts += P ($cx + $rr * [math]::Cos($a)) ($cy + $rr * [math]::Sin($a))
    }
    return ,$pts
}

# ---- the head: 4 pictures. The band comes in from the left (half-heights
# 150 / 97 / 47 px: the wave's 96 / 62 / 30 of 256, on a head picture shown
# 1.28 times the band's height) into a bulbous head kept inside the picture.
for ($n = 1; $n -le 4; $n++) {
    $rng = New-Object System.Random (200 + $n)
    $c = New-Canvas 512 512; $bmp = $c[0]; $g = $c[1]
    $layers = @(@($AMBER, 150, 140, 0.08, 6), @($GOLD, 97, 105, 0.08, 4), @($CREAM, 47, 68, 0.07, 0))
    foreach ($l in $layers) {
        $half = $l[1]
        Fill $g $l[0] @((P 0 (256 - $half)), (P 240 (256 - $half)), (P 240 (256 + $half)), (P 0 (256 + $half)))
        $blob = Blob $rng (240 + $rng.Next(-10, 10)) (256 + $rng.Next(-6, 6)) $l[2] $l[3] $l[4] 0.12 0.35
        Fill $g $l[0] $blob
    }
    $bmp.Save((Join-Path $Out "head_$n.png"), [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
}

# ---- the charge ball: 5 pictures, a spiky amber star, a lumpy gold ball, a cream core.
for ($n = 1; $n -le 5; $n++) {
    $rng = New-Object System.Random (300 + $n)
    $c = New-Canvas 512 512; $bmp = $c[0]; $g = $c[1]
    $points = $rng.Next(9, 15); $turn = $rng.NextDouble() * 6.28
    $star = @()
    for ($i = 0; $i -lt $points * 2; $i++) {
        $a = $turn + 3.1416 * $i / $points
        $r = if ($i % 2 -eq 0) { 200 + $rng.Next(-30, 50) } else { 125 + $rng.Next(-15, 15) }
        $star += P (256 + $r * [math]::Cos($a)) (256 + $r * [math]::Sin($a))
    }
    Fill $g $AMBER $star
    Fill $g $GOLD (Blob $rng 256 256 120 0.12 5 0)
    Fill $g $CREAM (Blob $rng 256 256 70 0.1 0 0)
    $bmp.Save((Join-Path $Out "charge_$n.png"), [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
}
"drew 8 waves, 4 heads, 5 charge balls in $Out"
