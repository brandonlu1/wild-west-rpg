# Places and discovery

Built 2026-12-13 (T49, design p3 and p4). Not played yet.

The game remembers which places each player has found and pays discovery XP,
5 kills' worth at the player's level, the first time they reach one.

| Piece | Where | What it does |
| --- | --- | --- |
| Places | `Shared/Tables/Places` | which spots count, their names, kinds and how close counts as a visit; positions come from `WorldMap` |
| Rules | `Shared/Progression/FoundPlaces` | the save section: new places at a point, marking, repair, the Map tab's rows |
| Discovery | `Server/Services/Progression/Discovery` | the check every second, the save section `discovery`, the XP, the Map tab's data |

## The places

Each row reads its spot from `WorldMap`, so moving a home or the town moves
its place too. Names are placeholders until the map's names are final.

| Id | Name | Kind | A visit is |
| --- | --- | --- | --- |
| Dustwater | Dustwater | town | inside the town's footprint (`WorldMap.Dustwater`) |
| CoyoteRange, SundownCamp, ScorpionFlats, RattlesnakeRim, SaguaroBurrows, TimberlinePines, Hoodoos | ... | den, outlaw camp | within `HOME_REACH` (100) studs past the home's flat pad (`WorldMap.Homes`) |
| RattlebarrelsLair, JudgesWaterHole | Old Rattlebarrel's Lair, The Judge's Water Hole | boss lair | the same, round the boss's home |
| HollowMesa | Hollow Mesa | landmark | within `MESA_REACH` (100) studs of its cliff line |
| DeadMansZone | The Dead Man's Zone | lawless land | anywhere inside the zone (`WorldMap.inDeadMansZone`) |

The list's order is the Map tab's order. An id is a save key: never rename a
shipped one.

To add a place, add a row to `Places.list` that reads its spot from
`WorldMap` (add the spot there first if it isn't one), then run
`Places_Test`. The terrain branch adds `WorldMap.Towns`, `Canyons` and
`Lakes`; the other towns, Rattlesnake Canyon and the lakes become places once
it merges.

## How a visit is noticed

- Nothing runs on devices. Once a second the server reads each loaded
  player's `HumanoidRootPart` and asks `FoundPlaces.unfoundAt` for the places
  there.
- A lookup grid (`Places.CELL`, 512 studs a cell) lists which places' bounds
  touch each cell: a check is one cell and at most three shape tests, however
  many places the map holds.
- Only x and z count: being above or below a place still finds it.
- A player who isn't loaded, has no character, or is leaving (their last
  save is on its way) is skipped.

## Saves and XP

- The save section `discovery` is `{ found = { [placeId] = true } }`.
- A first visit marks the place, marks the save dirty, then calls
  `Experience.award(player, "discovery")`. Both land in the same save, so a
  place can't pay twice, even across servers.
- On load, `FoundPlaces.repair` drops junk (warned in Output) but keeps ids
  this server doesn't list: a place added by a newer server must stay found
  through a rollback, or it would pay again.

## The Map tab

`Discovery` owns the Map tab's data. `Map.Open`, and every new find, sends
`{ places = rows }`, the found places in map order. Undiscovered places stay
off the list. The tab's region, waypoint and live events aren't built yet and
show "-"; their buttons (`Map.Waypoint`, `Map.FastTravel`,
`Map.ClearWaypoint`) answer "No backend yet".

For other services:

```lua
services.Discovery.hasFound(player, "HollowMesa") -- true or false; nil until the save is in
services.Discovery.onDiscovered(function(player, placeId) end) -- after a find is saved and paid
```

## Testing

`Places_Test` (each place sits where WorldMap says, visit reach, the Dead
Man's Zone's border inside its bounds, the grid against a scan of every
place) and `FoundPlaces_Test` (first visit only once, repair, rollback-safe
ids, the Map rows against the Map tab's spec, the XP price). Both run outside
Studio: `lune run tools/tests/run_case.luau Places_Test`.

**Not built yet:**

- [ ] A "Discovered" title card or toast (needs a UI mock first; the UI style is on hold)
- [ ] Read positions from the position service (T17) once it exists, instead of polling here
- [ ] The Map tab's region, waypoints, fast travel and live events (F19, F20)
