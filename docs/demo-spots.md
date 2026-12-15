# Demo spots

A key that warps a tester between fights, for trying them quickly (user,
2026-12-03: "lets also make a space for demoing mobs and boss fights. maybe
assign it a letter in the keyboard. that teleports us to an arena"). Studio,
or the game's owner in a live server; nobody else sees or can use it.

| Piece | Where | What it does |
| --- | --- | --- |
| DemoStations | `Shared/Tables/DemoStations` | the spots in order: Ironsides (off the map), Old Rattlebarrel and the Judge (at their homes), the wild dens by level, the townsfolk gallery, the spawn |
| DemoWarpKey | `Client/Controllers/DemoWarpKey` | `\` asks for the next spot, Shift+`\` for the one before; a title card names it |
| DemoArena | `Server/Services/World/DemoArena` | checks `Tester.is`, streams the spot in and moves the player with `Movement.Warp` (out of the saddle first) |

- The key is `\`, not B: B opens the inventory (user, 2026-12-14). The
  Legendary test panel ([brands](brands.md)) uses `[`, `]` and `'` next to it.
- A spot is off the map (`offset`, from the SpawnLocation) or a fight at its
  home on the map (`home`, a `WorldMap.Homes` name). You stand `keep` studs
  out from its middle, facing it: 12 studs past a boss's aggro or a den's
  leash, so nothing starts until you walk in. `tools/terrain/territory.luau`
  levels a pad under every off-map spot.
- Sundown Camp is left out (TODO in DemoStations): the camp sits inside the
  Sundown mesa's rock until the map moves one of them.
