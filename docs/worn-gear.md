# Worn gear

Players keep their own Roblox avatar and the game puts its gear on top
(user, 2026-12-01). Gear is rigid MeshParts welded to body parts, like the
Blox Fruits kind of RPG, not layered clothing.

- **Meshes:** `tools/gear/gear.py` (Blender, headless) builds the cowboy hat
  and band, the boots (vamp, sole and heel, shaft, trim with pull tabs,
  spur), the gun belt with its buckle, and the two thigh
  holsters. `export` writes `art/gear/Gear.glb` and the generated
  `Shared/Tables/GearMesh.luau`. The glb is Model asset 114392101257288
  (`Tables/GearArt`; v1 72903704277760, v2 88459146696601), which
  ArtService loads into `ReplicatedStorage.Art.gear`.
- **Matte:** every piece is fully rough. The glb material has a clear base
  colour image (alpha 0) and a roughness 1 / metal 0 map, so Roblox gives
  each MeshPart a SurfaceAppearance in Overlay mode and the part's own
  `Color` still colours it (user, 2026-12-01: "make the boots, cowboy hat,
  and holsters matte"). Dress keeps that SurfaceAppearance. The material's
  Alpha must stay unlinked: a linked Alpha exports as BLEND, which Roblox
  imports as AlphaMode Transparency, and every piece turns invisible (v2).
- **Holsters (v2):** a slim flat sleeve on the front of each thigh near its
  outer edge, welded to the UpperLeg so it hugs the leg, canted 22 degrees,
  with a back panel folding over the belt (user: "more subtle", "should HUG
  the body", from a photo of a western holster). Only the revolver's handle
  stands out of the top (`GunProp.buildHandle`: grip, hammer, top of the
  frame); there is no barrel inside to clip through (user's idea). When the
  real pistol and revolver models are made, split each into barrel and
  handle and use the handle piece there. The draw and holster clips still
  reach for the old spot at the waist, so the pistol jumps between holster
  and hand; the user said that can be fixed later.
- **Fitting any avatar:** each piece is built on one body part of a
  standard R15 body. `Shared/Avatar/Dress` scales it to the avatar's own part:
  the hat by the head's width, boots to each foot and lower leg, the belt to
  the LowerTorso (width and depth, height the mean of the two, so a tall
  bundle torso doesn't make a thick belt). The holsters aren't scaled (the
  pistol isn't); they sit on each UpperLeg's own front-outer edge.
- **What shows:** an item with `look` (Tables.Items) points at a row in
  `Tables/Looks`: the pieces and their colours, and which of the avatar's
  own accessories to hide while it is worn (a hat hides hats and hair, boots
  hide shoes). One mesh, many items: Drifter's Hat and Black Stetson share
  it in different colours.
- **Who dresses:** the `Wardrobe` service (server) calls `Dress.wear` with
  `Inventory.appearance(player)` (a cosmetic over the gear in its slot) after
  the avatar's appearance loads, after every inventory change, and again if
  a body part is swapped. Gunslinger NPCs wear a hat and boots too. The gun
  belt and holsters still come with the sidearm (GunProp), now as meshes,
  with the old blocks only until the art has loaded.
- **New gear:** add the pieces to `gear.py` (in the frame of the body part
  they ride on), export, upload the glb as a new version or asset, change
  the id in `GearArt`, add a `Looks` row, and set `look` on the item.

Checked in Studio Edit (2026-12-01) on three bodies: the standard rig, the
owner's avatar (a 0.8-stud-tall bundle foot, a taller waist) and a slim
scaled rig. Every piece lands on its part, the belt and boots follow each
size, and a test hat on HatAttachment was hidden. Not yet seen in Play.
