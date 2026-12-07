---
name: wild-west-landforms
description: Rules and pipeline for the Wild West RPG's landscape: the painted rock kit (mesas, cliffs, canyons, peaks, sand slopes, beach stones) built in Blender by tools/terrain (cliffkit.py, mountains.py, rocklib.py), the voxel terrain generator (territory.luau) and how the two fit, the plain ground textures, and placing kit pieces in Studio (place_landforms.luau). Use whenever building, restyling, reviewing or placing any terrain, rock, cliff, mesa, mountain, canyon, river bank, beach, sand slope or ground texture for this game, even if the user only says "make the mountains look better", "add a canyon here" or "the sand looks wrong".
---

# Wild West landforms

The look: Genshin-style painted landscape that still reads as real ground. Plain, soft colour on
the ground; broad flat-faced rock columns; sand and scree that look like real piles. Every rule
below came from the user correcting something; follow them before they have to say it again.

## The user's rules

- **Review first, every time.** Before changing the game, publish an artifact showing every
  planned change (before and after renders, what moves, what gets uploaded) and wait for a yes.
  Uploads are permanent assets on the user's account.
- **Realistic, not rigid.** Things should look "pretty realistic". Sand and scree at a cliff's
  foot are smooth piles, not faceted slabs (2026-12-06: "they are rigid and don't look like sand
  piles"). Real scree is steepest against the cliff and eases out at the toe, heaps into cones
  under chutes, is softly uneven and smooth-shaded, with fallen blocks half sunk in it and loose
  stones at its toe. Rock is the only thing that may be faceted.
- **Nothing floats; no flat bottom in the air.** Kit pieces are cut flat just under their ground
  line. Set a piece so every vertex built to sit at or below its ground line is under the
  terrain (read the meshes: EditableMesh in Studio, vertex arrays in Blender). Never set it by
  the ground at its middle or along its cliff line. A ledge only gets scree that fits on it.
- **No snow.** Old West land only. Studio's daylight bleaches light colours: cream salt, light
  grey rock and pale granite all read as snow there even when the previews looked warm. Keep
  ground and rock warm and a step darker than looks right in Blender, and check in Studio at
  player height.
- **Plain ground.** Each ground material is one soft colour with a few large shifts: no grain,
  ripples, pebbles or stripes (Roblox's stock materials are "too grainy").
- **Don't copy a game.** Genshin, Valheim and the like are style references only.

## How the map is built

Roblox's own pattern: voxel terrain for the natural ground, mesh kits for hard shapes.

1. `tools/terrain/territory.luau` writes the whole map as voxel terrain (48 x 48 chunks of 256
   studs; `wild-west-rpg-tools/territory_run.py ... build 16` for all of it, about 2.5 min;
   `tools/terrain/rebuild_chunks.py mesas|canyons` for part).
2. `tools/terrain/caves.luau` re-carves the caves (any rebuild fills them).
3. `tools/terrain/apply_ground_textures.luau` sets the plain textures as MaterialVariant
   overrides with top/side TerrainDetails.
4. `tools/terrain/place_landforms.luau` places every kit piece; `check_landform_ground.luau`
   proves nothing hangs above the terrain. Run both after any rebuild.
5. Props: `territory_run.py tools/terrain/territory.luau lua "_G.TerritoryProps = true" <out.txt>`
   places every rock, cactus, tree and bush by biome (`MIX`), straight through, into
   `Workspace.TerritoryProps`; it needs `ServerStorage.RockKit`, `PlantKit` and `TreeKit`.

`ReplicatedStorage.Shared.Tables.WorldMap` is the one table both sides read: Towns, Regions,
Mesas, Canyons, Lakes, Peaks. Sync it and `Shared/Util/TownGround` into Studio
(`wild-west-rpg-tools/sync_to_studio.py`) before running. Town sites and levels come from
`tools/terrain/town_sites.py` (towns lie on the land as "town flats", never on platforms).

**The terrain must leave room for the kit.** A piece set into ground it doesn't fit shows as a
stump or fills the space it should frame. The generator shapes the ground for each piece: flat
floor out to a canyon's cliff lines (`cliffAt`) with a steep wall hidden behind them; no range
lift under a peak's footprint; natural ground under a model mesa. A kit cliff's slope reaches
about 1.1 x its height's run at 34 degrees, so a canyon needs floor for both slopes plus a track.

## Region places

The territory is being split into region places (`WorldMap.Regions`; plan page
claude.ai/artifact/2XMfAKeZnE8gBoje2kFx5G). User, 2026-12-06: build every region in the whole-map
place and port it once its place exists. Every place keeps the whole map's coordinates, so a
region place is a cut-out and its crossings line up with its neighbours'. The whole-map place has
no `MapRegion` attribute; a region place sets one, and every map tool then builds only that region
plus `WorldMap.REGION_MARGIN` studs of land past its border.

Porting a region:
1. The owner creates the place (Studio: View, Asset Manager, Places, Add New Place). No API can.
2. Open it in Studio with Rojo connected; `workspace:SetAttribute("MapRegion", "<key>")`.
3. Copy across what isn't generated: Lighting, Atmosphere and Sky; `ServerStorage.RockKit`,
   `PlantKit` and `TreeKit`; hand-built models (a town's buildings, the train) as Packages.
4. Run the pipeline above: sync, terrain build (only the region's chunks are written), caves,
   ground textures, landforms (pieces past the margin are left out; the report counts them),
   the ground check, props (spots outside the region are skipped).
5. Look along the borders: the margin is scenery past the crossings; travel decides who crosses.

## The rock kit (Blender, headless)

- `cliffkit.py`: `cliff_run(line, height, ...)` builds a cliff along any line: columns, caps,
  mass behind, and one `SandApron` (the smooth sand and scree) with fallen blocks and talus. Mesas,
  wall/corner/end modules at three heights (100, 65, 35; `grain` scales the pieces so a low cliff
  isn't a squashed tall one) and peaks are all made from it.
- `mountains.py -- <out.glb> [render] [export] [each] [jpeg] only=<names>` builds, bakes and
  exports; `each jpeg` writes one file per piece under Open Cloud's 20 MB limit.
- `check_floating.py <glb>` must report 0 floating pieces; the build log must show 0 open edges.
- Upload each piece once and clone it in Studio, so copies draw in one call (Roblox's guidance).
  SLIM level of detail on every placed model; streaming is on.

## Studio traps

- Terrain tint multiplies onto a texture override: painted materials get a white tint, and
  territory.luau's `tintMaterials` leaves them alone.
- A fresh upload shows white until Studio loads it; a capture right after a camera jump near
  water can show unmeshed terrain. Take it again before judging.
- The MCP bridge unescapes backslashes: tool files carry none (`run_in_studio.py` refuses them).
- The user playtests often; Edit-mode tools fail in Play mode. Wait, don't stop their session.
