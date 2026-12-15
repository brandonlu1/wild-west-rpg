# Mining

Ore veins on the cave walls (Hollow Mesa first), broken with timed swings of
the pick. Design p4: "each pan or swing asks for a well-timed tap; never
auto-mining". Since T48 the server judges every swing.

## Files

| Part | File |
| --- | --- |
| The timing bar both sides use (needle, windows, lag allowance, the verdict) | `Shared/Mining/SwingBar` |
| The Mining tree's effects (Hard Rock, Sure Swing, Rich Seams) | `Shared/Progression/MiningSkills` |
| Veins, bars, judging, payouts | `Server/Services/World/Mining` |
| The bar on screen | `Client/Controllers/MiningController` |
| Remotes | `MiningSwing` (device to server), `MiningBar` (server to device) |
| Tests | `SwingBar_Test`, `MiningSkills_Test` |

## A swing, start to finish

1. **The prompt.** Each vein has a prompt on **E**, **d-pad right** or a tap
   (the house prompt keys; gamepad X is the crouch). It takes the pick
   out of the bag (`Tools.takeOut`, which says why not).
2. **The bar opens on the server.** Mining keeps one bar per swinger: the
   server time it opened, a random seed, and the gold window's share of the
   bar (Sure Swing). It sends `MiningBar('open', vein, seed, startedAt, share,
   swings)`. Using the prompt again on the same vein sends the same bar
   again; a new vein, a new body or a changed Sure Swing opens a new one.
3. **The device draws it.** The needle is `SwingBar.needle(startedAt, now)` on
   the server clock (`workspace:GetServerTimeNow()`), and swing *n*'s window
   is `SwingBar.window(seed, n, share)`, so the device draws exactly what the
   server will judge. Swing with the big button, the prompt's key again, or a
   click.
4. **A swing.** The device shows its verdict at once and sends
   `MiningSwing(seed, n, pressedAt)`, the press's server time.
5. **The server judges.** The swing must be the bar's next (`n` = swings so
   far + 1); otherwise the server opens a fresh bar and sends it, and the
   device takes it. A fresh bar costs a swing's pace, so new windows never
   come faster than swings. Then it checks the pick is in the hands, reach (14 studs)
   and pace (`SwingBar.SWING_SECONDS`, per player, across bars), and
   judges the needle at the press's time against the window it placed
   itself. It answers `MiningBar('judged', seed, n, good)`; the device
   quietly corrects a verdict it got wrong.
6. **Good swings break the vein.** Hits are shared by everyone on the vein;
   the swinger's own count (`MiningSkills.goodHits`, fewer with Hard Rock)
   breaks it. The ore goes into the bag (Rich Seams may add one) and shows
   in the pick-up feed, with a kill's worth of XP and the ore's Mining XP. The vein hides, sets
   `BrokeAt` (every swinger's bar closes) and grows back after its regrow
   time.

## Lag

The press's time is the device's, but the server keeps it only between the
press's arrival and `SwingBar.allowance(ping)` before it (twice
`Player:GetNetworkPing()` plus 0.1 s, at least 0.15 s and at most 0.6 s),
and moves it to the nearer end otherwise. Roblox doesn't say whether that
ping is one way or a round trip (DevForum tests read it as one way), so it is
doubled: a whole round trip either way, or more. A press reaches the server
about half a round trip after it happened, so honest players up to about a
second of round trip are judged exactly as their screen showed. Window moves
never wait for the server (the seed places them), so slow links swing at
full pace.

The pace counts each press from its time dated with the widest allowance
(0.6 s, `SwingBar.paceAt`), not the player's own, so a late packet costs an
honest player the next swing only after a spike longer than that, and a
cheater gets no faster pace than a padded ping already gives.

## What this stops, and what it doesn't

- Stops: a modified device saying "good" (it no longer can: the server
  decides), placing the window under the needle, skipping to a friendlier
  window, rerolling the windows faster than it could swing, or dating a
  press back to whenever the needle was in the window.
- Doesn't stop: a script that presses at the right moment (the bar is on
  screen, so its timing can always be read), or one that picks the best
  moment within its allowance. A padded ping buys at most 0.6 s.
- Shared rate limits: `MiningSwing` at 120 a minute (the pace allows 80).

**Not built yet:**

- [ ] The OreVein art (art/rocks/Mountains.glb), in place of the plain parts
- [ ] Panning, gems (Lucky Strike), compass pins (Prospector's Eye)
