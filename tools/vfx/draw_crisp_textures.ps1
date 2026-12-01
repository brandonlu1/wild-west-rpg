# Crisp, glowing textures for Deadeye's Genshin-style pass (user, 2026-12-01:
# "i still want you to use the assumptions but right now its genuinely too
# cartoony. think of the style of VFX in genshin impact"). Clean, sharp
# shapes with a soft glow around them, rather than either flat fills or
# only soft blobs. White with alpha: the colour comes from the tint, the glow
# from LightEmission / Brightness and the scene's Bloom.
#
#   glint.png   256x256  a four-point star glint, thin sharp arms, a bright
#                        core and a faint halo (sparks, the flash)
#   sigil.png   384x384  a geometric charge sigil: two crisp rings, ticks
#                        between them, six diamond nodes and a faint inner glow
#   ring_crisp.png 256x256  a crisp thin ring with a soft glow either side
#                        (shock rings)
#
#   powershell -File tools/vfx/draw_crisp_textures.ps1 [out folder]

param([string]$Out = "tools/vfx/out/deadeye_genshin/tex")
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

# A crisp band: 1 inside [centre - half, centre + half], falling to 0 over
# `soft` (about a pixel and a half), so edges are sharp but not jagged.
function Band($d, $centre, $half, $soft) {
    $e = [math]::Abs($d - $centre) - $half
    if ($e -le 0) { return 1 }
    return [math]::Max(0, 1 - $e / $soft)
}

# Glint: two long arms (across and up) and two short diagonal ones, each a
# thin taper, over a bright core and a faint round halo.
Save-Alpha 256 256 {
    param($x, $y)
    $u = ($x + 0.5) / 128 - 1; $v = ($y + 0.5) / 128 - 1
    $r = [math]::Sqrt($u * $u + $v * $v)
    $arm = 0
    foreach ($pair in @(@($u, $v, 1.0), @($v, $u, 1.0))) {
        $along = [math]::Abs($pair[0]); $across = [math]::Abs($pair[1])
        if ($along -lt 1) {
            $width = 0.05 * [math]::Pow(1 - $along, 1.5) + 0.004
            $arm = [math]::Max($arm, [math]::Pow(1 - $along, 0.8) * (Band $across 0 $width 0.012))
        }
    }
    $p = ($u + $v) * 0.7071; $q = ($u - $v) * 0.7071
    foreach ($pair in @(@($p, $q), @($q, $p))) {
        $along = [math]::Abs($pair[0]) / 0.45; $across = [math]::Abs($pair[1])
        if ($along -lt 1) {
            $width = 0.03 * (1 - $along) + 0.003
            $arm = [math]::Max($arm, 0.7 * (1 - $along) * (Band $across 0 $width 0.012))
        }
    }
    $core = [math]::Exp(-($r * $r) / 0.006)
    $halo = 0.35 * [math]::Exp(-($r * $r) / 0.08)
    $arm + $core + $halo
} "glint.png"

# Sigil: outer ring, inner ring, 36 ticks between them, six diamond nodes on
# the middle circle, and a faint glow filling the inside.
Save-Alpha 384 384 {
    param($x, $y)
    $u = ($x + 0.5) / 192 - 1; $v = ($y + 0.5) / 192 - 1
    $r = [math]::Sqrt($u * $u + $v * $v)
    if ($r -gt 1) { return 0 }
    $px = 1 / 192
    $a = Band $r 0.94 (2.2 * $px) (1.5 * $px)
    $a = [math]::Max($a, (Band $r 0.70 (1.4 * $px) (1.5 * $px)))
    $a = [math]::Max($a, 0.8 * (Band $r 0.62 (0.9 * $px) (1.5 * $px)))
    $ang = [math]::Atan2($v, $u)
    # ticks: short radial bars between the rings
    $tick = 2 * [math]::PI / 36
    $off = ([math]::IEEERemainder($ang, $tick)) * $r # arc distance from the nearest tick's line
    if ($r -gt 0.74 -and $r -lt 0.86) { $a = [math]::Max($a, 0.9 * (Band $off 0 (1.2 * $px) (1.5 * $px))) }
    # six diamonds on r = 0.80
    for ($k = 0; $k -lt 6; $k++) {
        $t = $k * [math]::PI / 3
        $cx = 0.80 * [math]::Cos($t); $cy = 0.80 * [math]::Sin($t)
        $dx = [math]::Abs(($u - $cx) * [math]::Cos($t) + ($v - $cy) * [math]::Sin($t))
        $dy = [math]::Abs(-($u - $cx) * [math]::Sin($t) + ($v - $cy) * [math]::Cos($t))
        $m = $dx / 0.09 + $dy / 0.05
        if ($m -lt 1.08) { $a = [math]::Max($a, [math]::Min(1, (1.08 - $m) / 0.08)) }
    }
    $a + 0.12 * [math]::Max(0, 1 - $r / 0.62)
} "sigil.png"

# Crisp ring with a soft glow either side.
Save-Alpha 256 256 {
    param($x, $y)
    $u = ($x + 0.5) / 128 - 1; $v = ($y + 0.5) / 128 - 1
    $r = [math]::Sqrt($u * $u + $v * $v)
    (Band $r 0.86 (2 / 128) (1.5 / 128)) + 0.4 * [math]::Exp(-[math]::Pow(($r - 0.86) / 0.07, 2))
} "ring_crisp.png"

"drew glint, sigil, ring_crisp in $Out"
