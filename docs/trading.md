# Trading

Built 2026-12-13 (design p9, feature F15, T51): trades between two players
on the same server. Items only: dollars aren't part of a trade. No auction
house yet. Not played yet.

| Piece | Where | What it does |
| --- | --- | --- |
| Rules | `Shared/Trading/Rules` | what may be offered, the numbers (lock, level, sizes), the words players see |
| Deal | `Shared/Trading/Deal` | one trade as data: both offers, both confirmations, the lock |
| TradeService | `Server/Services/Trading/TradeService` | requests, the Trade screen, the swap, cancelling |
| Escrow | `TradeService/Escrow` | moves the items so no crash, leave or failed save can dupe or lose one |
| TradeRules | `Server/Services/Trading/TradeRules` | the level minimum, and the paid-item policy (asked of `Core/Policy`) |
| TradeLog | `Server/Services/Trading/TradeLog` | decides each trade once, in `Cloud/TradeStore` (outlives the server) |
| Inventory | `Server/Services/Trading/Inventory` | `detach` (out of the bag) and `receive` (into the bag or overflow), by serial |

## A trade

1. **Ask.** The player card's Trade button (`PlayerActions.Trade`) shows the
   other player a request (`TradeRequest`). One request out and one in per
   player; it lapses after 30 s; after a "no", the asker waits 15 s.
2. **Open.** Accepting opens the Trade screen for both.
3. **Offer.** Each side offers bag records (`Trade.Add`, `Trade.Remove`).
   The server keeps both offers; a client only names serials.
4. **Confirm.** `Trade.Confirm` carries `rev`, which offers that screen
   shows: a confirm for older offers is refused. Both confirmed starts a
   **3-second lock**, counted down on both screens.
5. **Any change** to either offer clears both confirmations and the lock,
   including a stack in an offer changing in the bag (a record that leaves
   the bag drops out of the offer).
6. **Swap.** When the lock runs out, every rule is checked again against the
   inventories and the items move by serial (below).
7. **Cancel.** Closing the screen (`Trade.Cancel`), leaving, or 5 minutes
   with no change. Nothing has moved before the swap, so nothing goes back.

## What can be traded

- **Bag items only.** Worn, Vault and locked items can't leave
  (`Model.canGiveAway`). A stack is one record and moves whole.
- **Never anything bought with Robux or Eagles:** every kind sold for them
  (`Tables/EagleShop` items, the Starter Pack's outfit) and any copy whose
  grant reason is a purchase (`buy:`, `pack:`, see `Shared/Economy/Flows`).
  A copy with no reason counts as bought.
- **Things bought with dollars** (`shop:`) trade only when both players'
  Roblox's policy (`Core/Policy`) says paid items may be traded. Until it
  answers, or if it never does, the answer is no. A stacking kind the counters sell (today the
  Field Tonic) always counts as bought: a bought copy joins a found stack and the
  stack keeps the found one's source.
- The item's row in `Tables/Items` must say `tradeable = true`.
- **Level 5** for both players (`Rules.MIN_LEVEL`).
- **At most 8 records a side.**
- **Room:** each player needs room, in the bag plus overflow, for what they
  get, less what they give. Checked on each offer, on confirm and again at
  the swap. What doesn't fit the bag waits in overflow like a drop.

## The swap

Roblox can't write two players' saves as one, so each trade is decided by
one DataStore key of its own (`Trades_v1`, `trade_<id>`, written once).

1. **Lift:** in one step that can't be interrupted, both offers leave their
   bags into an escrow entry in each player's own save (section `trades`).
2. **Save both now.** If either can't be saved, nothing is decided: the
   items go back.
3. **Decide:** one write to the trade's key: "done".
4. **Deliver:** each player gets the other's records, serials kept; the
   escrow entry goes.

A save that loads holding an escrow entry settles it before that player can
trade again. If the key is still empty, the loading server writes
"cancelled" first, so a trade nobody decided can never be decided later;
then "done" delivers the other side's records and "cancelled" gives back
the player's own. A key that can't be read leaves the entry, items and all,
for the next try (every 30 s, then on the next join). A record no inventory
can take (an item since removed from `Tables/Items`, a serial the player
already holds) is parked in `stuck` with a warning, so it never keeps the
player from trading. A trade costs about three writes: both saves and the
key.

`dev/Tests/Cases/TradeEscrow_Test` stops the swap at every point where a
real server waits (each save, the key's write) and tries every outcome
there: it works, it fails, it writes but reports a failure, the server
crashes, a player leaves, an autosave lands, a save just before a crash.
After each of the 1,446 cases, every serial is in exactly one inventory and
either both sides moved or neither did.

## Saved

- **Player save, section `trades`:** `escrow` (records held while a trade is
  decided), `recent` (the ids of the player's last 20 trades, for support)
  and `stuck` (the last 50 records that couldn't be delivered, with the trade
  and why, for support to hand back).
- **`Trades_v1`, `trade_<id>`:** `state` ("done" or "cancelled"), `a`, `b`
  (the user ids), `at`, and for "done" `fromA` and `fromB`: the records each
  side gave, serials kept. The key's user ids are both players', for
  data-erasure requests. Kept for good for now.
- With saving off (Studio without API access) the keys are kept in the
  server's memory.

## Network

Through UiBridge: `PlayerActions.Trade {player}`, `TradeRequest.Accept` /
`Decline {token}`, `Trade.Add` / `Remove {serial}`, `Trade.Confirm {rev}`,
`Trade.Cancel`. The server pushes the Trade screen's data (`with`,
`youConfirmed`, `theyConfirmed`, `lock`, `locking`, `rev`, `mine`, `theirs`,
`bag`; rows are `{ serial, item, name, count }`, `item` the Tables/Items
key) to both after each change. The `TradeRequests` remote is unused.

## The window

`Controllers/TradeWindow` draws the Trade screen (built 2026-12-15, page
https://claude.ai/artifact/DopxFuGNB6pxuEGvwKqHRd) from the menu shell's
glass: TRADING WITH SAM and the X (`Trade.Cancel`); YOUR OFFER and SAM'S
OFFER side by side, eight cells each with `2/8`, a green rim and CONFIRMED on
a side that confirmed, both gold during the lock; YOUR BAG below (only what
can be traded) as a scroll grid. A bag tile offers it, a tile in your offer
takes it back. The footer names the hovered item, or says what the trade
waits on; its one button is CONFIRM TRADE (gold), WAITING FOR SAM, OFFER
SOMETHING, or TRADING IN 3 counting the lock down. Refusals come back as
toasts in `Rules.say` words. `Layout` holds the PC and phone sizes (phone
tiles 44 px).

It is built only from the menu shell's parts so it looks like the rest:
the shell's close button (`Glass.Close`), offer panels as the inventory
page's glass plates (`Core.plate`, rims from the plate looks plus `C.good`),
and the shell's pop in and out. Like the job board it closes with the X,
gamepad B (its badge shows on the X) or the Roblox menu, behind
`Ui.WorldModal`'s scrim.

## Not yet

- **Live players can't start a trade yet.** Nothing in a live game opens the
  player card (`PlayerActions`); only Studio's F6 list does. In Studio, the
  sample card's Trade button asks the one other player in the test (live
  servers never do this).
- Engraved guns refused once engraving exists.
- Roblox price levels, if paid items ever become tradeable.
- A clean-up or erasure tool for `Trades_v1`.
- Auctions (MarketService, `Cloud/EscrowStore`).

## Try it in Play

1. Test tab, Clients and Servers, 2 players, Start.
2. In the server window's command bar:
   `for _, p in game.Players:GetPlayers() do p:SetAttribute("Level", 5) end`
3. Each player: Tab, take off the hat (it goes to the bag).
4. Player1: F6, the PlayerActions sample, Trade. Player2: Accept.
5. Each offers their hat, both press Confirm, wait 3 seconds: the hats swap.
6. Also try: change an offer after confirming (both confirms clear); close
   the window (the other is told); leave mid-trade.
