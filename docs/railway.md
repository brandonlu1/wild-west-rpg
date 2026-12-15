# Railway

Built 2026-12-15: train travel between the stations on the line. Ticket
window, boarding cut scene, the ride, skipping and arriving. Not played yet.
Prototype: https://claude.ai/artifact/YM9Q6UxQvUCwsoCBSNMbak

| Piece | Where | What it does |
| --- | --- | --- |
| Table | `Shared/Tables/Railway` | stations (train stop x, platform, clerk, greetings), the line's order, routes and fares, the timings, the conductor's lines |
| Rules | `Shared/Railway` | departures every `EVERY` seconds, ride length, where the train is at a time (speed-up and slow-down), the SKIP THE REST price, the ticket window's view |
| Railway | `Server/Services/World/Railway` | the ticket window (`open`, `leave`), `Train.Ticket`, `Train.Skip`, `Train.SkipRest`, keeping the rider safe, the warp on arrival |
| Tickets | `DialogueController/Tickets` | the ticket window as a counter talk: DEPARTURES list, route drawing, RIDE and SKIP TRIP |
| TrainRide | `Client/Controllers/TrainRide` | the trip on this device: cut scene, the train copy, the strip, the skip card, arriving; hides every rider |

## A trip

1. **The window.** A ticket clerk (`TownsfolkSpots.ticketClerk`, attribute
   `Tickets` = station id) has a Tickets prompt. It opens a counter talk
   (`Npc/Dialogue` counter kind TICKETS, as shop counters are) on the Train
   screen: each departure from here with its countdown, ride time, ticket
   and skip fares.
2. **Paying.** RIDE charges the ticket and boards the next train that
   leaves at least `BOARD_MIN` seconds from now. SKIP TRIP charges the skip
   fare and arrives `SKIP_SECONDS` from now. The Wallet charge comes first;
   nothing changes if it fails.
3. **On board.** The server leaves the character on the platform, with the
   Movement.Talk `Riding` flag set (legs still, every device hides it) and
   an invisible ForceField `RailwayShield` (every hit path skips shielded
   characters). It sends the hud bit `TrainTrip` {route, leavesAt,
   arrivesAt, skipped}, in server time.
4. **The ride (device).** TrainRide copies the world train's meshes and runs
   the copy down the track (`Rules.trainX`). The world train stays parked;
   only the copy shows on this device. Before departure the cut scene plays
   in the maroon coach: the conductor walks down the aisle and punches the
   ticket. Hold Space, Enter or pad A, or tap SKIP on a phone, to skip it.
   Then the camera rides alongside, and the strip at the top shows the time
   left and the line. SKIP THE REST $N (pad Y) costs the share of the skip
   fare still ahead, at least `SKIP_REST_MIN`.
5. **Arriving.** At arrivesAt the server warps the character to a spot on
   the far platform, clears the flag and shield, and closes the hud bit.
   The device holds black until the warp lands, then gives the camera back.

Dying or leaving mid-trip ends it with no refund.

## Adding a station

1. Build the stop's platform and give it a path under Workspace.
2. Add the station to `STATIONS` (its `trainX` is where the train's pivot
   stops) and to `LINE` in order; add routes to `ROUTES`.
3. Place its clerk with `ticketClerk` in `Tables/TownsfolkSpots`.
4. Run `Railway_Test`.

## Not built yet

- Only Dustwater Depot and Relay Halt. The prototype's other lines wait on
  the map.
- No train sounds yet, and the conductor's punch has no sound.
- The world train never moves for other players.
