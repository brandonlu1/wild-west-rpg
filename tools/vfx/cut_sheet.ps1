<#
  cut_sheet.ps1: cuts the anime effects sheet (art/vfx/source_sheet.png, a
  Higgsfield Z Image render on a flat green background, 2026-11-30) into
  separate transparent PNGs for the game.

  Green is keyed out by how much greener than red/blue a pixel is, and the
  soft edges are un-mixed from the background colour so glows stay white
  instead of going green. Pieces that touch on the sheet are cut apart with
  a feathered edge; the muzzle star's right ray sits inside the flame, so the
  star is rebuilt from its clean left half (it is symmetric).

  Square pieces are for particles and billboards (a ParticleEmitter draws its
  texture on a square); long pieces are for beams, and are saved turned 90
  degrees clockwise (the end that was on the left at the top). Checked in
  Studio 2026-11-30: a Beam lays its texture transposed, the image's height
  running along the beam from Attachment0 (image top) to Attachment1, and
  its width across the beam.

  Usage (PowerShell 5.1):
    powershell -NoProfile -File tools/vfx/cut_sheet.ps1 -Sheet art/vfx/source_sheet.png -OutDir art/vfx
#>
param(
	[Parameter(Mandatory = $true)] [string] $Sheet,
	[Parameter(Mandatory = $true)] [string] $OutDir
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$code = @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

public static class VfxCut {
	static double Clamp(double v, double lo, double hi) { return v < lo ? lo : (v > hi ? hi : v); }

	// BGRA bytes of a bitmap, row after row.
	public static byte[] Load(Bitmap bmp) {
		int w = bmp.Width, h = bmp.Height;
		var data = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
		var px = new byte[w * h * 4];
		for (int y = 0; y < h; y++) Marshal.Copy(data.Scan0 + y * data.Stride, px, y * w * 4, w * 4);
		bmp.UnlockBits(data);
		return px;
	}

	public static Bitmap ToBitmap(byte[] px, int w, int h) {
		var bmp = new Bitmap(w, h, PixelFormat.Format32bppArgb);
		var data = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
		for (int y = 0; y < h; y++) Marshal.Copy(px, y * w * 4, data.Scan0 + y * data.Stride, w * 4);
		bmp.UnlockBits(data);
		return bmp;
	}

	// Mean colour of a patch (the background), as R, G, B.
	public static double[] Mean(byte[] px, int w, int x0, int y0, int size) {
		double r = 0, g = 0, b = 0; int n = 0;
		for (int y = y0; y < y0 + size; y++) for (int x = x0; x < x0 + size; x++) {
			int o = (y * w + x) * 4; b += px[o]; g += px[o + 1]; r += px[o + 2]; n++;
		}
		return new double[] { r / n, g / n, b / n };
	}

	// Keys the green out in place. `lo`/`hi`: how green (as a share of the
	// background's own greenness) a pixel must be to start fading / be gone.
	public static void Key(byte[] px, int w, int h, double bR, double bG, double bB, double lo, double hi) {
		double bgS = bG - Math.Max(bR, bB);
		for (int i = 0; i < w * h; i++) {
			int o = i * 4;
			double B = px[o], G = px[o + 1], R = px[o + 2];
			double s = G - Math.Max(R, B);
			double a = 1 - Clamp((s - lo * bgS) / ((hi - lo) * bgS), 0, 1);
			if (a <= 0.004) { px[o] = 0; px[o + 1] = 0; px[o + 2] = 0; px[o + 3] = 0; continue; }
			double r = Clamp((R - (1 - a) * bR) / a, 0, 255);
			double g = Clamp((G - (1 - a) * bG) / a, 0, 255);
			double b = Clamp((B - (1 - a) * bB) / a, 0, 255);
			g = Math.Min(g, Math.Max(r, b)); // nothing on the sheet is green
			px[o] = (byte)b; px[o + 1] = (byte)g; px[o + 2] = (byte)r; px[o + 3] = (byte)Math.Round(a * 255);
		}
	}

	public static byte[] Crop(byte[] px, int w, int x0, int y0, int cw, int ch) {
		var o = new byte[cw * ch * 4];
		for (int y = 0; y < ch; y++) Buffer.BlockCopy(px, ((y0 + y) * w + x0) * 4, o, y * cw * 4, cw * 4);
		return o;
	}

	// Fades alpha to nothing over the given number of pixels at each edge.
	public static void Feather(byte[] px, int w, int h, int left, int right, int top, int bottom) {
		for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
			double f = 1;
			if (left > 0) f = Math.Min(f, Clamp((double)x / left, 0, 1));
			if (right > 0) f = Math.Min(f, Clamp((double)(w - 1 - x) / right, 0, 1));
			if (top > 0) f = Math.Min(f, Clamp((double)y / top, 0, 1));
			if (bottom > 0) f = Math.Min(f, Clamp((double)(h - 1 - y) / bottom, 0, 1));
			f = f * f * (3 - 2 * f);
			int o = (y * w + x) * 4 + 3;
			px[o] = (byte)Math.Round(px[o] * f);
		}
	}

	// Removes orange bits (stray embers on the dust).
	public static void DropOrange(byte[] px, int w, int h) {
		for (int i = 0; i < w * h; i++) {
			int o = i * 4; int b = px[o], g = px[o + 1], r = px[o + 2];
			if (r > 170 && r - g > 55 && g - b > -10 && b < 120) px[o + 3] = 0;
		}
	}

	// Mean x of the solid pixels in rows y0..y1: the middle of a vertical ray.
	public static double RayX(byte[] px, int w, int y0, int y1) {
		double sx = 0, n = 0;
		for (int y = y0; y <= y1; y++) for (int x = 0; x < w; x++) {
			int a = px[(y * w + x) * 4 + 3]; if (a > 128) { sx += x * a; n += a; }
		}
		return sx / n;
	}

	// Keeps columns 0..cx-1 and mirrors them to the right: width 2*cx.
	public static byte[] MirrorLeft(byte[] px, int w, int h, int cx) {
		int nw = 2 * cx; var o = new byte[nw * h * 4];
		for (int y = 0; y < h; y++) for (int x = 0; x < cx; x++) {
			int src = (y * w + x) * 4;
			Buffer.BlockCopy(px, src, o, (y * nw + x) * 4, 4);
			Buffer.BlockCopy(px, src, o, (y * nw + (nw - 1 - x)) * 4, 4);
		}
		return o;
	}

	// Trims to the visible pixels, adds `pad`, and centres in a square if asked.
	// Returns the new pixels; size in dims[0], dims[1].
	public static byte[] Fit(byte[] px, int w, int h, int pad, bool square, int[] dims) {
		int x0 = w, y0 = h, x1 = -1, y1 = -1;
		for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) if (px[(y * w + x) * 4 + 3] > 6) {
			if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y;
		}
		int cw = x1 - x0 + 1, ch = y1 - y0 + 1;
		int nw = cw + 2 * pad, nh = ch + 2 * pad;
		if (square) { int s = Math.Max(nw, nh); nw = s; nh = s; }
		var o = new byte[nw * nh * 4];
		int ox = (nw - cw) / 2, oy = (nh - ch) / 2;
		for (int y = 0; y < ch; y++) Buffer.BlockCopy(px, ((y0 + y) * w + x0) * 4, o, ((oy + y) * nw + ox) * 4, cw * 4);
		dims[0] = nw; dims[1] = nh;
		return o;
	}
}
'@
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition $code

$src = [System.Drawing.Bitmap]::new((Resolve-Path $Sheet).Path)
$SheetW = $src.Width; $SheetH = $src.Height
$px = [VfxCut]::Load($src)
$src.Dispose()

# The background: the mean of four empty patches.
$patches = @(@(1000, 560), @(1960, 60), @(60, 1090), @(1640, 1040))
$bg = @(0.0, 0.0, 0.0)
foreach ($p in $patches) {
	$m = [VfxCut]::Mean($px, $SheetW, $p[0], $p[1], 24)
	for ($i = 0; $i -lt 3; $i++) { $bg[$i] += $m[$i] / $patches.Count }
}
"background RGB: {0:N0} {1:N0} {2:N0}" -f $bg[0], $bg[1], $bg[2]
[VfxCut]::Key($px, $SheetW, $SheetH, $bg[0], $bg[1], $bg[2], 0.15, 0.7)

New-Item -ItemType Directory -Force $OutDir | Out-Null
$out = (Resolve-Path $OutDir).Path

function Save-Piece([string] $name, [byte[]] $pixels, [int] $w, [int] $h, [int] $pad, [bool] $square) {
	$dims = [int[]]::new(2)
	$fit = [VfxCut]::Fit($pixels, $w, $h, $pad, $square, $dims)
	$bmp = [VfxCut]::ToBitmap($fit, $dims[0], $dims[1])
	if (-not $square) {
		# A beam texture: its left end goes on top, where a Beam starts.
		$bmp.RotateFlip([System.Drawing.RotateFlipType]::Rotate90FlipNone)
	}
	$path = Join-Path $out "$name.png"
	$bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
	"{0,-14} {1}x{2}" -f $name, $bmp.Width, $bmp.Height
	$bmp.Dispose()
}

# Each piece: name, x, y, width, height on the 2048x1152 sheet, feathered
# edges (left, right, top, bottom), square (billboards, particles) or long
# (beams).
function Cut([int] $x, [int] $y, [int] $w, [int] $h) { return , ([VfxCut]::Crop($px, $SheetW, $x, $y, $w, $h)) }

# Muzzle star: rebuilt from its left half.
$sw = 370; $sh = 420
$star = Cut 20 121 $sw $sh
$cx = [int][Math]::Round([VfxCut]::RayX($star, $sw, 12, 70))
$star = [VfxCut]::MirrorLeft($star, $sw, $sh, $cx)
Save-Piece 'muzzle_star' $star (2 * $cx) $sh 12 $true

$p = Cut 378 203 603 248; [VfxCut]::Feather($p, 603, 248, 28, 18, 0, 0)
Save-Piece 'muzzle_blast' $p 603 248 8 $false

$p = Cut 1004 152 366 360; [VfxCut]::Feather($p, 366, 360, 16, 0, 0, 0)
Save-Piece 'impact_burst' $p 366 360 12 $true

$p = Cut 1473 146 419 399
Save-Piece 'shock_ring' $p 419 399 12 $true

$p = Cut 94 668 379 338
Save-Piece 'smoke_puff' $p 379 338 12 $true

$p = Cut 515 694 794 307; [VfxCut]::DropOrange($p, 794, 307)
Save-Piece 'dust_trail' $p 794 307 8 $false

# Round dust is smoke_puff tinted sand in the game; a cloud cut off the
# trail kept a visible fade line.

$p = Cut 1319 817 629 76; [VfxCut]::DropOrange($p, 629, 76)
Save-Piece 'slash_streak' $p 629 76 6 $false

# A preview: every piece on a dark and on a light background.
$names = 'muzzle_star', 'muzzle_blast', 'impact_burst', 'shock_ring', 'smoke_puff', 'dust_trail', 'slash_streak'
$cell = 260
$preview = [System.Drawing.Bitmap]::new($cell * $names.Count, $cell * 2)
$g = [System.Drawing.Graphics]::FromImage($preview)
$g.Clear([System.Drawing.Color]::FromArgb(46, 36, 30))
$g.FillRectangle([System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb(150, 196, 232)), 0, $cell, $preview.Width, $cell)
$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
for ($i = 0; $i -lt $names.Count; $i++) {
	$img = [System.Drawing.Image]::FromFile((Join-Path $out "$($names[$i]).png"))
	$scale = [Math]::Min(($cell - 16) / $img.Width, ($cell - 16) / $img.Height)
	$dw = [int]($img.Width * $scale); $dh = [int]($img.Height * $scale)
	foreach ($row in 0, 1) {
		$g.DrawImage($img, $i * $cell + ($cell - $dw) / 2, $row * $cell + ($cell - $dh) / 2, $dw, $dh)
	}
	$img.Dispose()
}
$g.Dispose()
$previewPath = Join-Path $out 'preview.png'
$preview.Save($previewPath, [System.Drawing.Imaging.ImageFormat]::Png)
$preview.Dispose()
"preview: $previewPath"
