"""Draw the glass UI's pictures and write the table the game reads them from.

The look is version A of the menu shell (fantasy glass, user's pick 2026-12-13) and the HUD drawn in it:
https://claude.ai/artifact/EZzyAvbqSpex2H845zF7qr and https://claude.ai/artifact/R8Ke1QC5D6tAGhCSViZHzR.

  python -E -P tools/ui/draw_glass.py draw [picture ...]
      writes art/ui/glass/*.png (needs Chrome or Edge for the line icons); naming pictures (floor, notices...)
      writes only those, so the others keep matching their uploads
  python -E -P tools/ui/draw_glass.py luau
      writes Client/Ui/GlassArt.luau from art/ui/glass/uploaded.json ({"<png stem>": asset id})

Every picture is white on transparent, so the game tints it with ImageColor3. The 9-slice ones are drawn at 2x:
SliceScale 0.5 shows them at their true size. One shape family per corner size, since the radii differ at the
top-left and bottom-right (big) from the other two (small), which UICorner can't draw:
  plate   14 / 4 px: HUD plates, slots, tabs, buttons
  window  40 / 12 px: the menu window
Each family has a fill, a rim (the 1.5 px outline, also used thinner as the inner edge light) and a glow (the
blurred shape with the shape cut out, as a CSS box-shadow paints only outside its box).
The atlas holds what is never 9-sliced: the line icons (the HUD canvas's, rendered by headless Chrome from
their SVG paths so they match the mock exactly), the needle stars, a round glow, a vignette, the window's
corner folds and an ink wash. The inventory page's item icons have a sheet of their own (items): the atlas has
no room left, and a new item icon then re-uploads only that sheet. The Map page's icons are a third (mapicons).
The floor sheet holds a stage's floor (the popups' item stages): an ellipse ring and its shade, drawn at the
ring's own shape, since a stretched circle would thin its line at the top and bottom.
The HUD's later pieces (the clock, the tool wheel) have a fifth icon sheet (hudicons).
"""
import json
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

REPO = Path(__file__).resolve().parents[2]
OUT = REPO / "art" / "ui" / "glass"
UPLOADED = OUT / "uploaded.json"
LUAU = REPO / "src" / "StarterPlayer" / "StarterPlayerScripts" / "Client" / "Ui" / "GlassArt.luau"
BROWSERS = (Path("C:/Program Files/Google/Chrome/Application/chrome.exe"),
            Path("C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe"))

MID = 8  # 2x px: the stretchable middle of every 9-slice
RIM = 3  # 2x px: the 1.5 px outline


@dataclass(frozen=True)
class Shape:
    """A rounded box whose top-left and bottom-right corners are `big` and the other two `small` (2x px)."""
    name: str
    big: int
    small: int
    glow_sigma: int  # 2x px; a CSS box-shadow blur of b is a Gaussian of sigma b / 2

    @property
    def size(self):
        return 2 * self.big + MID

    @property
    def glow_pad(self):
        return 3 * self.glow_sigma

    @property
    def glow_corner(self):
        return self.glow_pad + self.big

    @property
    def glow_size(self):
        return 2 * self.glow_corner + MID


PLATE = Shape("plate", big=28, small=8, glow_sigma=16)
WINDOW = Shape("window", big=80, small=24, glow_sigma=46)
SHAPES = (PLATE, WINDOW)

# ---------------------------------------------------------------- the atlas

ATLAS_SIZE = 1024
ICON_CELL = 96  # px per icon; drawn on a 24-unit grid, so 4 px a unit
ICON_COLUMNS = 6
ICON_STROKE = 1.7  # units, as on the HUD canvas
SPRITE_SIZE = 192
SPRITES_AT = (576, 0)  # the three needle stars, stacked down one column
ROUND_GLOW_AT, ROUND_GLOW_DISC, ROUND_GLOW_SIGMA = (768, 0), 128, 16
VIGNETTE_AT, VIGNETTE_SIZE = (768, 768), 256  # a corner to itself: its edges are solid
FOLDS_AT, FOLDS_SIZE, FOLDS_STROKE = (0, 584), (380, 260), 1.2  # 1x: the PC window's fold box
INK_AT, INK_SIZE = (400, 584), 128
FLOOR_SIZE = (608, 80)  # 2x: a stage's floor (300 x 38 on PC; the others are this shape within a fifth)
FLOOR_STROKE = 2.0  # px: 1 px on screen
FLOOR_GAP = 16  # between the ring and the shade on their sheet
# Filtering reads past a region's edge, further when drawn small (mipmaps), so nothing else may show this close.
BLEED_RING = 4  # px: covers a picture drawn at half size or bigger
BLEED_ALPHA = 16  # of 255; fainter than this past an edge doesn't show
# The HUD canvas's ink wash behind floating words: radial-gradient(closest-side, .55, .26 at 60%, clear).
INK_STOPS = ((0.0, 1.0), (0.6, 0.26 / 0.55), (1.0, 0.0))
# Two arcs sweeping across a big corner, as on the item card: cubic Beziers in fractions of the fold box.
FOLD_ARCS = (
    ((0.926, -0.02), (0.705, 0.27), (0.395, 0.615), (-0.02, 0.823)),
    ((0.79, -0.02), (0.62, 0.2), (0.368, 0.46), (-0.02, 0.577)),
)

# The HUD canvas's line icons (24-unit grid, round strokes) plus the menu's tab icons. Order fixes the atlas.
ICONS = {
    "inventory": ('<path d="M9.2 4.4h5.6l-1.2 2.8h-3.2z"/><path d="M10.2 7.2C6.6 8.6 4.8 11.6 4.8 14.6c0 3.4 2.9 5.6'
                  ' 7.2 5.6s7.2-2.2 7.2-5.6c0-3-1.8-6-5.4-7.4"/><path d="M9.4 11.2h5.2"/>'),
    "character": '<circle cx="12" cy="8" r="3.5"/><path d="M5 20c.6-3.8 3.4-6.2 7-6.2s6.4 2.4 7 6.2"/>',
    "skills": '<path d="M12 2.8Q12.8 11.2 21.2 12Q12.8 12.8 12 21.2Q11.2 12.8 2.8 12Q11.2 11.2 12 2.8z"/>',
    "quests": '<path d="M12 3.2l8.8 8.8-8.8 8.8L3.2 12z"/><path d="M12 8v4.6"/><path d="M12 15.8v.1"/>',
    "map": '<path d="M4 6.6l5.2-2 5.6 2 5.2-2v12.8l-5.2 2-5.6-2-5.2 2z"/><path d="M9.2 4.6v12.8M14.8 6.6v12.8"/>',
    "posse": ('<circle cx="9" cy="8.4" r="3"/><path d="M3.4 19.4c.5-3.4 2.8-5.4 5.6-5.4s5.1 2 5.6 5.4"/>'
              '<circle cx="16.4" cy="9.2" r="2.5"/><path d="M15.8 13.8c2.6.1 4.4 2 4.9 5.2"/>'),
    "store": '<path d="M5.4 8.4h13.2l-1 11.2H6.4z"/><path d="M9 8.4V7a3 3 0 0 1 6 0v1.4"/>',
    "gazette": ('<path d="M5 5h11v14H6.6A1.6 1.6 0 0 1 5 17.4z"/><path d="M16 9h3v8.4a1.6 1.6 0 0 1-3.2 0"/>'
                '<path d="M8 8.6h5M8 11.6h5M8 14.6h3"/>'),
    "settings": ('<path d="M4.5 7.5h8.4M17.5 7.5h2M4.5 16.5h2.4M11 16.5h8.5"/><circle cx="15.2" cy="7.5" r="2.2"/>'
                 '<circle cx="8.8" cy="16.5" r="2.2"/>'),
    "crafting": '<path d="M14.2 3.6l6.2 6.2-2.4 2.4-6.2-6.2z"/><path d="M14.6 9.4L4.8 19.2"/>',
    "revolver": ('<path d="M13.6 8.3h7.8v2.1h-7.8"/><rect x="9.4" y="7.3" width="4.2" height="4.6" rx="1.1"/>'
                 '<path d="M9.4 8.3H7.5L6.1 6.6"/>'
                 '<path d="M7.5 8.3c.2 2.4-.5 4.6-1.7 6.8l-1.1 2.5c-.4.9.2 1.9 1.2 1.9h1.5c.6 0 1-.4 1.2-.9l1.1-4.2'
                 'c.2-.8.8-1.4 1.6-1.6"/><path d="M10.6 11.9c0 1.5 1 2.5 2.4 2.5"/>'),
    "rifle": ('<path d="M2.4 13.7l6.2-2.7v2.4l-5.5 2.5z"/><path d="M8.6 10.6h3.8v2.8H8.6z"/>'
              '<path d="M12.4 10.6h9.2v1.4h-9.2"/><path d="M12.4 13h6.8"/>'
              '<path d="M9.4 13.4c-.2 1.5.4 2.5 1.6 2.5s1.7-1 1.2-2.5"/><path d="M19.6 10.6V9.6"/>'),
    "shotgun": ('<path d="M2.4 13.7l6.2-2.7v2.4l-5.5 2.5z"/><path d="M8.6 10.4h3.6v3H8.6z"/>'
                '<path d="M12.2 10.2h9.4M12.2 12.4h9.4"/><path d="M9.4 13.4c-.2 1.5.4 2.5 1.6 2.5s1.7-1 1.2-2.5"/>'),
    "knife": ('<path d="M12.6 11.4l7.6-7.6c.6 3.6-.6 7.4-4.4 10.6l-1.4.4z"/><path d="M10.4 10.4l4.6 4.6"/>'
              '<path d="M11.8 13.6l-6.4 6.4c-.6.6-1.6.6-2.2 0s-.6-1.6 0-2.2l6.4-6.4"/>'),
    "dynamite": ('<rect x="3.2" y="11.4" width="12.6" height="6.2" rx="1.6"/><path d="M7.4 11.4v6.2M11.6 11.4v6.2"/>'
                 '<path d="M15.8 14.5c2.6 0 3.4-1.6 3.4-4.2"/><path d="M19.2 5v1.3M19.2 8.4v1.3M17 7.3h1.3M20.1 7.3h1.3"/>'),
    "brand": ('<circle cx="12" cy="12" r="8.6"/>'
              '<path d="M12 6.4Q12.5 11.5 17.6 12Q12.5 12.5 12 17.6Q11.5 12.5 6.4 12Q11.5 11.5 12 6.4z"/>'),
    "dash": '<path d="M3.4 8h6.4M2.4 12h7.4M3.4 16h6.4"/><path d="M13.4 6.4L19 12l-5.6 5.6"/>',
    "roll": '<path d="M18.8 13.4a7 7 0 1 1-1.9-6.3"/><path d="M17.4 3.6v3.8h-3.8"/><circle cx="12" cy="12.6" r="1.6"/>',
    "reload": ('<path d="M18.6 9.4A7.2 7.2 0 0 0 6 7.6"/><path d="M5.2 4.4v3.8H9"/>'
               '<path d="M5.4 14.6A7.2 7.2 0 0 0 18 16.4"/><path d="M18.8 19.6v-3.8H15"/>'),
    "aim": '<circle cx="12" cy="12" r="6.4"/><path d="M12 2.8v4.2M12 17v4.2M2.8 12H7M17 12h4.2"/>',
    "sprint": '<path d="M4.4 6.2L10.2 12l-5.8 5.8M11.8 6.2l5.8 5.8-5.8 5.8"/>',
    "crouch": '<path d="M6 7.6l6 6 6-6"/><path d="M5 18.4h14"/>',
    "talk": '<path d="M4.4 6.2h15.2v9.4h-7.4l-4.2 3.6v-3.6H4.4z"/><path d="M8.4 10.8h7.2"/>',
    "coin": ('<circle cx="12" cy="12" r="8.6"/><path d="M14.7 9.3c-.6-.9-1.6-1.4-2.7-1.4-1.5 0-2.6.8-2.6 2 0 1.3 1.1'
             ' 1.7 2.6 2.1s2.8.9 2.8 2.2c0 1.2-1.2 2-2.8 2-1.2 0-2.3-.5-2.9-1.4M12 6.1v1.8M12 16.3v1.6"/>'),
    "eagle": ('<circle cx="12" cy="12" r="8.6"/><path d="M6.4 10c2.1.1 3.8 1.2 5.6 3.5 1.8-2.3 3.5-3.4 5.6-3.5-.8 2.3'
              '-2.5 3.7-4.6 4.1L12 16.4l-1-2.3c-2.1-.4-3.8-1.8-4.6-4.1z"/><path d="M12 8.2v.1"/>'),
    "warn": '<path d="M12 3.6l9.2 16H2.8z"/><path d="M12 9.6v4.6"/><path d="M12 17.2v.1"/>',
    "window": '<path d="M4 5.6h16v12.8H4z"/><path d="M4 9.4h16"/><path d="M7 7.5h.1M9.4 7.5h.1"/>',
    "check": '<path d="M5 12.6l4.4 4.4L19 7.4"/>',
    "bullets": ('<path d="M6.4 9.6c0-2.6 1-4.6 2.2-5.6 1.2 1 2.2 3 2.2 5.6v9.6H6.4z"/>'
                '<path d="M13.2 9.6c0-2.6 1-4.6 2.2-5.6 1.2 1 2.2 3 2.2 5.6v9.6h-4.4z"/>'),
    "heart": ('<path d="M12 20.2s-7.6-4.6-7.6-10.2c0-2.6 1.9-4.5 4.3-4.5 1.5 0 2.7.8 3.3 2 .6-1.2 1.8-2 3.3-2 2.4 0'
              ' 4.3 1.9 4.3 4.5 0 5.6-7.6 10.2-7.6 10.2z"/>'),
    "bolt": '<path d="M13.4 2.6L5.8 13.4h5.4l-.8 8 7.8-11.2h-5.6z"/>',
    "horseshoe": ('<path d="M7.2 20c-2-1.8-3.2-4.6-3.2-7.8C4 7.6 7.6 4.2 12 4.2s8 3.4 8 8c0 3.2-1.2 6-3.2 7.8"/>'
                  '<path d="M5 20h4M15 20h4"/><path d="M6.6 12.2h.1M17.3 12.2h.1M8.4 7.8h.1M15.6 7.8h.1"/>'),
    "bleed": '<path d="M12 3.4c3 4.2 5.8 7.6 5.8 10.8a5.8 5.8 0 0 1-11.6 0c0-3.2 2.8-6.6 5.8-10.8z"/>',
    "venom": ('<path d="M4.4 7.4c2.4 1.9 4.9 2.8 7.6 2.8s5.2-.9 7.6-2.8"/>'
              '<path d="M7.8 9.2l1.4 6.6 1.3-5.9M13.5 9.9l1.3 5.9 1.4-6.6"/><path d="M9.2 19v.1M14.8 19v.1"/>'),
    "rested": '<path d="M15.6 4.2a8 8 0 1 0 4.2 14.2A8.8 8.8 0 0 1 15.6 4.2z"/>',
    "tool": '<path d="M4.4 9.4C7.6 5.6 16.4 5.6 19.6 9.4"/><path d="M12 6.6V20.2"/>',
}
FILLED = {"heart", "bolt", "arrow"}  # solid shapes

# The inventory page canvas's icons (https://claude.ai/artifact/MX9mt6dcdsignQfpjmXTuz), on the items sheet.
ITEM_ICONS = {
    "hat": ('<path d="M3 15.2c2 1.7 5.2 2.6 9 2.6s7-.9 9-2.6c-.6-1-1.7-1.6-3-1.7L16.6 7c-.2-1-1.2-1.6-2.2-1.2'
            'L12 6.6l-2.4-.8c-1-.4-2 .2-2.2 1.2L6 13.5c-1.3.1-2.4.7-3 1.7z"/><path d="M6.2 13.4c3.6 1.2 8 1.2 11.6 0"/>'),
    "shirt": ('<path d="M8.5 4L4 6.5 5.8 11l2-.8V20h8.4v-9.8l2 .8L20 6.5 15.5 4c-.6 1.6-1.9 2.4-3.5 2.4'
              'S9.1 5.6 8.5 4z"/>'),
    "pants": '<path d="M7 4h10l1 16h-4.4L12 9.5 10.4 20H6z"/><path d="M7 7h10"/>',
    "boot": '<path d="M8 3.5h7v10.2l3.4 1.9c1.2.7 1.8 1.6 1.8 2.9v.7H13l-1.4-1.7H8z"/><path d="M8 7h7"/>',
    "glove": ('<path d="M8 20v-4l-2.8-3.6c-.7-1 .5-2.2 1.6-1.4L9 13V5.6c0-1.4 2-1.4 2 0V10V4.6c0-1.4 2-1.4 2 0V10'
              'V5.4c0-1.4 2-1.4 2 0V11V7.4c0-1.4 2-1.4 2 0V15l-1.5 5z"/>'),
    "tonic": '<path d="M10 3.5h4v3l2.2 3V20H7.8V9.5l2.2-3z"/><path d="M7.8 12.5h8.4M7.8 16.5h8.4"/>',
    "ore": ('<path d="M4 16.5L7.5 8l5-3.5L18.5 9l1.5 7.5-5 3.5H8z"/>'
            '<path d="M7.5 8l4.5 4.5 6.5-3.5M12 12.5L8 20M12 12.5l3 7.5"/>'),
    "pelt": ('<path d="M8.5 4c1.2 1.4 5.8 1.4 7 0l1.2 3.2 3.6-.6-1.8 4v3l1.8 4.2-4-.7c-1.2 3.4-7.4 3.4-8.6 0'
             'l-4 .7 1.8-4.2v-3l-1.8-4 3.6.6z"/>'),
    "shard": '<path d="M12 2.8l5 7.5-5 11-5-11z"/><path d="M7 10.3h10M12 2.8v18.5"/>',
    "parts": ('<circle cx="12" cy="12" r="6"/><circle cx="12" cy="12" r="2.4"/><path d="M12 3v3M12 18v3M3 12h3'
              'M18 12h3M5.6 5.6l2.1 2.1M16.3 16.3l2.1 2.1M18.4 5.6l-2.1 2.1M7.7 16.3l-2.1 2.1"/>'),
    "lantern": ('<path d="M9 7h6l1.5 3v6.5L15 20H9l-1.5-3.5V10z"/><path d="M9.5 7c0-5 5-5 5 0"/>'
                '<path d="M12 11c2 2.2 1.2 4.5 0 4.5S10 13.2 12 11z"/>'),
    "lock": '<rect x="6" y="10.5" width="12" height="9" rx="2"/><path d="M8.5 10.5V8a3.5 3.5 0 0 1 7 0v2.5"/>',
    "search": '<circle cx="10.5" cy="10.5" r="6"/><path d="M15 15l5.5 5.5"/>',
    "sort": '<path d="M4 7h16M7 12h10M10 17h4"/>',
    "shield": '<path d="M12 3l7.5 3v5.5c0 4.6-3.1 8-7.5 9.5-4.4-1.5-7.5-4.9-7.5-9.5V6z"/>',
    "left": '<path d="M14.5 5.5L8 12l6.5 6.5"/>',
    "right": '<path d="M9.5 5.5L16 12l-6.5 6.5"/>',
}

# The Map page canvas's icons (https://claude.ai/artifact/2JiwUJH8WtDAsbKcqECzJ5), on the mapicons sheet.
MAP_ICONS = {
    "town": '<path d="M3 20V10l4-3 4 3v10M11 20V6l5-3 5 3v14M2 20h20M6 13h2M15 9h2M15 13h2"/>',
    "paw": ('<path d="M12 12c2.6 0 5 3 5 5.4 0 1.6-1.4 2.1-2.6 1.7-1.6-.6-3.2-.6-4.8 0-1.2.4-2.6-.1-2.6-1.7'
            'C7 15 9.4 12 12 12z"/><ellipse cx="5.4" cy="11" rx="1.8" ry="2.3"/>'
            '<ellipse cx="9" cy="6.4" rx="1.8" ry="2.4"/><ellipse cx="15" cy="6.4" rx="1.8" ry="2.4"/>'
            '<ellipse cx="18.6" cy="11" rx="1.8" ry="2.3"/>'),
    "tent": '<path d="M2.5 20L12 4.5 21.5 20zM9 20l3-6.5 3 6.5M9.5 2.5L12 4.5l2.5-2"/>',
    "skull": ('<path d="M12 3c-4.6 0-7.5 3.1-7.5 7.2 0 2.4 1.1 4.2 2.7 5.3V19h9.6v-3.5c1.6-1.1 2.7-2.9 2.7-5.3'
              'C19.5 6.1 16.6 3 12 3z"/><circle cx="9" cy="11" r="1.7"/><circle cx="15" cy="11" r="1.7"/>'
              '<path d="M10.4 19v-2.5M13.6 19v-2.5M12 13.5v1.5"/>'),
    "mesa": '<path d="M2 19.5h20M4 19.5l2.2-6 1.3-7h9l1.3 7 2.2 6M6.2 13.5h11.6"/>',
    "flag": '<path d="M6 21V3.5M6 4.5h11.5l-3 4 3 4H6"/>',
    "plus": '<path d="M12 5v14M5 12h14"/>',
    "minus": '<path d="M5 12h14"/>',
    "locate": ('<circle cx="12" cy="12" r="6.5"/><circle cx="12" cy="12" r="1.8"/>'
               '<path d="M12 2v3.5M12 18.5V22M2 12h3.5M18.5 12H22"/>'),
    "arrow": '<path d="M12 2.5l7.5 18-7.5-4.6-7.5 4.6z"/>',
}
# The popups canvas's own icons (https://claude.ai/artifact/56PrJsQ7PjwMFAUjUNYZ6u), on the notices sheet.
NOTICE_ICONS = {
    "gift": ('<path d="M4.5 11.5h15V20h-15z"/><path d="M3.5 8h17v3.5h-17z"/><path d="M12 8v12"/>'
             '<path d="M12 8C10.5 4.6 7 4.4 7 6.4 7 8 9.6 8 12 8zM12 8c1.5-3.4 5-3.6 5-1.6C17 8 14.4 8 12 8z"/>'),
    "trade": '<path d="M4 8.5h14L14.5 5"/><path d="M20 15.5H6L9.5 19"/>',
    "pin": '<path d="M12 21s-6.5-6.2-6.5-11a6.5 6.5 0 0 1 13 0c0 4.8-6.5 11-6.5 11z"/><circle cx="12" cy="10" r="2.4"/>',
    "close": '<path d="M6.5 6.5l11 11M17.5 6.5l-11 11"/>',
    "xp": '<path d="M12 2.8Q12.8 11.2 21.2 12Q12.8 12.8 12 21.2Q11.2 12.8 2.8 12Q11.2 11.2 12 2.8z"/>',
}
# The HUD's later pieces (https://claude.ai/artifact/1fpLzKq5qv9APKfwBYfNvh): the clock's sun and the tools.
HUD_ICONS = {
    "sun": ('<circle cx="12" cy="12" r="4.2"/><path d="M12 2.8v2.4M12 18.8v2.4M2.8 12h2.4M18.8 12h2.4M5.5 5.5l1.7 1.7'
            'M16.8 16.8l1.7 1.7M18.5 5.5l-1.7 1.7M7.2 16.8l-1.7 1.7"/>'),
    "pan": ('<ellipse cx="12" cy="10.6" rx="8.6" ry="3.4"/><path d="M3.4 10.6c.4 3.8 3.9 6.4 8.6 6.4s8.2-2.6 8.6-6.4"/>'
            '<path d="M9.4 11.2h.1M12.6 10h.1M14.8 11.4h.1"/>'),
    "shovel": ('<path d="M15.4 3.2l5.4 5.4"/><path d="M18.1 5.9l-7.6 7.6"/>'
               '<path d="M11.8 15.2l-3-3-3.4 3.4c-1.5 1.5-1.5 3.3-.3 4.5s3 1.2 4.5-.3z"/>'),
    # 90% of the mock's, so its far end stays 4 px clear of the next cell (BLEED_RING)
    "spyglass": ('<g transform="rotate(-32 12 12) translate(12 12) scale(.9) translate(-12 -12)">'
                 '<rect x="1.6" y="10.4" width="5" height="3.2" rx=".8"/><rect x="6.6" y="9.4" width="6.4" height="5.2"'
                 ' rx="1"/><rect x="13" y="8.2" width="9.4" height="7.6" rx="1.4"/></g>'),
    "lasso": ('<ellipse cx="13.6" cy="8.4" rx="6.8" ry="4.4"/>'
              '<path d="M8.2 11.2c-1.2 1.4-1.4 3-.4 4.4 1.2 1.6.6 3.4-1.4 4.6"/>'),
    "trap": ('<circle cx="12" cy="10.6" r="7.6"/><path d="M4.6 10.6l1.85-2.6 1.85 2.6 1.85-2.6 1.85 2.6 1.85-2.6 '
             '1.85 2.6 1.85-2.6 1.85 2.6"/><path d="M12 18.2v3.4"/>'),
    "picks": ('<rect x="3.6" y="10.2" width="7.6" height="8.8" rx="1.6"/><path d="M5.4 10.2V8a2 2 0 0 1 4 0v2.2"/>'
              '<path d="M13.6 14.6h7M17.8 14.6v2.6M15.6 14.6v1.8"/>'),
}
SHEETS = {"items": ITEM_ICONS, "mapicons": MAP_ICONS, "notices": NOTICE_ICONS, "hudicons": HUD_ICONS}  # sheets beside the atlas, by picture name
NAMES_DRAWN = [name for icons in (ICONS, *SHEETS.values()) for name in icons]
assert len(NAMES_DRAWN) == len(set(NAMES_DRAWN)), "an icon name is on two sheets"


def icon_rect(index):
    column, row = index % ICON_COLUMNS, index // ICON_COLUMNS
    return column * ICON_CELL, row * ICON_CELL, ICON_CELL, ICON_CELL


def sprite_rects():
    x, y = SPRITES_AT
    return {name: (x, y + i * SPRITE_SIZE, SPRITE_SIZE, SPRITE_SIZE) for i, name in enumerate(SPRITE_NAMES)}


# ---------------------------------------------------------------- shapes


def box_distance(width, height, big, small, pad=0):
    """Signed distance (px, negative inside) to a box of the given size centred in a canvas `pad` larger each side,
    rounded `big` at its top-left and bottom-right corners and `small` at the other two."""
    ys, xs = np.mgrid[0:height + 2 * pad, 0:width + 2 * pad] + 0.5
    px, py = xs - (width / 2 + pad), ys - (height / 2 + pad)
    radius = np.where((px < 0) == (py < 0), big, small)
    qx, qy = np.abs(px) - width / 2 + radius, np.abs(py) - height / 2 + radius
    outside = np.hypot(np.maximum(qx, 0), np.maximum(qy, 0))
    inside = np.minimum(np.maximum(qx, qy), 0)
    return outside + inside - radius


def coverage(distance):
    """Analytic anti-aliasing: how much of each pixel lies inside."""
    return np.clip(0.5 - distance, 0, 1)


def band(distance, width):
    """Coverage of a line `width` px wide lying just inside the edge."""
    return np.clip(0.5 - distance, 0, 1) * np.clip(distance + width + 0.5, 0, 1)


def white(alpha):
    out = np.zeros(alpha.shape + (4,), dtype=np.uint8)
    out[..., :3] = 255
    out[..., 3] = np.round(np.clip(alpha, 0, 1) * 255).astype(np.uint8)
    return Image.fromarray(out, "RGBA")


def shape_fill(shape):
    return white(coverage(box_distance(shape.size, shape.size, shape.big, shape.small)))


def shape_rim(shape):
    return white(band(box_distance(shape.size, shape.size, shape.big, shape.small), RIM))


def outer_glow(inside, sigma):
    """The blurred shape with the shape itself cut out."""
    return gaussian_filter(inside, sigma) * (1 - inside)


def shape_glow(shape):
    inside = coverage(box_distance(shape.size, shape.size, shape.big, shape.small, pad=shape.glow_pad))
    return white(outer_glow(inside, shape.glow_sigma))


# ---------------------------------------------------------------- atlas pieces


def needle_star(reach, half_width, taper, halo_sigma=0.0, halo_strength=0.0, core_sigma=0.0, core_strength=0.0,
                size=SPRITE_SIZE, supersample=4):
    """YorusDevs' star: two crossed needles whose sides bend inward, a soft halo of the same shape and a core.
    reach and half_width are fractions of the sprite size."""
    reach_x, reach_y = reach[0] * size, reach[1] * size
    half = half_width * size
    fine = size * supersample
    offsets = (np.arange(fine) + 0.5) / supersample - size / 2
    along_x, along_y = np.meshgrid(np.abs(offsets), np.abs(offsets))
    flat = half * np.clip(1 - along_x / reach_x, 0, None) ** taper
    tall = half * np.clip(1 - along_y / reach_y, 0, None) ** taper
    inside = ((along_y <= flat) | (along_x <= tall)).astype(np.float64)
    shape = inside.reshape(size, supersample, size, supersample).mean(axis=(1, 3))
    alpha = shape
    if halo_strength:
        alpha = 1 - (1 - alpha) * (1 - halo_strength * gaussian_filter(shape, halo_sigma * size))
    if core_strength:
        centre = np.arange(size) + 0.5 - size / 2
        cx, cy = np.meshgrid(centre, centre)
        core = core_strength * np.exp(-(cx ** 2 + cy ** 2) / (2 * (core_sigma * size) ** 2))
        alpha = 1 - (1 - alpha) * (1 - core)
    return alpha


# The item card's stars: the chunky one under the header line, the thin twinkle in the corner, and the same
# needles with straighter sides for the close button's cross (turned 45 degrees in game).
SPRITES = {
    "star": lambda: needle_star((0.37, 0.43), 0.117, 1.6, halo_sigma=0.03, halo_strength=0.9,
                                core_sigma=0.045, core_strength=0.45),
    "twinkle": lambda: needle_star((0.42, 0.4), 0.055, 1.6, halo_sigma=0.05, halo_strength=0.9,
                                   core_sigma=0.045, core_strength=0.8),
    "cross": lambda: needle_star((0.46, 0.46), 0.07, 1.15),
}
SPRITE_NAMES = tuple(SPRITES)


def round_glow():
    pad = 3 * ROUND_GLOW_SIGMA
    size = ROUND_GLOW_DISC + 2 * pad
    centre = np.arange(size) + 0.5 - size / 2
    cx, cy = np.meshgrid(centre, centre)
    inside = coverage(np.hypot(cx, cy) - ROUND_GLOW_DISC / 2)
    return outer_glow(inside, ROUND_GLOW_SIGMA)


def floor_rho():
    """Each pixel's distance from the floor's centre, 1 at its ellipse."""
    w, h = FLOOR_SIZE
    x = np.arange(w) + 0.5 - w / 2
    y = np.arange(h) + 0.5 - h / 2
    cx, cy = np.meshgrid(x, y)
    a, b = w / 2 - FLOOR_STROKE, h / 2 - FLOOR_STROKE
    rho = np.sqrt((cx / a) ** 2 + (cy / b) ** 2)
    slope = np.sqrt((cx / a ** 2) ** 2 + (cy / b ** 2) ** 2) / np.maximum(rho, 1e-6)
    return rho, slope


def floor_sheet():
    """The ring (box-shadow 0 0 0 1px) over the shade (radial-gradient(closest-side, dark, clear)), stacked."""
    w, h = FLOOR_SIZE
    rho, slope = floor_rho()
    ring = coverage(np.abs((rho - 1) / np.maximum(slope, 1e-6)) - FLOOR_STROKE / 2)
    shade = np.clip(1 - rho, 0, 1)
    out = np.zeros((2 * h + FLOOR_GAP, w))
    out[:h] = ring
    out[h + FLOOR_GAP:] = shade
    return white(out)


def floor_regions():
    w, h = FLOOR_SIZE
    return {"floorRing": (0, 0, w, h), "floorShade": (0, h + FLOOR_GAP, w, h)}


def vignette():
    """Clear in the middle, solid in the corners: the menu's dim and the low-health edge, tinted in game."""
    centre = (np.arange(VIGNETTE_SIZE) + 0.5) / VIGNETTE_SIZE * 2 - 1
    cx, cy = np.meshgrid(centre, centre)
    reach = np.hypot(cx, cy) / np.sqrt(2)  # 1 in the corners, 0.71 mid-edge
    t = np.clip((reach - 0.5) / 0.5, 0, 1)
    return t * t * (3 - 2 * t)


def ink():
    """A soft dark wash for words over the open world; stretched in game, so the circle becomes an ellipse."""
    centre = (np.arange(INK_SIZE) + 0.5) / INK_SIZE * 2 - 1
    cx, cy = np.meshgrid(centre, centre)
    reach, alpha = zip(*INK_STOPS)
    return np.interp(np.hypot(cx, cy), reach, alpha)


def cubic(points, steps=600):
    t = np.linspace(0, 1, steps)[:, None]
    p0, p1, p2, p3 = (np.array(p, dtype=np.float64) for p in points)
    return (1 - t) ** 3 * p0 + 3 * (1 - t) ** 2 * t * p1 + 3 * (1 - t) * t ** 2 * p2 + t ** 3 * p3


def folds():
    width, height = FOLDS_SIZE
    ys, xs = np.mgrid[0:height, 0:width] + 0.5
    nearest = np.full((height, width), np.inf)
    for arc in FOLD_ARCS:
        for x, y in cubic([(px * width, py * height) for px, py in arc]):
            nearest = np.minimum(nearest, np.hypot(xs - x, ys - y))
    return np.clip(FOLDS_STROKE / 2 + 0.5 - nearest, 0, 1)


def browser():
    for path in BROWSERS:
        if path.exists():
            return path
    raise SystemExit(f"draw_glass: the icons need Chrome or Edge, looked in {', '.join(map(str, BROWSERS))}")


def sheet_size(icons):
    return ICON_COLUMNS * ICON_CELL, -(-len(icons) // ICON_COLUMNS) * ICON_CELL


def icon_sheet(icons):
    """Every line icon in its cell, white, rendered by the browser so the strokes match the mock's."""
    rows = -(-len(icons) // ICON_COLUMNS)
    width, height = ICON_COLUMNS * ICON_CELL, rows * ICON_CELL
    cells = "".join(
        f'<svg viewBox="0 0 24 24" style="left:{icon_rect(i)[0]}px;top:{icon_rect(i)[1]}px"'
        f'{" class=filled" if name in FILLED else ""}>{paths}</svg>'
        for i, (name, paths) in enumerate(icons.items()))
    page = ("<!doctype html><html><head><style>html,body{margin:0;background:transparent;overflow:hidden}"
            f"svg{{position:absolute;width:{ICON_CELL}px;height:{ICON_CELL}px;fill:none;stroke:#fff;"
            f"stroke-width:{ICON_STROKE};stroke-linecap:round;stroke-linejoin:round}}svg.filled{{fill:#fff}}"
            f"</style></head><body>{cells}</body></html>")
    with tempfile.TemporaryDirectory() as folder:
        html, png = Path(folder) / "icons.html", Path(folder) / "icons.png"
        html.write_text(page, encoding="utf-8")
        subprocess.run([str(browser()), "--headless=new", "--disable-gpu", "--hide-scrollbars",
                        "--force-device-scale-factor=1", "--default-background-color=00000000",
                        f"--window-size={width},{height}", f"--screenshot={png}", html.as_uri()],
                       check=True, capture_output=True, timeout=120)
        sheet = Image.open(png).convert("RGBA")
    if sheet.size != (width, height):
        raise SystemExit(f"draw_glass: the browser drew {sheet.size}, expected {(width, height)}")
    alpha = np.asarray(sheet)[..., 3]
    if alpha.max() == 0:
        raise SystemExit("draw_glass: the icon sheet came out empty (no transparent background?)")
    return white(alpha / 255)


def atlas():
    out = Image.new("RGBA", (ATLAS_SIZE, ATLAS_SIZE), (255, 255, 255, 0))
    out.paste(icon_sheet(ICONS), (0, 0))
    for name, (x, y, _, _) in sprite_rects().items():
        out.paste(white(SPRITES[name]()), (x, y))
    out.paste(white(round_glow()), ROUND_GLOW_AT)
    out.paste(white(vignette()), VIGNETTE_AT)
    out.paste(white(folds()), FOLDS_AT)
    out.paste(white(ink()), INK_AT)
    return out


def check_atlas_layout():
    """The atlas's regions must not overlap or leave the picture."""
    glow = ROUND_GLOW_DISC + 6 * ROUND_GLOW_SIGMA
    regions = {name: rect for name, rect in sprite_rects().items()}
    regions["icons"] = (0, 0, *sheet_size(ICONS))
    regions["roundGlow"] = (*ROUND_GLOW_AT, glow, glow)
    regions["vignette"] = (*VIGNETTE_AT, VIGNETTE_SIZE, VIGNETTE_SIZE)
    regions["folds"] = (*FOLDS_AT, *FOLDS_SIZE)
    regions["ink"] = (*INK_AT, INK_SIZE, INK_SIZE)
    for name, (x, y, w, h) in regions.items():
        if x < 0 or y < 0 or x + w > ATLAS_SIZE or y + h > ATLAS_SIZE:
            raise SystemExit(f"draw_glass: atlas region {name} leaves the {ATLAS_SIZE} px picture")
    names = list(regions)
    for i, a in enumerate(names):
        for b in names[i + 1:]:
            ax, ay, aw, ah = regions[a]
            bx, by, bw, bh = regions[b]
            if ax < bx + bw and bx < ax + aw and ay < by + bh and by < ay + ah:
                raise SystemExit(f"draw_glass: atlas regions {a} and {b} overlap")
    return regions


def atlas_regions(layout):
    """Each picture in the atlas on its own, the icons one by one."""
    regions = {name: icon_rect(i) for i, name in enumerate(ICONS)}
    regions.update({name: rect for name, rect in layout.items() if name != "icons"})
    return regions


def check_bleed(picture, regions):
    """No region may have another picture within BLEED_RING px of its edge, or it shows as a line there."""
    alpha = np.asarray(picture)[..., 3]
    owner = np.full(alpha.shape, -1)
    names = list(regions)
    for i, name in enumerate(names):
        x, y, w, h = regions[name]
        owner[y:y + h, x:x + w] = i
    for i, name in enumerate(names):
        x, y, w, h = regions[name]
        x0, y0 = max(0, x - BLEED_RING), max(0, y - BLEED_RING)
        x1, y1 = min(picture.width, x + w + BLEED_RING), min(picture.height, y + h + BLEED_RING)
        ring = np.where(owner[y0:y1, x0:x1] == i, 0, alpha[y0:y1, x0:x1])
        if ring.max() >= BLEED_ALPHA:
            raise SystemExit(f"draw_glass: atlas region {name} has another picture within {BLEED_RING} px of its edge")


# ---------------------------------------------------------------- commands


def draw(only=()):
    layout = check_atlas_layout()
    OUT.mkdir(parents=True, exist_ok=True)
    makers = {}
    for shape in SHAPES:
        makers[f"{shape.name}_fill"] = lambda shape=shape: shape_fill(shape)
        makers[f"{shape.name}_rim"] = lambda shape=shape: shape_rim(shape)
        makers[f"{shape.name}_glow"] = lambda shape=shape: shape_glow(shape)

    def checked(picture, regions):
        check_bleed(picture, regions)
        return picture

    makers["atlas"] = lambda: checked(atlas(), atlas_regions(layout))
    for sheet, icons in SHEETS.items():
        makers[sheet] = lambda icons=icons: checked(icon_sheet(icons), {n: icon_rect(i) for i, n in enumerate(icons)})
    makers["floor"] = lambda: checked(floor_sheet(), floor_regions())
    unknown = [name for name in only if name not in makers]
    if unknown:
        raise SystemExit(f"draw_glass: no picture {', '.join(unknown)} (pictures: {', '.join(makers)})")
    pictures = {name: make() for name, make in makers.items() if not only or name in only}
    for name, picture in pictures.items():
        path = OUT / f"{name}.png"
        picture.save(path, optimize=True)
        print(f"{path.relative_to(REPO)}  {picture.size[0]}x{picture.size[1]}")


def lua_rect(rect, sheet=None):
    x, y, w, h = rect
    named = f', sheet = "{sheet}"' if sheet else ""
    return f"{{ x = {x}, y = {y}, w = {w}, h = {h}{named} }}"


def luau():
    regions = check_atlas_layout()
    ids = json.loads(UPLOADED.read_text(encoding="utf-8"))
    needed = [f"{shape.name}_{part}" for shape in SHAPES for part in ("fill", "rim", "glow")] + ["atlas", *SHEETS, "floor"]
    missing = [name for name in needed if not str(ids.get(name, "")).isdigit()]
    if missing:
        raise SystemExit(f"draw_glass: {UPLOADED.name} has no asset id for {', '.join(missing)}")

    def asset(name):
        return f'"rbxassetid://{ids[name]}"'

    shapes = "".join(
        f"\t{shape.name} = {{\n"
        f"\t\tbig = {shape.big},\n\t\tsmall = {shape.small},\n\t\tsize = {shape.size},\n\t\tmid = {MID},\n"
        f"\t\trim = {RIM},\n"
        f"\t\tfill = {asset(shape.name + '_fill')},\n"
        f"\t\trimImage = {asset(shape.name + '_rim')},\n"
        f"\t\tglow = {asset(shape.name + '_glow')},\n"
        f"\t\tglowPad = {shape.glow_pad},\n\t\tglowCorner = {shape.glow_corner},\n"
        f"\t\tglowSize = {shape.glow_size},\n"
        f"\t}},\n"
        for shape in SHAPES)
    icons = "".join(f'\t\t{name} = {lua_rect(icon_rect(i))},\n' for i, name in enumerate(ICONS))
    icons += "".join(f'\t\t{name} = {lua_rect(icon_rect(i), sheet)},\n'
                     for sheet, drawn in SHEETS.items() for i, name in enumerate(drawn))
    sheets = "".join(f"\t{sheet} = {asset(sheet)},\n" for sheet in SHEETS)
    sprites = "".join(f"\t\t{name} = {lua_rect(regions[name])},\n" for name in SPRITE_NAMES)
    floor = "".join(f"\t{name} = {lua_rect(rect, 'floor')},\n" for name, rect in floor_regions().items())
    text = (
        "--!strict\n"
        "-- Written by tools/ui/draw_glass.py (luau) from art/ui/glass/uploaded.json: change that tool, not this file.\n"
        "-- The glass UI's pictures (Ui.Glass draws with them): 9-slice families drawn at 2x, and one atlas.\n"
        "\n"
        "return {\n"
        f"{shapes}"
        f"\tatlas = {asset('atlas')},\n"
        "\t-- the sheets of the icons marked with their name\n"
        f"{sheets}"
        "\ticons = {\n"
        f"{icons}"
        "\t},\n"
        "\tsprites = {\n"
        f"{sprites}"
        "\t},\n"
        f"\troundGlow = {lua_rect(regions['roundGlow'])},\n"
        f"\troundGlowDisc = {ROUND_GLOW_DISC},\n"
        f"\tvignette = {lua_rect(regions['vignette'])},\n"
        f"\tfolds = {lua_rect(regions['folds'])},\n"
        f"\tink = {lua_rect(regions['ink'])},\n"
        "\t-- a stage's floor: its ring and its shade, on a sheet of their own\n"
        f"\tfloor = {asset('floor')},\n"
        f"{floor}"
        "}\n"
    )
    LUAU.write_text(text, encoding="utf-8", newline="\n")
    print(f"wrote {LUAU.relative_to(REPO)}")


if __name__ == "__main__":
    if len(sys.argv) >= 2 and sys.argv[1] == "draw":
        draw(tuple(sys.argv[2:]))
    elif sys.argv[1:] == ["luau"]:
        luau()
    else:
        raise SystemExit(__doc__)
