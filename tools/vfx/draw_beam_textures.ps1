# Soft energy textures for the realistic Deadeye (user, 2026-12-01: "can we
# make it more realistic? its so cartoony right now"). White with soft alpha
# falloff: the colour comes from the Beam/Billboard tint, the glow from
# LightEmission and the scene's Bloom.
#
#   beam_core.png  128x256  a Beam texture: Beams lay a texture transposed,
#                           so X runs ACROSS the beam (bright middle, soft
#                           edges) and Y ALONG it (faint streaks that tile,
#                           for TextureSpeed to scroll)
#   beam_halo.png  128x256  the same, much softer and wispier, for the halo
#   glow.png       256x256  a soft radial glow (charge core, flash, head)
#   ring.png       256x256  a thin soft ring (shock rings)
#
#   powershell -File tools/vfx/draw_beam_textures.ps1 <out folder>

param([string]$Out = "tools/vfx/out/deadeye_real/tex")
Add-Type -AssemblyName System.Drawing
New-Item -ItemType Directory -Force $Out | Out-Null

function Save-Alpha($w, $h, [scriptblock]$alphaAt, $name) {
    $bmp = New-Object System.Drawing.Bitmap $w, $h, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $rect = New-Object System.Drawing.Rectangle 0, 0, $w, $h
    $data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::WriteOnly, $bmp.PixelFormat)
    $bytes = New-Object byte[] ($w * $h * 4)
    for ($y = 0; $y -lt $h; $y++) {
        for ($x = 0; $x -lt $w; $x++) {
            $a = & $alphaAt $x $y
            if ($a -lt 0) { $a = 0 } elseif ($a -gt 1) { $a = 1 }
            $i = ($y * $w + $x) * 4
            $bytes[$i] = 255; $bytes[$i + 1] = 255; $bytes[$i + 2] = 255; $bytes[$i + 3] = [byte][math]::Round($a * 255)
        }
    }
    [System.Runtime.InteropServices.Marshal]::Copy($bytes, 0, $data.Scan0, $bytes.Length)
    $bmp.UnlockBits($data)
    $bmp.Save((Join-Path $Out $name), [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
}

# Streaks that tile along Y: a sum of sines with whole periods over the height,
# their phase depending on x so the streaks run along the beam.
function Streaks($x, $y, $w, $h, $seed) {
    $u = $x / $w; $v = $y / $h
    $s = 0.5 * [math]::Sin(6.2832 * (3 * $v) + 13 * $u + $seed) + 0.3 * [math]::Sin(6.2832 * (7 * $v) + 29 * $u + 2 * $seed) + 0.2 * [math]::Sin(6.2832 * (13 * $v) + 51 * $u)
    return $s
}

Save-Alpha 128 256 {
    param($x, $y)
    $d = [math]::Abs(($x + 0.5) / 128 * 2 - 1)
    $base = [math]::Pow([math]::Max(0, 1 - $d), 1.6)
    $base * (0.88 + 0.12 * (Streaks $x $y 128 256 1))
} "beam_core.png"

Save-Alpha 128 256 {
    param($x, $y)
    $d = ($x + 0.5) / 128 * 2 - 1
    $base = [math]::Exp(-($d * $d) / 0.16) * 0.9
    $base * (0.7 + 0.3 * (Streaks $x $y 128 256 4))
} "beam_halo.png"

Save-Alpha 256 256 {
    param($x, $y)
    $dx = ($x + 0.5) / 128 - 1; $dy = ($y + 0.5) / 128 - 1
    $r = [math]::Sqrt($dx * $dx + $dy * $dy)
    if ($r -ge 1) { 0 } else { [math]::Pow(1 - $r, 2.2) + 0.6 * [math]::Exp(-($r * $r) / 0.02) }
} "glow.png"

Save-Alpha 256 256 {
    param($x, $y)
    $dx = ($x + 0.5) / 128 - 1; $dy = ($y + 0.5) / 128 - 1
    $r = [math]::Sqrt($dx * $dx + $dy * $dy)
    [math]::Exp(-[math]::Pow(($r - 0.8) / 0.07, 2))
} "ring.png"

"drew beam_core, beam_halo, glow, ring in $Out"
