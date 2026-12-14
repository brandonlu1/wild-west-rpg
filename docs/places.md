# Places, discovery and waypoints

Built 2026-12-13 (T49, design p3 and p4). Not played yet.

The game remembers which places each player has found and pays discovery XP,
5 kills' worth at the player's level, the first time they reach one.

| Piece | Where | What it does |
| --- | --- | --- |
| Places | `Shared/Tables/Places` | which spots count, their names, kinds and how close counts as a visit; positions come from `WorldMap` |
| Rules | `Shared/Progression/FoundPlaces` | the save section: new places at a point, marking, repair, the Map tab's rows |
| Discovery | `Server/Services/Progression/Discovery` | the check every second, the save section `discovery`, the XP, the analytics event and the "Discovered" moment |
| Waypoint rules | `Shared/Progression/Waypoint` | the save section `waypoint`: what can be pinned, arriving, what the compass gets |
| Map | `Server/Services/Progression/Map` | the Map tab's buttons, the compass pin, the arrival check |
| Map page rules | `Shared/Progression/MapView` | what the page works out: found places from the server's data, the window, headings, scale bar, the trail's dashes |
| Map page | `Client/Controllers/MapController` | the tab's page: the map window (`Chart`), the list and card (`Side`) |

## The places

Each row reads its spot from `WorldMap`, so moving a home or the town moves
its place too. Names are placeholders until the map's names are final.

| Id | Name | Kind | A visit is |
| --- | --- | --- | --- |
| Dustwater | Dustwater | town | inside the town (`WorldMap.inDustwater`, the same test Camps uses) |
| CoyoteRange, SundownCamp, ScorpionFlats, RattlesnakeRim, SaguaroBurrows, TimberlinePines, Hoodoos | ... | den, outlaw camp | within `HOME_REACH` (100) studs past the home's flat pad (`WorldMap.Homes`) |
| RattlebarrelsLair, JudgesWaterHole | Old Rattlebarrel's Lair, The Judge's Water Hole | boss lair | the same, round the boss's home |
| HollowMesa | Hollow Mesa | landmark | within `MESA_REACH` (100) studs of its cliff line |
| DeadMansZone | The Dead Man's Zone | lawless land | anywhere inside the zone (`WorldMap.inDeadMansZone`) |

The list's order is the Map tab's order. An id is a save key: never rename a
shipped one.

To add a place, add a row to `Places.list` that reads its spot from
`WorldMap` (add the spot there first if it isn't one), then run
`Places_Test`. A place's `creatures` are the `NpcTypes` rows that live
there; the page's card shows their names and levels. The terrain branch adds `WorldMap.Towns`, `Canyons` and
`Lakes`; the other towns, Rattlesnake Canyon and the lakes become places once
it merges.

## How a visit is noticed

- Nothing runs on devices. Once a second the server reads each loaded
  player's `HumanoidRootPart` and asks `FoundPlaces.unfoundAt` for the places
  there.
- `Places.at` tests every place: a dozen cheap shape tests a player a
  second. No two places overlap (`Places_Test` sweeps the map), so a step
  finds at most one.
- Only x and z count: being above or below a place still finds it.
- A player who isn't loaded, has no character, or is leaving (their last
  save is on its way) is skipped.

## Saves and XP

- The save section `discovery` is `{ found = { [placeId] = true } }`.
- A first visit marks the place, marks the save dirty, then calls
  `Experience.award(player, "discovery")`. Both land in the same save, so a
  place can't pay twice, even across servers.
- It also sends the analytics event `PlaceFound` with the place's id
  ([analytics](analytics.md)). Finds saved before the event existed send
  nothing.
- Then the player sees the "Discovered" moment with the place's name
  (`Words.discovered`, through UiBridge).
- On load, `FoundPlaces.repair` drops junk (warned in Output) but keeps ids
  this server doesn't list: a place added by a newer server must stay found
  through a rollback, or it would pay again.

## The Map tab and waypoints

`Map` answers `Map.Open` with `{ places = rows, waypoint = id }`: the found
places in map order (undiscovered ones stay off the list) and the pinned
place's id (absent when nothing is pinned). It pushes again after a find or a
change. Region, live events and fast travel aren't built: the page doesn't
show them, and `Map.FastTravel` answers "No backend yet". Other pages open
the map on a place with `MapController.showPlace(id)`; an unfound place only
gets a toast.

- A player pins one place at a time, and only one they have found
  (`Map.Waypoint`); `Map.ClearWaypoint` unpins it.
- The pin goes to the HUD compass as the `Compass` bit
  `{ objective = name, x, z }`, at the place's middle; `{}` hides it. The
  compass turns, marks the bearing and counts the metres on the device.
- The pin lasts until cleared or arrived at, through rejoins too (save
  section `waypoint = { place = id? }`).
- Arriving means entering the place's area, the one a discovery uses, so a
  large place (Dustwater, the Dead Man's Zone) unpins at its edge. The server
  checks once a second, only for players with a pin. Picking the place you
  are already in counts as arriving: it replaces the old pin and leaves none.
- Another service that wants the compass for its own objective must go
  through `Map`: two writers would overwrite each other's pin.

`Discovery` tells `Map` about finds through `Discovery.onFound`, and lends it
the player's discoveries through `Discovery.found`. When a toast or a quest
needs them, use those too.

## The Map page

Built 2026-12-14 from the
[Map page canvas](https://claude.ai/artifact/2JiwUJH8WtDAsbKcqECzJ5). Not
played yet. The Map tab (M, or the HUD compass) draws `MapController`'s page,
claimed with `ScreenController.claimPage`; PC and phone sizes are in
`MapController/Layout`.

- The window shows the painted territory, north up, with land and water names,
  a pin per found place, the player's arrow (turned to their facing), a dashed
  line to the waypoint and, once found, the Dead Man's Zone outline. Drag pans;
  + and - step the zoom; the last button centres on the player. Each open
  starts centred on the player at the second zoom step. No wheel or pinch.
- Beside it: the found places (distance, or "here") and, for a picked one, its
  card: kind, heading, creatures with levels, set or clear the waypoint. On
  phones the card takes the list's place.
- Only the server's data is drawn. Until it arrives the list says it is
  waiting; the Studio sample never shows as the player's finds.
- Distances, headings and the arrow are worked out on the device while the
  page is up.

The pictures come from the game's own terrain, so redraw them when the terrain
or the Dead Man's Zone moves:

1. `lune run tools/map/sample_terrain.luau <tree> <out dir>`, with a tree
   whose `tools/terrain/territory.luau` built the saved place (today
   `origin/worktree-terrain-textures`).
2. `python -E -P tools/map/draw_map.py draw <out dir>` writes `art/ui/map/`
   (the picture as four 1024 px tiles, and the zone overlay).
3. Upload them, put the ids in `art/ui/map/uploaded.json`, then
   `draw_map.py luau` rewrites `Client/Ui/MapArt`.

Roblox doesn't clip turned labels, so a land name or the arrow hides when it
would cross the window's edge.

## Testing

`Places_Test` (each place sits where WorldMap says, its pin is inside it,
visit reach, no two places overlap, creatures exist), `MapView_Test` (the
page's rules), `Waypoint_Test` (only found places pin,
arriving and clearing, repair), `Map_Test` (the buttons and what they send)
and `FoundPlaces_Test` (first visit only once, repair,
rollback-safe ids, the Map rows against the Map tab's spec). The XP price is
in `Experience_Test`. All run outside Studio:
`lune run tools/tests/run_case.luau Places_Test`.

**Not built yet:**

- [ ] Read positions from the position service (T17) once it exists, instead of polling here, and
  skip moves it flags as impossible. Until then a teleporting exploiter can collect every place
  once; each place pays one time, so it is bounded.
- [ ] The Map tab's region, fast travel and live events (F19, F20)
- [ ] Gamepad selection on the Map page (as on every menu page)
